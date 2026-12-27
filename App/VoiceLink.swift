import Foundation
import Network
import CryptoKit


final class VoiceLink:@unchecked Sendable {
    private let socket:NWConnection
    private let queue=DispatchQueue(label:"F50.audio")
    private let lock=NSLock()
    private var outstanding=0
    private var epoch=0
    init(host:String,port:UInt16,pin:String) {
        let tls=NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions,.TLSv13)
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions,{ _,trust,complete in
            let ref=sec_trust_copy_ref(trust).takeRetainedValue()
            guard let chain=SecTrustCopyCertificateChain(ref) as? [SecCertificate],let leaf=chain.first else {complete(false);return}
            let actual=SHA256.hash(data:SecCertificateCopyData(leaf) as Data).map{String(format:"%02x",$0)}.joined()
            complete(actual==pin)
        },queue)
        let tcp=NWProtocolTCP.Options()
        tcp.noDelay=true
        socket=NWConnection(host:NWEndpoint.Host(host),port:NWEndpoint.Port(rawValue:port)!,using:NWParameters(tls:tls,tcp:tcp))
    }
    func stop(){socket.cancel()}
    private func watch(_ seconds:Int) {
        let stamp=lock.withLock {epoch+=1;return epoch}
        queue.asyncAfter(deadline:.now()+Double(seconds)){[weak self] in
            guard let self,self.lock.withLock({self.epoch==stamp}) else{return}
            self.stop()
        }
    }
    func read(_ size:Int) async throws -> Data {
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { continuation in
            socket.receive(minimumIncompleteLength:size,maximumLength:size){data,_,_,_ in
                if let data,data.count==size {continuation.resume(returning:data)}
                else {continuation.resume(throwing:BridgeFailure("音频连接中断，请直连 F50 后重试。"))}
            }
        }
    }
    func send(_ data:Data) {
        guard lock.withLock({if outstanding>=8{return false};outstanding+=1;return true}) else {stop();return}
        socket.send(content:data,completion:.contentProcessed{[weak self] error in
            guard let self else{return}
            self.lock.withLock {self.outstanding-=1}
            if error != nil {self.stop()}
        })
    }
    func begin(_ key:Curve25519.Signing.PrivateKey) async throws ->VoiceRate {
        socket.start(queue:queue)
        watch(8)
        let challenge=try await read(32)
        send(try key.signature(for:challenge))
        let code=try await read(1)[0]
        switch code {
        case 8:return .narrow
        case 16:return .wide
        case 1:throw BridgeFailure("设备语音端口与报告不符。")
        case 2:throw BridgeFailure("09 采集端口打开失败。")
        case 3:throw BridgeFailure("18 播放端口打开失败。")
        case 4:throw BridgeFailure("09 采集端口不接受当前音频参数。")
        case 5:throw BridgeFailure("18 播放端口不接受当前音频参数。")
        default:throw BridgeFailure("设备音频响应异常。")
        }
    }
    func verify() async throws {
        for i in 0..<50 {
            let pattern=Data((0..<640).map{UInt8(truncatingIfNeeded:$0+i)})
            send(pattern)
            guard try await read(640)==pattern else {throw BridgeFailure("回传数据不一致。")}
        }
    }
    func play(into audio:VoiceAudio,rate:VoiceRate,connected:@MainActor ()->Void) async throws {
        var count=0
        while true {
            if count%25==0 {watch(3)}
            let frame=try await read(rate.samples*2)
            audio.play(frame)
            if count==0 {await connected()}
            count+=1
        }
    }
}
