import SwiftUI

struct Change: Identifiable {
    let id = UUID()
    let title: String
    let detail: String
    let action: String
    let fields: Fields
}

struct Sample: Identifiable {
    let id = UUID()
    let time = Date()
    let down: Double
    let up: Double
}

@MainActor @Observable final class Device {
    var remote = UserDefaults.standard.object(forKey:"remote") as? Bool ?? true
    var config = false
    var page = 0
    var status = "正在连接"
    var version = ""
    var data: Object = [:]
    var history: [Sample] = []
    var log=DayLog()
    var handoff=AudioHandoff()
    var sms: [Message] = []
    var notificationMessage:Message?
    var stations: [Object] = []
    var stationTime:Date?
    var stationCount:String { stationTime == nil ? "—" : String(stations.count) }
    func updateStations(_ api:Client) async throws {
        let requested=Date()
        let r=try await api.read("station_list,lan_station_list")
        if let stationTime,stationTime>requested {return}
        guard api === client, online, !Task.isCancelled else {return}
        stations=try Metrics.stations(r)
        stationTime=requested
        log.record([:],clients:stations.count,endpoint:api.endpoint)
    }
    var cells: [Object] = []
    var forward: Bool?
    var voice: [String:Bool] = [:]
    var readStatus = ""
    var notice: String?
    var alert: String?
    var busy = false
    var callRound=0
    var callPending=false
    var callFeedback=""
    var callSent:Date?
    var sent = 0
    var revision = 0
    var slot: String { "0" }
    var simLabel: String { Metrics.names[Metrics.sim(data)] ?? "当前 SIM 卡" }
    var cards:[String] {
        guard data.string("model").uppercased().contains("MU3356") || ["11","12"].contains(Metrics.sim(data)) else {return []}
        var list = ["11","12"]
        for (index,carrier) in ["cm","ct","cu"].enumerated() where ["1","true"].contains(data.string("is_support_esim_"+carrier)) { list.append(String(index)) }
        return list
    }
    var pendingReads = Set<String>()
    var unread:Int { page==2 && !sms.isEmpty ? sms.filter{$0.tag=="1"}.count : Metrics.unread(data) }
    func mark(_ msg:Message) {
        guard let api=client, msg.tag=="1", !pendingReads.contains(msg.id) else {return}
        guard msg.routerID.range(of:"^[0-9]+$",options:.regularExpression) != nil else {alert="缺少短信编号，无法同步已读。";return}
        pendingReads.insert(msg.id)
        if let i=sms.firstIndex(where:{$0.id==msg.id}) { sms[i].tag="0" }
        let previous=readTask
        readTask=Task {
            await previous?.value
            guard api === client else {return}
            defer { if api === client { pendingReads.remove(msg.id) } }
            do {
                try await api.apply("SET_MSG_READ",["msg_id":msg.routerID+";","notCallback":"true"])
                let rows=try await api.inbox()
                guard api === client else {return}
                guard rows.contains(where:{ Message($0,index:0).id==msg.id && $0.string("tag")=="0" }) else {throw Problem.unknown}
                if let i=sms.firstIndex(where:{$0.id==msg.id}) {sms[i].tag="0"}
            } catch {
                guard api === client else {return}
                if let i=sms.firstIndex(where:{$0.id==msg.id}) {sms[i].tag="1"}
                alert="已读状态未同步。"+error.localizedDescription
            }
        }
    }
    var readTask:Task<Void,Never>?
    var online: Bool { !data.isEmpty }
    var client: Client?
    var label: String { "设备地址" }
    static func endpoint(_ remote: Bool) throws -> Endpoint {
        let u = UserDefaults.standard, key = remote ? "fn":"wifi"
        return try Endpoint(u.string(forKey:key+"ip") ?? "192.168.0.1",u.object(forKey:key+"port") as? Int ?? 2333,remote:remote)
    }
    func clear() {
        handoff.cancel()
        notificationMessage=nil
        data = [:]; history = []; sms = []; stations = []; stationTime=nil; voice = [:]; cells = []; forward = nil
        readStatus = ""; notice = nil; pendingReads=[]; readTask=nil
    }
    func select(_ mode: Bool) {
        guard !busy else { return }
        handoff.cancel();client = nil; clear(); remote = mode; status = "正在连接"; version = ""
        UserDefaults.standard.set(mode,forKey:"remote")
        revision += 1
    }
    func run() async {
        let rev = revision
        do {
            let ep = try Self.endpoint(remote)
            let api = Client(ep,token:try Vault.read(ep.key),zteHash:try Vault.read(ep.key+"-zte"),
                             modern:UserDefaults.standard.bool(forKey:ep.key+"-modern"))
            client = api
            var identified = false
            while rev == revision && !Task.isCancelled {
                if !busy {
                    do {
                        if !identified {
                            let v = try await api.probe()
                            guard !Task.isCancelled, client === api else { return }
                            version = v; identified = true
                        }
                        let sample = try await api.samples()
                        guard !Task.isCancelled, client === api else { return }
                        if !busy {
                            let wasOffline = !online
                            let changed = Metrics.unread(data) != Metrics.unread(sample)
                            data = sample
                            log.record(sample,clients:nil,endpoint:api.endpoint)
                            status = sample.string("network_type").isEmpty ? "已连接 · 蜂窝信息暂不可用":"已连接"
                            if let d = Double(sample.string("realtime_rx_thrpt")), let u = Double(sample.string("realtime_tx_thrpt")) {
                                history = history.filter { $0.time.timeIntervalSinceNow > -60 }
                                history.append(Sample(down:d,up:u))
                            } else { history = [] }
                            if wasOffline || (page==2 && changed) { await details() }
                            if wasOffline { Push.shared.reconnect(api) }
                            if (stationTime?.timeIntervalSinceNow ?? -60) < (page==0 || page==4 ? -12:-45) {
                                try? await updateStations(api)
                            }
                        }
                    } catch {
                        guard !Task.isCancelled, client === api else { return }
                        clear(); status = error.localizedDescription; identified = false
                        if error as? Problem == .auth { config = true; return }
                    }
                }
                try await Task.sleep(for:.seconds(online ? 3 : 10))
            }
        } catch {
            if !Task.isCancelled && rev == revision { status = error.localizedDescription }
        }
    }
    var reading = false
    func details() async {
        guard let api = client, online, !busy, !reading else { return }
        let target = page
        reading = true
        defer {
            reading = false
            if (target != page || client !== api) && online { Task { await self.details() } }
        }
        readStatus = ""
        do {
            switch target {
            case 1:
                let r = try await api.read("neighbor_cell_info,locked_cell_info")
                guard target == page, api === client, online else { return }
                cells = r.rows("neighbor_cell_info") ?? []
            case 2:
                guard pendingReads.isEmpty else {return}
                let rows = try await api.inbox()
                guard api === client, target==page, online, pendingReads.isEmpty else { return }
                sms = rows.enumerated().compactMap { index,row in row.string("tag") == "4" ? nil : Message(row,index:index) }
                if let focus=Push.shared.focusSMS,Push.shared.enabled==api.endpoint.key{
                    Push.shared.focusSMS=nil
                    notificationMessage=sms.first{focus.isEmpty ? $0.tag=="1":$0.id==focus}
                }
            case 3:
                var flags: [String:Bool] = [:]
                for name in ["volte","vonr"] {
                    if let r = try? await api.api(name+"_status",["slot":slot]), r["enabled"] != nil {
                        flags[name] = ["true","1"].contains(r.string("enabled"))
                    }
                }
                guard target == page, api === client, online else { return }
                voice = flags
            case 4:try await updateStations(api)
            default: break
            }
            readStatus = ""
        } catch {
            if api === client && target == page {
                readStatus = error.localizedDescription
            }
        }
    }
    func refreshForward() async {
        guard let api=client, online, !busy else {return}
        let flag = try? await api.api("sms_forward_enabled")
        guard api === client, online else { return }
        forward = flag.flatMap { item in
            let value = item.string("enabled")
            return ["0","1","true","false"].contains(value) ? ["true","1"].contains(value) : nil
        }
    }

