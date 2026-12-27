import Foundation

struct VoiceReport {
    let advanced:Bool
    let rows:[String]
    init(_ raw:String) throws {
        let lines=raw.split(whereSeparator: \.isNewline).map(String.init)
        advanced=lines.first=="F50-AUDIO-2"
        guard advanced || lines.first=="F50-AUDIO-1",lines.last=="END",raw.utf8.count<65536 else {throw Problem.response}
        let allowed=["SDK ","ABI ","BOARD ","PCM ","NODE ","POLICY ","RX ","TX ","INJECT ","ROUTE ","ACCESS ","TOOL ","MODE ","PARAM ","PROFILE ","MIX "]
        var seen=Set<String>()
        rows=lines.dropFirst().dropLast().filter { line in
            line.count<=320 && allowed.contains(where:{line.hasPrefix($0)}) &&
            !line.contains("://") && line.range(of:"[0-9]{8,}|[0-9]+[.][0-9]+[.][0-9]+[.][0-9]+",options:.regularExpression)==nil &&
            seen.insert(line).inserted
        }
    }
    var rx:Bool {rows.contains("RX declared")}
    var tx:Bool {rows.contains("TX declared")}
    var nodes:[String] {rows.filter{$0.hasPrefix("NODE ")}}
    func access(capture:Bool) -> String {
        guard rows.contains("BOARD ums9632") else {return "型号待确认"}
        let marker=capture ? "00-09: FE_ST_VOICE_C " : "00-18: FE_ST_VOICE_PCM_P "
        let key=capture ? "pcmC0D9c" : "pcmC0D18p"
        guard nodes.contains(where:{$0.hasPrefix("NODE "+marker) && $0.contains(capture ? "capture 1":"playback 1")}),
              let row=rows.first(where:{$0.hasPrefix("ACCESS "+key+" ")}) else {return "未检出"}
        let prefix="ACCESS "+key+" "
        guard row==prefix+"both" || row==prefix+(capture ? "read":"write") else {return "权限不足"}
        return capture ? "有读权限":"有写权限"
    }
    var report:String { ([advanced ? "F50-AUDIO-2":"F50-AUDIO-1"]+rows+["END"]).joined(separator:"\n") }
}

enum VoiceRate:Int,CaseIterable {
    case narrow=8000, wide=16000, full=48000
    var samples:Int {rawValue/50}
}

/// 20 ms mono, signed 16-bit little-endian samples.
struct VoiceFrames {
    let bytes:Int
    init(rate:VoiceRate = .wide) {bytes=rate.samples*2}
    private var pending=Data()
    mutating func append(_ samples:Data,emit:(Data)->Void) {
        pending.append(samples)
        while pending.count>=bytes {
            let frame=Data(pending.prefix(bytes))
            pending.removeFirst(bytes)
            emit(frame)
        }
    }
}
