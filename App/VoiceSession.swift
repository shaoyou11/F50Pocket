import SwiftUI
import CryptoKit
import AVFoundation

@MainActor @Observable final class VoiceSession {
    var status=""
    var busy=false
    var verified=false
    private var task:Task<Void,Never>?
    private var socket:VoiceLink?
    private var engine:VoiceAudio?
    func stop(){
        task?.cancel()
        socket?.stop()
        engine?.stop()
        engine=nil
    }
    func run(_ api:Client,live:Bool){
        guard !busy else{return}
        busy=true;verified=false
        status="检查 F50 语音路由…"
        task=Task {
            defer {
                engine?.stop();engine=nil
                socket?.stop();socket=nil
                busy=false;task=nil
            }
            do{
                if live {
                    guard try await api.callStatus()==0 else {throw BridgeFailure("F50 通话尚未接通。")}
                    guard await AVAudioApplication.requestRecordPermission() else {throw BridgeFailure("请允许使用麦克风。")}
                }
                try Task.checkCancellation()
                let key=Curve25519.Signing.PrivateKey()
                let (port,pin)=try await api.prepareBridge(publicKey:key.publicKey.rawRepresentation,live:live){text in self.status=text}
                try Task.checkCancellation()
                let link=VoiceLink(host:api.endpoint.host,port:port,pin:pin)
                socket=link
                let rate=try await link.begin(key)
                if !live{
                    try await link.verify()
                    verified=true
                    status="连接测试通过 · 50 帧已返回。请返回电话页拨号。"
                    return
                }
                try Task.checkCancellation()
                let audio=VoiceAudio(rate:rate)
                engine=audio
                try audio.start {frame in link.send(frame)}
                status="等待下行音频…"
                try await link.play(into:audio,rate:rate){
                    self.status="音频传输中 · \(rate.rawValue/1000) kHz"
                }
            }catch{status=Task.isCancelled ? "已断开":error.localizedDescription}
        }
    }
}

struct BridgeTest:View{
    let dial:()->Void
    @Environment(Device.self) var d
    @Environment(\.scenePhase) var phase
    @State private var session=VoiceSession()
    @State private var confirm=false
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            Label("双向音频桥 · 实验",systemImage:"waveform.path.ecg").font(.headline)
            Text("首次测试会以管理员权限在 F50 安装音频桥。只在可信直连网络使用。测试只回传合成数据，不拨号，不打开麦克风。").font(.footnote).foregroundStyle(.secondary)
            if !session.status.isEmpty{Text(session.status).font(.footnote)}
            if session.verified {
                Button("前往 F50 拨号",action:dial).buttonStyle(.glassProminent)
            }
            Button(session.busy ? "停止测试":session.verified ? "重新测试":"安装并测试连接"){
                if session.busy{session.stop()}else{confirm=true}
            }.buttonStyle(.glass).disabled(!d.online && !session.busy)
        }.panel()
        .alert("在 F50 上运行音频桥？",isPresented:$confirm){
            Button("取消",role:.cancel){}
            Button("安装并测试"){if let api=d.client{session.run(api,live:false)}}
        }message:{Text("程序约 4 MB，保留在设备供下次使用。每次手动连接时临时启动，断开后退出，不加入开机任务。")}
        .onDisappear{session.stop()}
        .onChange(of:phase){if phase == .background{session.stop()}}
        .onChange(of:d.revision){session.stop()}
    }
}
