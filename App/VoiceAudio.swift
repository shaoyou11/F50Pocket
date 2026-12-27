import AVFoundation
import Foundation

/// The transport receives only complete frames. Playback is bounded to 160 ms.
final class VoiceAudio: @unchecked Sendable {
    enum Failure:Error { case noRoute }
    private let engine=AVAudioEngine()
    private let player=AVAudioPlayerNode()
    private let gate=NSLock()
    private var active=false
    private var queued=0
    private var tapped=false
    private var frames:VoiceFrames
    private let rate:VoiceRate
    private let pcm:AVAudioFormat
    private let playback:AVAudioFormat
    init(rate:VoiceRate = .wide) {
        self.rate=rate
        frames=VoiceFrames(rate:rate)
        pcm=AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:Double(rate.rawValue),channels:1,interleaved:false)!
        playback=AVAudioFormat(standardFormatWithSampleRate:Double(rate.rawValue),channels:1)!
    }
    @MainActor func start(send:@escaping @Sendable (Data)->Void) throws {
        let session=AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord,mode:.voiceChat,options:[.allowBluetoothHFP])
        try session.setPreferredIOBufferDuration(0.02)
        try session.setActive(true)
        do {
            let mic=engine.inputNode
            try mic.setVoiceProcessingEnabled(true)
            let source=mic.outputFormat(forBus:0)
            guard source.sampleRate>0,source.channelCount>0,let converter=AVAudioConverter(from:source,to:pcm) else {throw Failure.noRoute}
            engine.attach(player)
            engine.connect(player,to:engine.mainMixerNode,format:playback)
            mic.installTap(onBus:0,bufferSize:AVAudioFrameCount(source.sampleRate*0.02),format:source) { [weak self] buffer,_ in
                guard let self,self.gate.withLock({self.active}) else {return}
                let size=AVAudioFrameCount(ceil(Double(buffer.frameLength)*Double(self.rate.rawValue)/source.sampleRate))+64
                guard let out=AVAudioPCMBuffer(pcmFormat:self.pcm,frameCapacity:size) else {return}
                var consumed=false
                let result=converter.convert(to:out,error:nil) { _,status in
                    if consumed {status.pointee = .noDataNow;return nil}
                    consumed=true;status.pointee = .haveData;return buffer
                }
                guard result != .error,let p=out.int16ChannelData?[0] else {return}
                self.frames.append(Data(bytes:p,count:Int(out.frameLength)*2),emit:send)
            }
            tapped=true
            engine.prepare()
            try engine.start()
            player.play()
            gate.withLock {active=true}
        } catch {stop();throw error}
    }
    func play(_ data:Data) {
        guard data.count==rate.samples*2,let buffer=AVAudioPCMBuffer(pcmFormat:playback,frameCapacity:AVAudioFrameCount(rate.samples)),
              let samples=buffer.floatChannelData?[0] else {return}
        data.withUnsafeBytes { bytes in
            for i in 0..<rate.samples {
                samples[i]=Float(Int16(littleEndian:bytes.loadUnaligned(fromByteOffset:i*2,as:Int16.self)))/32768
            }
        }
        buffer.frameLength=AVAudioFrameCount(rate.samples)
        gate.lock()
        defer {gate.unlock()}
        guard active,queued<8 else {return}
        queued+=1
        player.scheduleBuffer(buffer,completionCallbackType:.dataPlayedBack) { [weak self] _ in
            guard let self else {return}
            self.gate.withLock {self.queued=max(0,self.queued-1)}
        }
    }
    @MainActor func stop() {
        gate.withLock {active=false}
        if tapped {engine.inputNode.removeTap(onBus:0);tapped=false}
        player.stop()
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
    }
}

private final class Clip: @unchecked Sendable {
    private let lock=NSLock()
    private var frames=[Data]()
    private var collecting=true
    func put(_ frame:Data) {lock.withLock{if collecting && frames.count<100 {frames.append(frame)}}}
    func take()->[Data] {lock.withLock{collecting=false;let result=frames;frames=[];return result}}
}

@MainActor @Observable final class VoiceCheck {
    var running=false
    var status="说两秒话，再从听筒或耳机听回放。仅在本机处理，不保存录音。"
    private var task:Task<Void,Never>?
    func cancel(){task?.cancel()}
    func toggle(){
        if running {cancel();return}
        running=true
        task=Task {
            defer {running=false;task=nil}
            guard await AVAudioApplication.requestRecordPermission() else {
                status="请在系统设置中允许使用麦克风。";return
            }
            let audio=VoiceAudio()
            let clip=Clip()
            do {
                try Task.checkCancellation()
                try audio.start { clip.put($0) }
                defer {audio.stop()}
                status="请说话，正在采集两秒声音…"
                try await Task.sleep(for:.milliseconds(2150))
                let frames=clip.take()
                guard frames.count>=50,frames.contains(where:{$0.contains(where:{$0 != 0})}) else {
                    status="没有采集到足够的声音，请检查麦克风。";return
                }
                status="正在本机回放，请留意听筒或耳机。"
                for frame in frames {
                    try Task.checkCancellation()
                    audio.play(frame)
                    try await Task.sleep(for:.milliseconds(20))
                }
                try await Task.sleep(for:.milliseconds(180))
                status="回放结束。此项只测试 iPhone，不代表 F50 已接通。"
            } catch is CancellationError {status="已停止，不保留录音。"}
            catch {status="音频设备不可用，请结束其他通话后重试。"}
        }
    }
}
