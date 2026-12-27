import SwiftUI
import QuickLook
import SMBClient

struct StorageSection:View {
    @Environment(Device.self) var d
    @State private var enabled:Bool?
    @State private var admin:Bool?
    @State private var show=false
    @State private var advanced=false
    @State private var prompt=false
    @State private var saving=false
    @State private var revision=0
    private func label(_ flag:Bool?)->String {flag.map{$0 ? "已开启":"已关闭"} ?? "未确认"}
    var body:some View {
        Block("高级功能与存储") {
            Button{advanced=true}label:{RowLabel("高级功能","slider.horizontal.3",.iris,label(admin))}
            Rule()
            Button{show=true}label:{RowLabel("文件共享","folder.fill",.ocean,enabled==true ? "浏览文件":label(enabled))}
        }.buttonStyle(TouchFeedback())
        .task(id:"\(d.page)-\(d.revision)-\(d.online)-\(revision)"){
            guard d.page==4,d.online,let api=d.client else {enabled=nil;admin=nil;return}
            let value=try? await api.read("samba_switch").string("samba_switch")
            let state=try? await api.advancedAvailable()
            guard !Task.isCancelled,api === d.client else{return}
            enabled=value=="1" ? true : value=="0" ? false:nil
            admin=state
        }
        .sheet(isPresented:$advanced){
            NavigationStack {
                EdgeScroll {
                    VStack(alignment:.leading,spacing:16){
                        LabeledContent("高级功能",value:label(admin)).font(.headline)
                        Text("高级功能用于通话检测、音频桥和设备启动任务。关闭文件共享可能影响重启后的短信提醒和高级功能。").font(.subheadline)
                        if let api=d.client,let url=URL(string:api.endpoint.root){
                            Link("在 UFI-TOOLS 管理高级功能",destination:url).buttonStyle(.glass)
                        }
                        Button("刷新状态"){revision+=1}
                    }.panel().padding()
                }.backdrop(false).navigationTitle("高级功能").navigationBarTitleDisplayMode(.inline)
                .toolbar{Button("完成"){advanced=false}}
            }.presentationDetents([.medium,.large])
        }
        .sheet(isPresented:$show,onDismiss:{revision+=1}){
            NavigationStack {
                EdgeScroll {
                    VStack(alignment:.leading,spacing:14){
                        VStack(alignment:.leading,spacing:10){
                            HStack{
                                Label("SMB 共享",systemImage:"externaldrive.connected.to.line.below").font(.headline)
                                Spacer()
                                if let enabled {
                                    Button(enabled ? "关闭共享":"开启共享"){prompt=true}.buttonStyle(.glass).disabled(saving)
                                }else{Button("刷新状态"){revision+=1}}
                            }
                            Text("只在可信网络开启。其他联网设备可能以访客身份读写共享文件。").font(.footnote).foregroundStyle(.secondary)
                            if let host=d.client?.endpoint.host {
                                Button {UIPasteboard.general.string="smb://"+host}label:{Label("复制「文件」App 服务器地址",systemImage:"doc.on.doc")}.font(.footnote)
                            }
                        }.panel()
                        if let api=d.client,d.online,enabled != false {
                            FilesPanel(api:api).id(api.endpoint.host)
                        } else {Text(d.online ? "开启共享后可浏览 F50 文件。":"请先连接 F50。").padding()}
                    }.padding(18)
                }.backdrop(false).navigationTitle("文件共享").navigationBarTitleDisplayMode(.inline)
                .toolbar{Button("完成"){show=false}}
                .alert(enabled==true ? "关闭文件共享？":"开启文件共享？",isPresented:$prompt){
                    Button("取消",role:.cancel){}
                    Button("确认"){
                        guard let api=d.client,let enabled else{return}
                        saving=true
                        Task {
                            defer {saving=false;revision+=1}
                            do{
                                try await api.apply("SAMBA_SETTING",["samba_switch":enabled ? "0":"1"])
                                try await Task.sleep(for:.seconds(1))
                                guard try await api.read("samba_switch").string("samba_switch")==(!enabled ? "1":"0") else {throw Problem.unknown}
                                self.enabled = !enabled
                            }catch{show=false;d.alert=error.localizedDescription}
                        }
                    }
                }message:{Text(enabled==true ? "这可能影响高级功能、短信自启动和正在传输的文件。":"同一网络中的其他设备可能可以读写共享目录。")}
            }
        }
    }
}

private struct Entry:Identifiable {
    var id:String{name}
    let name:String
    var folder=true
    var size:UInt64=0
    var title:String {
        switch name {
        case "internal_storage":return "内部存储 · DCIM"
        default:return name
        }
    }
}

