import SwiftUI

struct NetworkPage: View {
    @AppStorage("palette") private var palette=Palette.mint
    @Environment(Device.self) var d
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var bands = ""
    @State private var nr = true
    @State private var expanded = 0
    let warning = "更改后可能暂时断网。远程操作时，可能需要到设备旁重新连接。"
    var signal: String { d.data.string("Z5g_rsrp","lte_rsrp") }
    var quality: String {
        guard let n=Double(signal), n < 0 else { return "" }
        return n >= -90 ? "信号良好" : n >= -105 ? "信号一般" : "信号较弱"
    }
    var body: some View {
        Detail(title:"蜂窝网络",subtitle:[d.simLabel,d.data.string("network_provider")].filter{!$0.isEmpty}.joined(separator:"  ·  ")) {
            EmptyView()
        } content:{
            summary
            Block("网络偏好") {
                RowLabel("网络模式","cellularbars",.ocean,d.data.string("net_select","network_type").value,action:false)
                Rule()
                if d.cards.isEmpty { RowLabel("上网卡","simcard",.lagoon,d.simLabel,action:false) }
                else {
                    disclosure(3,"上网卡","simcard",d.simLabel)
                    if expanded==3 {
                        ForEach(d.cards,id:\.self) { id in
                            let title=Metrics.names[id] ?? id
                            let current=Metrics.sim(d.data)==id
                            Confirm("切换","切换至 "+title+"？",warning,"SET_SIM_SLOT",["sim_slot":id,"notCallback":"true"],warning:true) {
                                Label(title,systemImage:current ? "checkmark.circle.fill":"simcard").frame(maxWidth:.infinity,minHeight:32)
                            }.buttonStyle(.glass).disabled(current).padding(.horizontal,16).padding(.bottom,10)
                        }
                    }
                }
            }
            Block("UFI-TOOLS · 高级设置") {
                disclosure(1,"锁定频段","slider.horizontal.3",d.data.string("nr_band_lock","lte_band_lock").value)
                if expanded == 1 { bandOptions }
                Rule()
                disclosure(2,"锁定小区","antenna.radiowaves.left.and.right",d.cells.isEmpty ? "查看邻区":"\(d.cells.count) 个邻区")
                if expanded == 2 { cellOptions }
            }
        }.onChange(of:d.revision){ expanded=0;bands="" }
    }
    var summary: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(d.data.string("network_type").value).font(.title2.bold())
                Spacer()
                if !quality.isEmpty {
                    Text(quality).font(.caption.bold()).padding(.horizontal,12).padding(.vertical,7).foregroundStyle(palette == .jelly ? JellyHue.sky.ink:.white).background(.white.opacity(palette == .jelly ? 0.6:0.18),in:.capsule)
                }
            }
            HStack(alignment:.bottom) {
                VStack(alignment:.leading,spacing:6) {
                    HStack(alignment:.firstTextBaseline) {
                        Text(signal.value).modifier(ReadingValue(value:signal)).font(.system(size:49,weight:.bold,design:.rounded)).minimumScaleFactor(0.6)
                        Text("dBm")
                    }.lineLimit(1)
                    Text("参考信号接收功率 · RSRP").font(.caption)
                }
                Spacer()
                let count=Double(signal).map { $0 < 0 ? min(12,max(1,Int((max(-130,$0)+130)/5))) : 0 } ?? 0
                HStack(alignment:.bottom,spacing:4) {
                    ForEach(0..<12,id:\.self) { i in
                        Capsule().fill((palette == .jelly ? JellyHue.sky.ink:Color.white).opacity(i<count ? 0.94:0.23)).frame(maxWidth:8).frame(height:CGFloat(12+i*5))
                    }
                }.frame(maxWidth:140)
            }
            Divider().overlay(.white.opacity(0.38))
            HStack {
                Text("SINR  "+d.data.string("Z5g_SINR","lte_snr").unit("dB"))
                Spacer()
                Text("PCI  "+d.data.string("Z5g_pci","lte_pci").value)
                Spacer()
                Text("频段  "+d.data.string("Z5g_band","lte_band").value)
            }.font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.65)
        }.padding(.horizontal,20).padding(.vertical,16).foregroundStyle(palette == .jelly ? JellyHue.sky.ink:.white).background(palette == .jelly ? JellyHue.sky.paint:LinearGradient(colors:[.ocean,.indigo],startPoint:.topLeading,endPoint:.bottomTrailing),in:.rect(cornerRadius:25))
    }
    func disclosure(_ id:Int,_ name:String,_ icon:String,_ value:String)->some View {
        Button { withAnimation(reduced ? nil:.snappy(duration:0.28)){expanded = expanded==id ? 0:id} } label:{
            RowLabel(name,icon,.iris,expanded==id ? "收起":value)
        }.buttonStyle(TouchFeedback())
    }
    var bandOptions: some View {
        VStack(spacing:14) {
            Picker("制式",selection:$nr){Text("5G").tag(true);Text("4G").tag(false)}.pickerStyle(.segmented).onChange(of:nr){bands=""}
            Text("当前频段锁定值  "+d.data.string(nr ? "nr_band_lock":"lte_band_lock").value).font(.footnote).foregroundStyle(.secondary)
            TextField("输入设备支持的频段，如 41,78",text:$bands).keyboardType(.numbersAndPunctuation).textFieldStyle(.roundedBorder)
            HStack {
                lock("").buttonStyle(.glass)
                lock(bands).buttonStyle(.glassProminent).disabled(!valid)
            }
        }.padding(.horizontal,18).padding(.bottom,18)
    }
    var valid:Bool {
        !bands.isEmpty && bands.split(separator:",",omittingEmptySubsequences:false).allSatisfy{(1...1024).contains(Int($0) ?? 0)}
    }
    func lock(_ value:String)->some View {
        let name=value.isEmpty ? "解除锁定":"锁定频段"
        return Confirm(name,value.isEmpty ? "解除频段锁定？":"锁定 \(nr ? "5G" : "4G") 频段 \(value)？",warning,nr ? "NR_BAND_LOCK":"LTE_BAND_LOCK",[nr ? "nr_band_lock":"lte_band_lock":value],warning:true) {
            Text(name).frame(maxWidth:.infinity)
        }
    }
    var cellOptions: some View {
        VStack(spacing:12) {
            if d.cells.isEmpty { Text("未发现可锁定的邻区").foregroundStyle(.secondary) }
            ForEach(d.cells.indices,id:\.self) { i in
                let cell=d.cells[i]
                let pci=cell.string("pci"),freq=cell.string("earfcn"),rat=cell.string("rat")
                Confirm("锁定","锁定小区 \(pci)？",warning,"CELL_LOCK",["pci":pci,"earfcn":freq,"rat":rat],warning:true) {
                    Text("\(rat) · PCI \(pci) · \(freq)").frame(maxWidth:.infinity)
                }.disabled(pci.isEmpty || freq.isEmpty || rat.isEmpty)
            }
            Confirm("解除","解除小区锁定？",warning,"UNLOCK_ALL_CELL",[:],warning:true){ Text("解除小区锁定") }
        }.buttonStyle(.glass).padding(.bottom,18)
    }
}