    func commit(_ change: Change) async {
        guard online, !busy, let api = client else { return }
        busy = true
        do {
            await readTask?.value
            guard api === client else {busy=false;return}
            if change.action == "SET_SIM_SLOT" {
                guard let id=change.fields["sim_slot"], cards.contains(id) else {throw Problem.response}
                do { try await api.apply(change.action, change.fields) } catch Problem.unknown {}
                var switched=false
                for _ in 0..<10 {
                    try await Task.sleep(for:.seconds(2))
                    guard api === client else {break}
                    if let r=try? await api.read("sim_slot,simcard_active_slot_temp_web,switch_sim_result"), Metrics.sim(r)==id {
                        data["sim_slot"]=id; sms=[]; voice=[:]; switched=true; break
                    }
                }
                guard switched else {throw Problem.unknown}
                notice="已切换至 "+simLabel
            } else if change.action=="CALL" {
                let op=change.fields["op"]
                handoff.cancel()
                callPending=true
                callRound+=1
                callFeedback=op=="dial" ? "正在请求拨号…":op=="answer" ? "正在接听…":"正在挂断…"
                callSent=nil
                do{
                    try await api.controlCall(change.fields)
                    if op=="dial" || op=="answer"{
                        if page==3,api === client,change.fields["audio"]=="auto" {
                            handoff.arm(answer:op=="answer")
                        }
                        callSent=Date()
                        callFeedback="已提交，等待 F50 确认…"
                    }else{callFeedback="已请求挂断"}
                }catch{
                    callFeedback=error.localizedDescription
                    if op=="dial" && (error as? Problem) == .unknown {
                        callSent=Date()
                        callFeedback="拨号结果未知，正在核对，请勿重复拨打。"
                    }
                }
                callPending=false
                callRound+=1
                busy=false
                return
            } else {
            try await api.apply(change.action, change.fields)
            if change.action == "SEND_SMS" { sent += 1 }
            notice = change.action == "SEND_SMS" ? "短信已提交给设备" : "设置已更新"
            }
        } catch { alert = error.localizedDescription }
        busy = false
        if change.action=="forward" { forward=nil; await refreshForward(); return }
        await details()
    }
}

