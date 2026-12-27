import SwiftUI

extension Client {
    func inspectVoice() async throws -> VoiceReport {
        guard let url=Bundle.main.url(forResource:"VoiceProbe",withExtension:"txt") else {throw Problem.response}
        let command=try String(contentsOf:url,encoding:.utf8)
        return try VoiceReport(await monitorRequest(command))
    }
}

struct VoiceInspector:View {
    let dial:()->Void
    @Environment(Device.self) var d
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var audio=VoiceCheck()
    @State private var report:VoiceReport?
    @State private var running=false
    @State private var failure=""
    @State private var copied=false
    func scan(advanced:Bool) {
        guard let api=d.client,d.online,!running else {return}
        running=true;report=nil;failure="";copied=false
        Task {
            defer {running=false}
            do {
                let result:VoiceReport
                if advanced {
                    result=try VoiceReport(await api.advancedVoiceInventory())
                    guard result.advanced else {throw Problem.response}
                } else { result=try await api.inspectVoice() }
                guard api === d.client,d.online else {throw Problem.offline}
                report=result
            } catch {failure=advanced ? "高级检测未完成，请检查设备连接和 UFI-TOOLS 高级功能。":error.localizedDescription}
        }
    }
    var body:some View {
        NavigationStack {
            EdgeScroll {
                VStack(alignment:.leading,spacing:16) {
                    VStack(alignment:.leading,spacing:12) {
                        Label("F50 Pro · "+d.simLabel,systemImage:"simcard.fill").font(.headline)
                        Text("先在空闲时测试音频桥。接通后默认自动接入音频，可在设置中关闭。请保持电话页在前台，实际声音仍待验证。").font(.subheadline)
                        HStack {
                            ForEach(["volte","vonr"],id:\.self){ k in
                                Text((k=="volte" ? "VoLTE":"VoNR")+"  "+(d.voice[k].map{$0 ? "已开启":"已关闭"} ?? "未获取")).font(.footnote).foregroundStyle(.secondary)
                                Spacer()
                            }
                        }
                    }.panel()
                    BridgeTest(dial:dial)
                    VStack(alignment:.leading,spacing:12) {
                        Label("通话能力检测",systemImage:"waveform").font(.headline)
                        Text("高级检测使用 UFI-TOOLS 管理权限，只读检查音频路由和端口权限。请在可信网络使用。不拨号、不录音、不修改设置。").font(.footnote).foregroundStyle(.secondary)
                        if let report {
                            LabeledContent("对方声音输入",value:report.rx ? "已声明":"未检测到")
                            LabeledContent("麦克风回传",value:report.tx ? "已声明":"未检测到")
                            if report.advanced {
                                LabeledContent("检测权限",value:report.rows.contains("MODE admin") ? "管理员":"受限")
                                LabeledContent("09 · 语音采集",value:report.access(capture:true))
                                LabeledContent("18 · 语音播放",value:report.access(capture:false))
                            } else {
                                LabeledContent("可见音频端点",value:report.rows.contains("PCM visible") ? String(report.nodes.count):"无法读取")
                            }
                            Text("端口权限仅供排查，双向通话还需验证。").font(.footnote).foregroundStyle(.secondary)
                        }
                        if !failure.isEmpty {Text(failure).foregroundStyle(.red).font(.footnote)}
                        Button { scan(advanced:true) } label: {
                            Text(running ? "检测中…":"高级只读检测").font(.headline).frame(maxWidth:.infinity,minHeight:36)
                        }.buttonStyle(.glassProminent).disabled(!d.online || running)
                        Button("基础检测（普通权限）"){scan(advanced:false)}
                            .frame(maxWidth:.infinity,minHeight:40).disabled(!d.online || running)
                    }.panel()
                    if let report {
                        Button { UIPasteboard.general.string=report.report;copied=true } label:{
                            Label(copied ? "报告已复制":"复制检测报告",systemImage:copied ? "checkmark":"doc.on.doc").frame(maxWidth:.infinity,minHeight:36)
                        }.buttonStyle(.glass)
                        DisclosureGroup("查看报告") {
                            Text(report.report).font(.system(.caption,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                        }.panel()
                    }
                    VStack(alignment:.leading,spacing:12) {
                        Label("iPhone 音频测试",systemImage:"mic").font(.headline)
                        Text(audio.status).font(.footnote).foregroundStyle(.secondary)
                        Button(audio.running ? "停止测试":"测试麦克风和听筒"){audio.toggle()}
                            .buttonStyle(.glass).tint(audio.running ? .red:.lagoon)
                    }.panel()
                }.padding(20)
            }.backdrop(false).navigationTitle("设备通话").navigationBarTitleDisplayMode(.inline)
            .toolbar{ToolbarItem(placement:.confirmationAction){Button("完成",systemImage:"checkmark"){dismiss()}}}
        }.onDisappear {audio.cancel()}
        .onChange(of:phase){if phase == .background {audio.cancel()}}
    }
}