struct Devices: View {
    @AppStorage("palette") private var palette=Palette.mint
    @State private var selected:Int?
    @Environment(Device.self) var d
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        Detail(title:"设备",subtitle:"中兴 F50 Pro  ·  UFI-TOOLS "+d.version) {
            RoundAction("设置","gearshape"){d.config=true}
        } content:{
            if palette == .jelly {
                HStack {
                    Label("联网设备",systemImage:"desktopcomputer")
                    Spacer()
                    Text(d.stationTime == nil ? "—":d.stationCount+" 台")
                }.font(.headline).padding(18).foregroundStyle(JellyHue.lime.ink)
                    .background(JellyHue.lime.paint,in:.rect(cornerRadius:23))
            }
            Block(palette == .jelly ? "设备列表":"联网设备 · "+d.stationCount) {
                if d.stations.isEmpty { Text(d.stationTime == nil ? "暂未获取设备列表":"暂无联网设备").foregroundStyle(.secondary).padding() }
                ForEach(d.stations.indices,id:\.self) { i in
                    if i>0 { Rule() }
                    let s=d.stations[i]
                    let name=s.string("hostname","hostName","host_name","name","station_name","device_name")
                    let mac=name.localizedCaseInsensitiveContains("mac")
                    let pad=name.localizedCaseInsensitiveContains("pad")
                    let mini=name.lowercased().replacingOccurrences(of:" ",with:"").contains("macmini")
                    Button { withAnimation(reduced ? nil:.snappy(duration:0.25)){ selected=selected==i ? nil:i } } label:{
                        RowLabel(name.isEmpty ? "未命名设备":name,mini ? "macmini" : mac ? "laptopcomputer" : pad ? "ipad":"iphone",mac ? .iris : pad ? .lagoon:.ocean,s.string("band","wifi_band","connect_type"))
                    }.buttonStyle(TouchFeedback())
                    if selected==i {
                        let ip=s.string("ip_addr","ip","ip_address")
                        let addr=s.string("mac_addr","mac","mac_address")
                        VStack(alignment:.leading,spacing:6) {
                            if (try? Endpoint(ip,1,remote:false)) != nil { Text("局域网地址  "+ip) }
                            Text(addr.isEmpty ? "设备未提供硬件地址":"MAC 尾号  "+String(addr.suffix(5)))
                        }.font(.footnote).foregroundStyle(.secondary).padding(.bottom,14)
                    }
                }
            }
            Block("设备控制") {
                if let ep=try? Device.endpoint(d.remote),let url=URL(string:ep.root) {
                    Link(destination:url){RowLabel("Wi-Fi 设置","wifi",.ocean,"设备后台")}.buttonStyle(TouchFeedback())
                    Rule()
                }
                control("性能模式","performance_mode","PERFORMANCE_MODE_SETTING","slider.horizontal.3",.iris)
                Rule()
                control("指示灯","indicator_light_switch","INDICATOR_LIGHT_SETTING","lightbulb",.lagoon)
            }
            StorageSection()
            Block("设备信息"){
                RowLabel("设备型号","cpu",.ocean,d.data.string("model").value,action:false)
                Rule()
                RowLabel("CPU 温度","thermometer.medium",.orange,Metrics.temperature(d.data.string("cpu_temp")),action:false)
            }
        }
    }
    func control(_ name:String,_ field:String,_ action:String,_ icon:String,_ color:Color)->some View {
        let state=d.data.string(field),valid=["0","1"].contains(state)
        let on=state=="1",verb=on ? "关闭":"开启"
        return Confirm(verb,verb+name+"？","将更改 F50 Pro 的\(name)设置。",action,[field:on ? "0":"1"]) {
            RowLabel(name,icon,color,valid ? (on ? "已开启":"已关闭"):"未获取",action:valid)
        }.buttonStyle(TouchFeedback()).disabled(!valid)
    }
}
extension String {
    var isPhone: Bool {
        let digits = hasPrefix("+") ? dropFirst() : self[...]
        return (1...20).contains(digits.count) && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }
}