extension String {
    var value: String { isEmpty ? "—":self }
    func unit(_ suffix: String) -> String { isEmpty ? "—":self+" "+suffix }
}

struct Settings: View {
    @Environment(Device.self) var d
    @Environment(\.dismiss) var dismiss
    @State private var host = ""
    @State private var port = ""
    @State private var token = ""
    @State private var zte = ""
    @State private var modern = false
    @State private var clearKeys = false
    @State private var message = ""
    @State private var cap = 0.0
    @State private var palette=Palette.mint
    @State private var mode=DisplayMode.auto
    @State private var automatic=true
    @State private var dailyAlert=false
    @State private var slowAlert=false
    @State private var confirmClear=false
    @State private var expanded=""
    @State private var loaded=false
    private func stored(_ suffix:String)->Bool{
        guard let ep=try? Endpoint(host,Int(port) ?? 0,remote:d.remote) else{return false}
        return !((try? Vault.read(ep.key+suffix)) ?? "").isEmpty
    }
    var savedLabel:String{
        if clearKeys{return "待清除"}
        if !token.isEmpty || !zte.isEmpty{return "待保存"}
        return ["未保存","已保存 1 项","已保存 2 项"][[stored(""),stored("-zte")].filter{$0}.count]
    }
    func credential(_ label:String,_ value:Binding<String>,_ suffix:String)->some View {
        let saved=stored(suffix)
        return VStack(alignment:.leading,spacing:8){
            HStack{
                Text(label).font(.subheadline.weight(.semibold))
                Spacer()
                Text(clearKeys ? "待清除":!value.wrappedValue.isEmpty ? "待保存":saved ? "已保存":"未保存")
                    .font(.caption.weight(.medium)).foregroundStyle(saved ? palette.accent:Color.muted)
            }
            SecureField(saved ? "留空保留当前密码":"输入密码",text:value)
                .textContentType(.password).disabled(clearKeys).padding(12)
                .background(Color.muted.opacity(0.075),in:.rect(cornerRadius:12))
        }
    }
    @ViewBuilder func setting<Content:View>(_ name:String,_ icon:String,_ color:Color,_ summary:String,@ViewBuilder content:()->Content)->some View{
        VStack(spacing:0){
            Button{withAnimation(.snappy(duration:0.23)){expanded=expanded==name ? "":name}}label:{
                HStack(spacing:12){
                    Gem(symbol:icon,color:color,size:36)
                    Text(name).font(.body.weight(.semibold))
                    Spacer()
                    Text(summary).font(.subheadline).foregroundStyle(Color.muted).lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName:"chevron.down").font(.caption.bold()).foregroundStyle(Color.muted)
                        .rotationEffect(.degrees(expanded==name ? 180:0))
                }.padding(.horizontal,16).frame(minHeight:65).contentShape(Rectangle())
            }.buttonStyle(TouchFeedback())
            if expanded==name {
                VStack(alignment:.leading,spacing:14){Divider();content()}.padding(.horizontal,18).padding(.bottom,18)
            }
        }.surface(21)
    }
    var connections:some View {
        VStack(spacing:12){
            setting("设备连接","wifi",.ocean,d.online ? "已连接":"未连接"){
                LabeledContent("设备地址"){
                    TextField("局域网地址",text:$host).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                Divider()
                LabeledContent("端口"){
                    TextField("端口号",text:$port).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                Text("设备管理使用 HTTP，请仅在可信网络中连接。").font(.footnote).foregroundStyle(Color.muted)
            }
            setting("登录验证","lock.shield.fill",.iris,savedLabel){
                credential("UFI-TOOLS",$token,"")
                credential("中兴后台",$zte,"-zte")
                Toggle("多用户登录",isOn:$modern)
                Text("密码保存在本机钥匙串。同步已读和切卡需要中兴后台密码，可能让网页退出登录。").font(.footnote).foregroundStyle(Color.muted)
                if clearKeys{
                    Button("撤销清除"){clearKeys=false}
                }else if stored("") || stored("-zte"){
                    Button("清除已保存的密码",role:.destructive){confirmClear=true}
                }
            }
            setting("每月套餐","chart.pie.fill",palette.accent,cap>0 ? cap.formatted()+" GB":"未设置"){
                HStack{
                    Text("流量额度")
                    TextField("不限量",value:$cap,format:.number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    Text("GB").foregroundStyle(Color.muted)
                }
                Text("填写 0 停用套餐剩余量显示。").font(.footnote).foregroundStyle(Color.muted)
            }
        }
    }
    var body: some View {
        NavigationStack {
            EdgeScroll{
                VStack(alignment:.leading,spacing:15){
                    Text("外观").font(.headline).padding(.leading,5)
                    VStack(spacing:14){
                        PaletteChoice(selection:$palette)
                        Divider()
                        HStack{
                            Text("显示模式")
                            Spacer()
                            Picker("显示模式",selection:$mode){
                                ForEach(DisplayMode.allCases){m in Text(m.rawValue).tag(m)}
                            }.labelsHidden()
                        }
                    }.panel()
                    Block("短信") {
                        if let enabled=d.forward {
                            let verb=enabled ? "关闭":"开启"
                            Confirm(verb,verb+"短信自动转发？",enabled ? "关闭后，新短信将不再自动转发。":"新短信将按设备上的转发设置发送，可能包含验证码。请先核对接收方。","forward",["enable":enabled ? "0":"1"],warning:!enabled) {
                                RowLabel("自动转发","arrow.left.arrow.right",.lagoon,enabled ? "已开启":"未开启")
                            }.buttonStyle(TouchFeedback())
                        } else { RowLabel("自动转发","arrow.left.arrow.right",.lagoon,"未获取",action:false) }
                    }.task(id:"\(d.revision)-\(d.online)") { await d.refreshForward() }
                    Text("F50 系统电话").font(.headline).padding(.leading,5)
                    VStack(alignment:.leading,spacing:10){
                        Toggle(isOn:$automatic){
                            Label("接通后自动接入音频",systemImage:"waveform").font(.body.weight(.medium))
                        }
                        Text("只对你在 App 内拨打或接听的电话生效。不会自动接听来电，离开电话页会断开音频。").font(.footnote).foregroundStyle(Color.muted)
                    }.panel()
                    if palette == .jelly || dailyAlert || slowAlert {
                        Text("App 内提醒").font(.headline).padding(.leading,5)
                        VStack(alignment:.leading,spacing:12){
                            Toggle("今日用量达到 2 GB",isOn:$dailyAlert)
                            Divider()
                            Toggle("下载连续 30 秒低于 1 MB/s",isOn:$slowAlert)
                            Text("仅在 App 位于前台且已连接 F50 时提醒。").font(.footnote).foregroundStyle(Color.muted)
                        }.panel()
                    }
                    Text("设备与套餐").font(.headline).padding(.leading,5)
                    connections
                    if !message.isEmpty{Text(message).foregroundStyle(.red)}
                }.padding(20)
            }.scrollDismissesKeyboard(.interactively).backdrop(false).navigationTitle("设置").tint(palette.accent).preferredColorScheme(mode.scheme).navigationBarTitleDisplayMode(.inline)
            .onChange(of:host){clearKeys=false}
            .onChange(of:port){clearKeys=false}
            .alert("清除当前地址的登录密码？",isPresented:$confirmClear){
                Button("取消",role:.cancel){}
                Button("确认清除",role:.destructive){clearKeys=true}
            } message:{Text("点右上角保存后生效。重新连接时需要再次输入密码。")}
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消",systemImage:"xmark"){ dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("保存",systemImage:"checkmark") {
                        do {
                            let ep = try Endpoint(host,Int(port) ?? 0,remote:d.remote)
                            guard cap.isFinite && cap>=0 else{message="请输入有效的套餐额度。";expanded="每月套餐";return}
                            if clearKeys || !token.isEmpty { try Vault.save(clearKeys ? "":Wire.digest(token),ep.key) }
                            if clearKeys || !zte.isEmpty { try Vault.save(clearKeys ? "":Wire.zte(zte),ep.key+"-zte") }
                            let key = d.remote ? "fn":"wifi", u = UserDefaults.standard
                            u.set(ep.host,forKey:key+"ip"); u.set(ep.port,forKey:key+"port")
                            let changed=modern != (u.object(forKey:ep.key+"-modern") as? Bool ?? true)
                            u.set(modern,forKey:ep.key+"-modern")
                            u.set(palette.rawValue,forKey:"palette")
                            u.set(mode.rawValue,forKey:"mode")
                            u.set(automatic,forKey:"automaticAudio")
                            u.set(dailyAlert,forKey:"dayAlert")
                            if dailyAlert {u.set(true,forKey:"addedDayAlert")}
                            u.set(slowAlert,forKey:"speedAlert")
                            u.set(max(0,cap),forKey:"cap")
                            if !automatic{d.handoff.cancel()}
                            if d.client?.endpoint != ep || clearKeys || !token.isEmpty || !zte.isEmpty || changed {d.select(d.remote)}
                            dismiss()
                        } catch { message = error.localizedDescription;expanded="设备连接" }
                    }
                }
            }
        }.onAppear {
            guard !loaded else{return}; loaded=true
            if !d.online{expanded="登录验证"}
            let u=UserDefaults.standard
            dailyAlert=u.bool(forKey:"dayAlert")
            slowAlert=u.bool(forKey:"speedAlert")
            automatic=u.object(forKey:"automaticAudio") as? Bool ?? true
            palette=Palette(rawValue:u.string(forKey:"palette") ?? "") ?? .mint
            mode=DisplayMode(rawValue:u.string(forKey:"mode") ?? "") ?? .auto
            cap = UserDefaults.standard.double(forKey:"cap")
            if let ep = try? Device.endpoint(d.remote) {
                host = ep.host; port = String(ep.port)
                modern = UserDefaults.standard.object(forKey:ep.key+"-modern") as? Bool ?? true
            }
        }
    }
}
