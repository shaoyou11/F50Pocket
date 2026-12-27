import SwiftUI
import UserNotifications

struct PushSettings:View {
    @Environment(Device.self) var d
    @Environment(\.dismiss) var dismiss
    @Environment(\.accessibilityReduceMotion) var reduce
    @State private var confirmBoot=false
    @State private var confirmPreview=false
    @State private var chooseStart=false
    @State private var confirmOff=false
    let push=Push.shared
    var linked:Bool {push.enabled != nil && push.enabled==d.client?.endpoint.key && d.online}
    var active:Bool {linked && push.ready}
    var title:String {
        if push.busy {return "正在检查"}
        if push.enabled == nil {return "开启锁屏提醒"}
        if !linked {return "等待原设备连接"}
        return active ? "短信提醒已就绪":"等待设备确认"
    }
    @AppStorage("palette") private var palette=Palette.mint
    private var accent:Color {palette == .jelly ? .adaptive(0x336ABD,0x8FBEFF):palette.accent}
    private var summary:some View{
        VStack(alignment:.leading,spacing:14){
            HStack(spacing:12){
                Image(systemName:active ? "bell.badge.fill":"bell.fill")
                    .font(.title2).frame(width:48,height:48).background(.white.opacity(0.7),in:.circle)
                    .contentTransition(reduce ? .identity:.symbolEffect(.replace))
                VStack(alignment:.leading,spacing:4){
                    Text(title).font(.headline)
                    Text(push.status.isEmpty ? "F50 Pro  ·  "+d.simLabel:push.status)
                        .font(.subheadline).fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:0)
            }
            if push.enabled == nil || linked {
                Button{
                    if active {push.manage(d.client,disable:false)}
                    else {chooseStart=true}
                }label:{
                    Label(active ? "发送测试通知":push.enabled==nil ? "允许通知":"重新连接",systemImage:active ? "paperplane.fill":"bell")
                        .font(.subheadline.bold()).foregroundStyle(.white)
                        .frame(maxWidth:.infinity,minHeight:44)
                        .background(Color(white:0.14),in:.capsule)
                }.buttonStyle(TouchFeedback()).disabled(push.busy || !d.online)
            }
        }.padding(18).foregroundStyle(JellyHue.sky.ink)
            .background(JellyHue.sky.paint,in:.rect(cornerRadius:26))
    }
    private var options:some View{
        VStack(alignment:.leading,spacing:14){
            HStack(spacing:12){
                Gem(symbol:"power",color:.ocean,size:36)
                Toggle(isOn:Binding(get:{linked && push.boot.installed},set:{value in
                    if value {confirmBoot=true}
                    else if let api=d.client {push.configure(api,mode:.off)}
                })){
                    VStack(alignment:.leading,spacing:4){
                        Text("随设备启动").font(.body.weight(.semibold))
                        Text(push.checkingBoot ? "正在检查…":linked ? push.boot.title:d.online ? "同时开启短信通知":"请先连接设备")
                            .font(.caption).foregroundStyle(Color.muted)
                    }
                }.disabled(!d.online || d.client == nil || push.busy || push.checkingBoot)
            }
            Divider().padding(.leading,48)
            HStack(spacing:12){
                Gem(symbol:"text.bubble",color:.pink,size:36)
                Toggle(isOn:Binding(get:{push.preview},set:{on in
                    if on{confirmPreview=true}else if let api=d.client{push.setPreview(api,false)}
                })){
                    VStack(alignment:.leading,spacing:4){
                        Text("显示短信正文").font(.body.weight(.semibold))
                        Text(push.preview ? "发件人和前 140 字，可能含验证码":"仅提示收到新短信").font(.caption).foregroundStyle(Color.muted)
                    }
                }.disabled(!linked || push.busy)
            }
            Divider().padding(.leading,48)
            DisclosureGroup("运行与隐私"){
                VStack(alignment:.leading,spacing:10){
                    Text("请保持高级功能和文件共享开启。F50 每 8 秒检查一次未读数，期间已读的短信可能不会提醒。")
                    Text("开启预览后，发件人、正文预览、短信编号和时间经阿里云及 Apple 发送。关闭后仅发送新短信事件。锁屏内容由 iPhone 的「显示预览」控制。")
                    if linked{
                        Button("重新检查开机任务",systemImage:"arrow.clockwise"){
                            if let api=d.client{ Task{await push.checkBoot(api)} }
                        }.disabled(push.busy || push.checkingBoot)
                    }
                }.font(.footnote).foregroundStyle(Color.muted).padding(.top,8)
            }.font(.subheadline.weight(.medium)).padding(.leading,48)
        }.panel().tint(accent)
    }
    var body:some View {
        NavigationStack {
            EdgeScroll {
                VStack(spacing:16) {
                    summary
                    options
                    NotificationDelivery()
                    if linked {
                        Button("关闭短信通知",role:.destructive){confirmOff=true}
                            .font(.subheadline.weight(.medium)).foregroundStyle(.red).frame(minHeight:44).disabled(push.busy)
                    }
                }.padding(.horizontal,18).padding(.vertical,12)
                    .animation(reduce ? nil:.smooth(duration:0.24),value:active)
            }.backdrop(false).navigationTitle("短信通知").navigationBarTitleDisplayMode(.inline)
            .toolbar{ToolbarItem(placement:.cancellationAction){Button("关闭",systemImage:"xmark"){dismiss()}}}
            .tint(accent)
            .confirmationDialog("允许推送短信内容？",isPresented:$confirmPreview,titleVisibility:.visible){
                Button("开启正文预览"){if let api=d.client{push.setPreview(api,true)}}
            } message:{Text("发件人和正文预览会经阿里云及 Apple 发送，可能包含验证码。中转服务不保存短信内容。")}
            .task(id:linked && !push.busy){
                if linked && !push.busy,let api=d.client {await push.checkBoot(api)}
            }
            .confirmationDialog("开启短信通知",isPresented:$chooseStart,titleVisibility:.visible) {
                Button("开启通知并随设备启动"){if let api=d.client {push.start(api,withBoot:true)}}
                Button("仅开启通知"){if let api=d.client {push.start(api)}}
            } message:{Text("随设备启动会添加一条 UFI-TOOLS 开机任务，保留已有内容。下次重启时发送一次恢复测试通知。")}
            .confirmationDialog("开启随设备启动？",isPresented:$confirmBoot,titleVisibility:.visible){
                Button(linked ? "添加开机任务":"开启通知并添加开机任务"){
                    if let api=d.client {
                        if linked {push.configure(api,mode:.on)}
                        else {push.start(api,withBoot:true)}
                    }
                }
            } message:{Text("将向 F50 的 UFI-TOOLS 启动脚本添加一条短信检测任务，保留原有内容。下次重启发送一次测试通知。")}
            .confirmationDialog("关闭通知并移除开机任务？",isPresented:$confirmOff,titleVisibility:.visible){
                Button("关闭通知",role:.destructive){push.manage(d.client,disable:true)}
            }
        }
    }
}

