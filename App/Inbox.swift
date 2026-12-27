import SwiftUI

struct Message: Identifiable {
    let id:String
    let sender:String
    let text:String
    let time:String
    var tag:String
    let routerID:String
    init(_ row:Object,index:Int) {
        routerID=row.string("id")
        id=(routerID.isEmpty ? "missing-\(index)" : routerID)+"-"+row.string("date","time")
        sender=Wire.sender(row.string("number","phone_number"))
        text=Wire.decode(row.string("content"))
        time=Wire.timestamp(row.string("date","time"))
        tag=row.string("tag")
    }
    var color:Color { switch tag { case "2":return .lagoon;case "3":return .red;case "0":return .iris;default:return .ocean } }
    var icon:String { switch tag { case "2":return "paperplane";case "3":return "exclamationmark.triangle";case "0":return "envelope.open";default:return "message" } }
    var title:String { sender.isEmpty ? "未知号码":sender }
    var preview:String {
        let prefix=tag=="2" ? "已发送 · " : tag=="3" ? "发送失败 · " : ""
        return prefix + (text.isEmpty ? "空短信":text)
    }
}

struct Inbox: View {
    @AppStorage("palette") private var palette=Palette.mint
    @Environment(Device.self) var d
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var query=""
    @State private var showTools=false
    @FocusState private var typing:Bool
    private func tools(_ show:Bool){
        if !show{typing=false;query=""}
        withAnimation(reduced ? nil:.smooth(duration:0.26)){showTools=show}
    }
    @State private var number=""
    @State private var bodyText=""
    @State private var showPush=false
    @State private var writing=false
    @State private var expanded:String?
    var filtered:[Message] {
        d.sms.filter { query.isEmpty || $0.sender.contains(query) || $0.text.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        Detail(title:"短信",subtitle:"F50 Pro  ·  "+d.simLabel,onPull:{
            guard d.online else{return}
            tools(true)
            Task{await d.details()}
        }) {
            RoundAction(showTools ? "收起搜索":"搜索短信",showTools ? "xmark":"magnifyingglass"){
                tools(!showTools)
                if showTools {typing=true}
            }.disabled(!d.online)
            RoundAction("短信通知",Push.shared.ready ? "bell.badge":"bell"){showPush=true}
            RoundAction("新建短信","plus"){writing=true}.disabled(!d.online)
        } content:{
            if showTools {
                VStack(spacing:10){
                    HStack(spacing:10) {
                        Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                        TextField("搜索号码或短信内容",text:$query).focused($typing)
                        if !query.isEmpty {
                            Button("清除搜索",systemImage:"xmark.circle.fill"){query=""}.labelStyle(.iconOnly).foregroundStyle(.secondary)
                        }
                    }.padding(.horizontal,16).frame(minHeight:49).surface(18)
                    if palette == .jelly {
                        HStack{
                            Label(d.unread>0 ? "\(d.unread) 条未读短信":"暂无未读短信",systemImage:"bubble.left.and.bubble.right.fill")
                            Spacer()
                            Button("通知设置"){showPush=true}.buttonStyle(TouchFeedback())
                        }.font(.subheadline.bold()).padding(18).foregroundStyle(JellyHue.rose.ink)
                            .background(JellyHue.rose.paint,in:.rect(cornerRadius:23))
                    }
                }.transition(.opacity.combined(with:.offset(y:-10)))
            }
            list

        }
        .sheet(isPresented:$showPush){ PushSettings() }
        .sheet(isPresented:$writing) { composer }
        .sheet(item:Binding(get:{d.notificationMessage},set:{d.notificationMessage=$0})){message in
            NavigationStack{
                EdgeScroll {
                    VStack(alignment:.leading,spacing:16){
                        Text(message.title).font(.title2.bold())
                        Text(message.time).font(.subheadline).foregroundStyle(Color.muted)
                        Text(message.text).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).panel()
                    }.padding(20)
                }.backdrop(false).navigationTitle("短信详情").navigationBarTitleDisplayMode(.inline)
                    .toolbar{ToolbarItem(placement:.confirmationAction){Button("完成"){d.notificationMessage=nil}}}
            }.onAppear{if message.tag=="1"{d.mark(message)}}
        }
        .onChange(of:d.page){if d.page != 2 {tools(false)}}
        .onChange(of:d.sent){ number="";bodyText="";writing=false }
        .onChange(of:d.revision){ number="";bodyText="";writing=false;query="";expanded=nil }
        .onChange(of:d.online){ if !d.online {writing=false;expanded=nil} }
    }
    var list:some View {
        let items=filtered
        return LazyVStack(spacing:0) {
            if items.isEmpty && d.reading && query.isEmpty {
                ForEach(0..<4,id:\.self) { _ in
                    HStack(spacing:14) {
                        Circle().fill(.quaternary).frame(width:46,height:46)
                        VStack(alignment:.leading,spacing:10) {
                            Capsule().fill(.quaternary).frame(width:110,height:13)
                            Capsule().fill(.quaternary).frame(height:12)
                        }
                    }.frame(height:90).padding(.horizontal,18)
                }.accessibilityHidden(true)
            } else if items.isEmpty && d.readStatus.isEmpty {
                ContentUnavailableView(query.isEmpty ? "暂无短信":"没有匹配的短信",systemImage:query.isEmpty ? "envelope":"magnifyingglass")
            }
            ForEach(items) { msg in
                VStack(spacing:0) {
                    if msg.id != items.first?.id { Divider().padding(.leading,80).padding(.trailing,18) }
                    item(msg)
                }
            }
        }.surface()
    }
    func item(_ msg:Message)->some View {
        VStack(alignment:.leading,spacing:8) {
            Button {
                withAnimation(reduced ? nil:.snappy(duration:0.28)){expanded = expanded==msg.id ? nil:msg.id}
                if expanded == msg.id && msg.tag=="1" { d.mark(msg) }
            } label:{
                HStack(spacing:14) {
                    Image(systemName:msg.icon).font(.title3).foregroundStyle(msg.color).frame(width:48,height:48).background(msg.color.opacity(0.11),in:.circle)
                    VStack(alignment:.leading,spacing:9) {
                        HStack {
                            Text(msg.title).font(.body.weight(msg.tag=="1" ? .bold:.medium)).lineLimit(1).minimumScaleFactor(0.7)
                            Spacer()
                            Text(msg.time).font(.caption).foregroundStyle(.secondary)
                        }
                        HStack {
                            if expanded != msg.id { Text(msg.preview).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                            Spacer(minLength:0)
                            if msg.tag=="1" { Circle().fill(Color.ocean).frame(width:8,height:8).accessibilityLabel("未读") }
                        }
                    }
                }.frame(minHeight:90).contentShape(Rectangle())
            }.buttonStyle(TouchFeedback())
            if expanded==msg.id {
                Text(msg.text).textSelection(.enabled).lineSpacing(5).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading).padding(15).background(Color.lagoon.opacity(0.06),in:.rect(cornerRadius:16)).transition(.opacity)
                if msg.sender.isPhone && (bodyText.isEmpty || number==msg.sender) {
                    HStack {
                        Spacer()
                        Button("回复",systemImage:"arrowshape.turn.up.left") { number=msg.sender;writing=true }.buttonStyle(.glass)
                    }
                }
                Divider().opacity(0)
            }
        }.padding(.horizontal,18).animation(reduced ? nil:.easeInOut(duration:0.2),value:msg.tag)
    }
    var composer:some View {
        NavigationStack {
            VStack(alignment:.leading,spacing:18) {
                HStack {
                    Text("收件人").foregroundStyle(.secondary)
                    TextField("输入号码",text:$number).keyboardType(.phonePad)
                }.panel()
                VStack(alignment:.trailing) {
                    TextField("输入短信内容",text:$bodyText,axis:.vertical).lineLimit(5...10)
                    Text("\(bodyText.utf16.count) / 670").font(.caption).foregroundStyle(bodyText.utf16.count>670 ? Color.red:Color.secondary)
                }.panel()
                HStack {
                    Text("通过 F50 Pro 发送").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Confirm("发送","发送给 \(number)？","将使用 F50 Pro 的\(d.simLabel)发送，运营商可能收取短信费用。","SEND_SMS",["Number":number,"MessageBody":Wire.encode(bodyText)]) {
                        Label("发送",systemImage:"paperplane.fill").padding(.horizontal,8)
                    }.buttonStyle(.glassProminent).foregroundStyle(number.isPhone && !bodyText.isEmpty ? Color.white:Color.secondary).disabled(!number.isPhone || bodyText.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || bodyText.utf16.count>670)
                }
                if d.busy { ProgressView("正在发送…") }
                if let error=d.alert { Text(error).font(.footnote).foregroundStyle(.red) }
                Spacer()
            }.padding(20).backdrop(false)
            .navigationTitle("新建短信").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭",systemImage:"xmark"){writing=false}.disabled(d.busy) } }
        }.presentationDetents([.medium,.large]).presentationDragIndicator(.visible).interactiveDismissDisabled(d.busy)
    }
}