private struct FilesPanel:View {
    let api:Client
    var host:String {api.endpoint.host}
    @State private var path=[String]()
    @State private var rows=[Entry]()
    @State private var loading=false
    @State private var message=""
    @State private var retry=0
    @State private var preview:URL?
    @State private var requested:Entry?
    @State private var localFile:URL?
    private func safe(_ name:String)->Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\") && !name.utf8.contains(0)
    }
    func load() async {
        let item=requested
        let parts=path
        loading=true;message=""
        if item==nil {rows=[]}
        defer {if !Task.isCancelled {loading=false}}
        if parts.isEmpty {
            // F50 firmware can serve files even when SMB share enumeration fails.
            rows=[Entry(name:"internal_storage"),Entry(name:"外置存储"),Entry(name:"SD卡")]
            loading=false
            let names=try? await api.monitorRequest("sed -n '/^\\[.*\\]$/p' /data/samba/etc/smb.conf | head -12")
            guard !Task.isCancelled,path.isEmpty,let names else{return}
            for line in names.split(whereSeparator: \.isNewline) {
                guard line.first=="[",line.last=="]" else {continue}
                let name=String(line.dropFirst().dropLast())
                if safe(name),name.count<64,!["global","homes","printers"].contains(name.lowercased()),!name.hasSuffix("$"),!rows.contains(where:{$0.name==name}) {
                    rows.append(Entry(name:name))
                }
            }
            return
        }
        let smb=SMBClient(host:host)
        let timeout=Task {
            try await Task.sleep(for:.seconds(item==nil ? 12:60))
            smb.session.disconnect()
        }
        defer {timeout.cancel();smb.session.disconnect()}
        do {
            try await smb.login(username:nil,password:nil)
            if let share=parts.first {
                try await smb.connectShare(share)
                let dir=parts.dropFirst().joined(separator:"/")
                if let item {
                    let reader=smb.fileReader(path:(Array(parts.dropFirst())+[item.name]).joined(separator:"/"))
                    let size=try await reader.fileSize
                    guard size<=32*1024*1024 else {message="超过 32 MB，请用系统「文件」App 打开。";return}
                    let bytes=size==0 ? Data() : try await reader.read(offset:0,length:UInt32(size))
                    try await reader.close()
                    try Task.checkCancellation()
                    guard bytes.count==size else {throw Problem.response}
                    let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                    let file=folder.appendingPathComponent(item.name)
                    try bytes.write(to:file,options:.completeFileProtection)
                    localFile=file;preview=file
                }else{
                    let entries=try await smb.listDirectory(path:dir)
                    try Task.checkCancellation()
                    rows=entries.filter{safe($0.name)}.map{Entry(name:$0.name,folder:$0.isDirectory,size:$0.size)}.sorted{
                        $0.folder != $1.folder ? $0.folder : $0.name.localizedStandardCompare($1.name) == .orderedAscending
                    }
                    if rows.isEmpty{message="这个文件夹是空的。"}
                }
            }
        }catch{
            if !Task.isCancelled{message="无法读取，请检查存储是否挂载、访客权限和 SMB 连接。"}
        }
    }
    func clearPreview(){
        if let file=localFile {try? FileManager.default.removeItem(at:file);localFile=nil}
    }
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            HStack{
                if !path.isEmpty{Button{requested=nil;path.removeLast()}label:{Image(systemName:"chevron.left")}}
                Text(path.last ?? "共享目录").font(.headline).lineLimit(1)
                Spacer()
                if loading{ProgressView()}
                Button{requested=nil;retry+=1}label:{Image(systemName:"arrow.clockwise")}
            }
            if path.isEmpty{Text("未挂载的存储可能无法打开。").font(.footnote).foregroundStyle(.secondary)}
            if !message.isEmpty{Text(message).font(.footnote).foregroundStyle(.secondary)}
            LazyVStack(spacing:0){
                ForEach(rows){item in
                    Button{
                        if item.folder {requested=nil;path.append(item.name)}
                        else {requested=item;retry+=1}
                    }label:{
                        RowLabel(item.title,item.folder ? "folder.fill":"doc.fill",.ocean,item.folder ? "":ByteCountFormatter.string(fromByteCount:Int64(clamping:item.size),countStyle:.file))
                    }.buttonStyle(TouchFeedback()).disabled(loading)
                }
            }
        }.panel()
        .task(id:"\(path)-\(retry)"){await load()}
        .quickLookPreview($preview)
        .onChange(of:preview){if preview==nil{clearPreview()}}
        .onDisappear{clearPreview()}
    }
}