private struct NotificationDelivery:View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var settings:UNNotificationSettings?
    @State private var lastDelivered:Date?
    let push=Push.shared
    private func receivedTime(_ date:Date)->String{
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"zh_CN")
        formatter.timeZone=TimeZone(identifier:"Asia/Shanghai")
        formatter.dateFormat="yyyy年M月d日 HH:mm:ss"
        return formatter.string(from:date)
    }
    func refresh() async {
        let center=UNUserNotificationCenter.current()
        settings=await center.notificationSettings()
        let items=await center.deliveredNotifications()
        lastDelivered=items.map(\.date).max()
        if let test=push.testing,items.contains(where:{$0.date>=test && $0.request.content.body=="推送已连通"}) {
            push.testing=nil;push.status="本机已收到测试通知。"
        }
    }
    func place(_ label:String,_ symbol:String,_ value:UNNotificationSetting)->some View {
        let on=value == .enabled
        let state=on ? "已开启":value == .disabled ? "未开启":"不可用"
        return VStack(spacing:6) {
            Image(systemName:symbol).font(.body.weight(.semibold))
            Text(label).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.75)
            Text(state).font(.caption2)
        }.frame(maxWidth:.infinity,minHeight:80)
            .foregroundStyle(on ? JellyHue.sky.ink:Color.muted)
            .background(on ? Color.adaptive(0xE7F1FF,0xBDD9FF):Color.secondary.opacity(0.08),in:.rect(cornerRadius:17))
    }
    var body:some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Text("iPhone 通知").font(.headline)
                Spacer()
                Button {
                    if let url=URL(string:UIApplication.openNotificationSettingsURLString) {openURL(url)}
                } label:{ Label("系统设置",systemImage:"arrow.up.right").font(.footnote.bold()) }.buttonStyle(.plain).foregroundStyle(Color.muted)
            }
            if let settings {
                HStack(spacing:8) {
                    place("锁定屏幕","lock",settings.lockScreenSetting)
                    place("通知中心","bell",settings.notificationCenterSetting)
                    place("横幅","rectangle.topthird.inset.filled",settings.alertSetting)
                }
                Group {
                    if settings.authorizationStatus == .denied { Text("请在系统设置中允许通知。") }
                    else if settings.authorizationStatus == .notDetermined { Text("允许通知后可查看提醒方式。") }
                    else if settings.scheduledDeliverySetting == .enabled {Text("已启用定时摘要。需要即时提醒时，请改为立即推送。")}
                    else if settings.lockScreenSetting == .disabled || settings.alertSetting == .disabled {
                        Text("要在锁屏和使用手机时看到提醒，请勾选锁定屏幕和横幅。")
                    }
                }.font(.footnote).foregroundStyle(.secondary)
                if let date=[lastDelivered,push.received].compactMap({$0}).max() {
                    Divider()
                    HStack{
                        Text("最近收到")
                        Spacer()
                        Text(receivedTime(date))
                    }.font(.footnote).foregroundStyle(Color.muted)
                }
            }
        }.panel()
        .task(id:phase) {if phase == .active { await refresh() }}
        .task(id:push.busy) {
            guard !push.busy else {return}
            await refresh()
            guard !Task.isCancelled else {return}
            if push.testing != nil {
                for _ in 0..<4 {
                    do {try await Task.sleep(for:.seconds(2))} catch {return}
                    await refresh()
                    if push.testing==nil {return}
                }
                if !push.busy && push.testing != nil { push.status="Apple 已接受请求，本机暂未检测到通知。";push.testing=nil }
            }
        }
    }
}
