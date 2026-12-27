import SwiftUI

@main struct F50Pocket: App {
    @UIApplicationDelegateAdaptor(Notifications.self) var delegate
    @State private var device = Device()
    var body: some Scene {
        WindowGroup { Root().environment(device) }
    }
}

struct Root: View {
    @AppStorage("palette") var palette=Palette.mint
    @AppStorage("mode") var mode=DisplayMode.auto
    @Environment(Device.self) var d
    @Environment(\.scenePhase) var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("speedAlert") private var speedAlert=false
    @AppStorage("dayAlert") private var dayAlert=false
    @State private var slowSince:Date?
    @State private var lastSample:Date?
    @State private var warned=false
    @State private var warnedDay=""
    private func watchSpeed(){
        guard phase == .active,d.online,let sample=d.history.last else {
            slowSince=nil;warned=false;lastSample=nil;return
        }
        if dayAlert,let used=Double(d.data.string("daily_data")),used>=2147483648 {
            let day=Days.key(sample.time)+d.simLabel
            if warnedDay != day {warnedDay=day;d.notice="今日流量已达 2 GB"}
        }
        if !speedAlert || sample.down>=1048576 || sample.down<0 || sample.time.timeIntervalSince(lastSample ?? .distantPast)>8{
            slowSince=nil;warned=false
        }
        lastSample=sample.time
        guard speedAlert,sample.down>=0,sample.down<1048576 else{return}
        if slowSince==nil{slowSince=sample.time}
        if let start=slowSince,!warned,sample.time.timeIntervalSince(start)>=30{
            warned=true;d.notice="下载速度已连续 30 秒低于 1 MB/s"
        }
    }
    var body: some View {
        @Bindable var d = d
        VStack(spacing:0){
            mainTabs
            if palette == .jelly { JellyDock() }
        }
        .background((palette == .jelly ? palette.sky:Color.adaptive(0xF6F8FE,0x0C1220)).ignoresSafeArea())
        .onChange(of:d.history.last?.id){watchSpeed()}
        .onChange(of:speedAlert){slowSince=nil;warned=false}
        .onChange(of:dayAlert){warnedDay=""}
        .tint(palette.accent)
        .preferredColorScheme(mode.scheme)
        .task(id:"\(d.revision)-\(phase != .background)") { if phase != .background { await d.run() } }
        .onChange(of:Push.shared.openInbox,initial:true) {
            if Push.shared.openInbox {
                d.page=2; Push.shared.openInbox=false
                Task {await d.details()}
            }
        }
        .onChange(of:d.page) { if d.page != 3 {d.handoff.cancel()}; d.readStatus=""; Task { await d.details() } }
        .onChange(of:phase) { _,p in if p == .background { d.log.flush();d.handoff.cancel(); d.client = nil; d.clear(); d.status = "正在连接" } }
        .sheet(isPresented:$d.config){ Settings() }
        .overlay { if d.busy { ProgressView("正在提交…").padding(22).glassEffect(in:.rect(cornerRadius:22)) } }
        .overlay { if phase != .active { Color(uiColor:.systemBackground).ignoresSafeArea() } }
        .overlay(alignment:palette == .jelly ? .bottom:.top) {
            if let notice = d.notice {
                if palette == .jelly {
                    Label(notice,systemImage:"checkmark.circle").font(.subheadline.bold())
                        .foregroundStyle(.white).padding(.vertical,12).padding(.horizontal,18)
                        .background(Color(white:0.12),in:.capsule).padding(.bottom,85)
                        .transition(.move(edge:.bottom).combined(with:.opacity)).allowsHitTesting(false)
                }else{Label(notice,systemImage:"checkmark.circle.fill").foregroundStyle(.green)
                    .padding(.horizontal,18).padding(.vertical,12).glassEffect().allowsHitTesting(false)}
            }
        }
        .animation(palette == .jelly && !reduced ? .smooth(duration:0.28):nil,value:d.notice)
        .task(id:d.notice) {
            guard d.notice != nil else { return }
            do { try await Task.sleep(for:.seconds(2)); d.notice=nil } catch {}
        }
        .alert("F50 随行",isPresented:Binding(get:{ d.alert != nil },set:{ if !$0 { d.alert = nil } })) {
            Button("好",role:.cancel){}
        } message:{ Text(d.alert ?? "") }
    }
    @ViewBuilder private var mainTabs:some View {
        @Bindable var d = d
        TabView(selection:$d.page) {
            Tab("概览",systemImage:"square.grid.2x2.fill",value:0) { Home().backdrop(false).toolbarVisibility(palette == .jelly ? .hidden:.automatic,for:.tabBar) }
            Tab("网络",systemImage:"network",value:1) { NetworkPage().backdrop(false).toolbarVisibility(palette == .jelly ? .hidden:.automatic,for:.tabBar) }
            Tab("短信",systemImage:"bubble.left.and.bubble.right.fill",value:2) { Inbox().backdrop(false).toolbarVisibility(palette == .jelly ? .hidden:.automatic,for:.tabBar) }.badge(d.unread)
            Tab("电话",systemImage:"phone.fill",value:3) { Phone().backdrop(false).toolbarVisibility(palette == .jelly ? .hidden:.automatic,for:.tabBar) }
            Tab("设备",systemImage:"externaldrive.connected.to.line.below.fill",value:4) { Devices().backdrop(false).toolbarVisibility(palette == .jelly ? .hidden:.automatic,for:.tabBar) }
        }
        .modifier(DockClip(enabled:palette == .jelly))
    }
}

private struct JellyDock:View{
    @Namespace private var indicator
    @Environment(Device.self) private var d
    @Environment(\.accessibilityReduceMotion) private var reduced
    private let tabs=["概览","网络","短信","电话","设备"]
    private let icons=["house","antenna.radiowaves.left.and.right","bubble.left","phone","externaldrive"]
    var body:some View{
        HStack(spacing:4){
            ForEach(0..<5,id:\.self){index in
                Button{d.page=index}label:{
                    Image(systemName:icons[index]).font(.system(size:20,weight:.medium))
                        .foregroundStyle(index==d.page ? Color.ink:Color.muted).frame(width:48,height:48)
                        .background{if d.page==index{Circle().fill(Color.paper).shadow(color:.black.opacity(0.1),radius:4,y:2).matchedGeometryEffect(id:"tab",in:indicator)}}
                        .overlay(alignment:.topTrailing){
                            if index==2 && d.unread>0{
                                Text(d.unread>99 ? "99+":"\(d.unread)").font(.caption2.bold()).foregroundStyle(.white).padding(.horizontal,4).frame(minWidth:16,minHeight:16).background(.pink,in:.capsule)
                            }
                        }
                }.buttonStyle(TouchFeedback()).accessibilityLabel(tabs[index]).accessibilityAddTraits(index==d.page ? .isSelected:[])
            }
        }.padding(8).background(.regularMaterial,in:.capsule).shadow(color:.black.opacity(0.1),radius:10,y:4)
            .animation(reduced ? nil:.spring(duration:0.34,bounce:0.18),value:d.page).padding(.vertical,4)
    }
}

private struct DockClip:ViewModifier{
    let enabled:Bool
    func body(content:Content)->some View{
        if enabled {content.clipped()}else{content}
    }
}