struct Phone: View {
    @AppStorage("palette") private var phonePalette=Palette.mint
    @Environment(Device.self) var d
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var number = ""
    @FocusState private var editNumber:Bool
    @AppStorage("automaticAudio") private var automatic=true
    var audioNotice:String{automatic ? "接通后将自动开启麦克风并接入音频。":"接通后点「接入音频」。"}
    @State private var bridge=VoiceSession()
    @State private var connect=false
    @Environment(\.scenePhase) private var scene
    @State private var state:Int?
    @State private var checked=false
    var inCall:Bool { (state ?? -1)>=0 || d.callPending || d.callSent != nil }
    var callLabel:String {
        guard let state else {return checked ? "设备未返回可用的通话状态":"检测中"}
        return state == -1 ? "空闲" : ["通话中","已保持","拨号中","振铃中","有来电","呼叫等待","设备等待选卡","正在挂断"][state]
    }
    @State private var help=false
    var callButtons:some View {
        HStack(spacing:12) {
            if d.callPending || (d.callSent != nil && (state == -1 || state==nil)) {
                ProgressView().frame(width:64,height:64)
            }else if state == -1 {
                Confirm("拨打","用 F50 拨打 "+number+"？","将使用 F50 的默认语音卡拨出，可能产生话费。"+audioNotice,"CALL",["op":"dial","number":number,"audio":automatic ? "auto":"manual"]){
                    callIcon("用 F50 拨打","phone.fill")
                }.disabled(!number.isPhone)
            } else if state != nil {
                if state==4 {
                    Confirm("接听","在 F50 上接听？",audioNotice,"CALL",["op":"answer","audio":automatic ? "auto":"manual"]){callIcon("接听","phone.fill")}
                }
                Confirm("挂断","结束设备通话？","将结束当前 F50 通话。","CALL",["op":"hang"],warning:true){callIcon("挂断","phone.down.fill")}.tint(.red)
            } else {
                Button {} label:{callIcon("设备不可用","phone.down.fill")}.disabled(true)
            }
        }
    }
    func callIcon(_ title:String,_ icon:String)->some View {
        Image(systemName:icon).font(.title2.bold()).foregroundStyle(.white).frame(width:64,height:64).accessibilityLabel(title)
    }
    var statusText:String {
        if !inCall && (number.contains("*") || number.contains("#")) { return "仅支持数字和开头的 +" }
        if !d.online {return "设备离线"}
        if d.callPending || (state == -1 || state==nil) && !d.callFeedback.isEmpty {return d.callFeedback}
        if state==0 && !bridge.status.isEmpty{return bridge.status}
        if state==0 {return "已接通 · 可以接入音频"}
        if state==2 || state==3 {return callLabel+" · 等待对方接听"}
        if state==nil && checked{return "无法获取通话状态，请检查 F50 高级功能"}
        return callLabel
    }
    func keypad(_ diameter:CGFloat)->some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:3),spacing:diameter*0.18) {
            ForEach(0..<12,id:\.self) { i in
                let key=Array("123456789*0#")[i]
                Button {
                    editNumber=false
                    if number.count<20 { number.append(key) }
                } label:{
                    VStack(spacing:0) {
                        Text(String(key)).font(.system(size:diameter*0.39,weight:.medium,design:.rounded))
                        if !letters[i].isEmpty {
                            Text(letters[i]).font(.system(size:10,weight:.semibold)).tracking(1.1).foregroundStyle(.secondary)
                        }
                    }.frame(width:diameter,height:diameter)
                        .foregroundStyle(Color.ink)
                        .background(Color.paper,in:.circle)
                        .overlay{Circle().stroke(Color.white.opacity(0.48),lineWidth:0.8)}
                        .shadow(color:Color.indigo.opacity(0.045),radius:8,y:4)
                }.buttonStyle(TouchFeedback()).accessibilityLabel(String(key))
            }
        }.frame(maxWidth:diameter*4.1)
    }
    var controls:some View {
        ZStack {
            HStack {
                Button {editNumber.toggle()} label:{
                    Image(systemName:editNumber ? "keyboard.chevron.compact.down":"keyboard").frame(width:48,height:48)
                }.accessibilityLabel("系统键盘")
                Spacer()
                Button {if !number.isEmpty {number.removeLast()}} label:{
                    Image(systemName:"delete.left").frame(width:48,height:48)
                }.accessibilityLabel("退格").disabled(number.isEmpty).opacity(number.isEmpty ? 0.25:1)
            }.buttonStyle(TouchFeedback()).font(.title2).foregroundStyle(.secondary)
                .opacity(inCall ? 0:1).disabled(inCall).accessibilityHidden(inCall)
            callButtons.buttonStyle(.glassProminent).buttonBorderShape(.circle).tint(phonePalette == .jelly ? Color.ocean:phonePalette.accent)
        }.frame(maxWidth:302,minHeight:82)
    }
    let letters = ["","ABC","DEF","GHI","JKL","MNO","PQRS","TUV","WXYZ","","+",""]
    var body:some View {
        GeometryReader { bounds in
          let size=min(92,max(64,min((bounds.size.width-62)/3.25,(bounds.size.height-330)/4.54)))
          EdgeScroll {
            VStack(spacing:14) {
                Heading("电话","F50 Pro · "+d.simLabel) {
                    RoundAction("通话能力检测","waveform"){help=true}
                        .sheet(isPresented:$help){VoiceInspector{help=false}}
                }
                Spacer(minLength:0)
                VStack(spacing:8) {
                    if inCall {
                        Text(state==4 ? "F50 来电":"F50 Pro").font(.title.bold()).frame(height:49)
                    } else {
                        TextField("输入号码",text:$number).keyboardType(.phonePad).multilineTextAlignment(.center)
                        .font(.system(size:34,weight:.medium,design:.rounded)).textContentType(.telephoneNumber)
                        .focused($editNumber).frame(height:49)
                    }
                    Text(statusText).font(.footnote).foregroundStyle(Color(uiColor:.label).opacity(0.78))
                        .lineLimit(1).minimumScaleFactor(0.7).frame(height:21)
                }.padding(.vertical,8)
                if inCall {
                    Spacer()
                    Image(systemName:bridge.busy ? "waveform.circle.fill":"phone.circle.fill")
                        .font(.system(size:82)).foregroundStyle(Color.lagoon)
                    Button(bridge.busy ? "断开音频":state==0 ? "接入音频":automatic ? "等待接通":"接通后可接入音频"){
                        if bridge.busy{bridge.stop()}else{connect=true}
                    }.buttonStyle(.glassProminent).disabled(state != 0 || d.callPending).padding()
                    Text(state==6 ? "请在设备上设置默认语音卡。":state==0 ? "断开音频不会挂断电话。":state==4 || state==2 ? audioNotice:"请等待 F50 返回通话状态。").font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                }else{
                    keypad(size)
                    Spacer(minLength:0)
                }
                controls
            }.padding(.horizontal,20).padding(.top,16).padding(.bottom,24)
                .frame(maxWidth:.infinity,minHeight:bounds.size.height)
          }
        }.alert("接入当前 F50 通话？",isPresented:$connect){
            Button("取消",role:.cancel){}
            Button("接入音频"){if let api=d.client,state==0,scene == .active{bridge.run(api,live:true)}}
        }message:{Text("麦克风声音将传给 F50 通话对方。请保持前台，离开此页将断开音频，请单独挂断电话。")}
        .onChange(of:scene){if scene == .background{d.handoff.cancel();bridge.stop()}}
        .onChange(of:number){if !d.callPending && d.callSent==nil {d.callFeedback=""}}
        .onChange(of:help){if help{d.handoff.cancel();bridge.stop()}}
        .onDisappear{d.handoff.cancel();bridge.stop()}
        .animation(reduced ? nil:.smooth(duration:0.26),value:inCall)
        .onChange(of:inCall){if inCall {editNumber=false}}
        .task(id:"\(d.page)-\(d.revision)-\(d.online)-\(d.callRound)") {
            bridge.stop();state=nil; checked=false
            guard d.page==3,d.online,let api=d.client else {return}
            while !Task.isCancelled && api === d.client {
                if !d.busy {
                    let next=try? await api.callStatus()
                    guard !Task.isCancelled,api === d.client else {return}
                    if let next,next>=0 {
                        d.callSent=nil;d.callFeedback=""
                    } else if let sent=d.callSent,sent.timeIntervalSinceNow < -12 {
                        d.callSent=nil
                        d.callFeedback=next==nil ? "状态未知，请先核实通话，避免重拨。":"未建立通话，请检查 F50 默认语音卡。"
                    } else if next == -1,let previous=state,previous>=0{
                        d.callFeedback=previous==2 || previous==3 ? "通话未接通，设备已挂断。":"通话已结束"
                    }
                    if next != 0 {bridge.stop();bridge.status=""}
                    state=next; checked=true
                    if d.handoff.consume(next),automatic,scene == .active,!help,!d.config,d.page==3 {
                        bridge.run(api,live:true)
                    }
                }
                do {try await Task.sleep(for:.milliseconds(d.callSent != nil || (state ?? -1)>=0 ? 850:2500))} catch {return}
            }
        }
    }
}
