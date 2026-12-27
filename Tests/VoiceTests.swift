import Foundation

@main struct VoiceTests {
    static func main() throws {
        let report=try VoiceReport("""
        F50-AUDIO-1
        SDK 33
        UNKNOWN test
        NODE 00-01: Voice Downlink : capture 1
        TX declared
        RX declared
        RX declared
        BOARD 1234567890
        END
        """)
        precondition(report.rx && report.tx && report.nodes.count==1 && report.rows.count==4)
        precondition((try? VoiceReport("incomplete")) == nil)
        let inaccessible=try VoiceReport("F50-AUDIO-1\nPCM unavailable\nEND")
        precondition(!inaccessible.rx && !inaccessible.tx && inaccessible.nodes.isEmpty)
        let raw="""
        F50-AUDIO-2
        BOARD ums9632
        MODE admin
        NODE 00-09: FE_ST_VOICE_C (*) :  : capture 1
        NODE 00-18: FE_ST_VOICE_PCM_P (*) :  : playback 1
        ACCESS pcmC0D9c read
        ACCESS pcmC0D18p write
        END
        """
        let admin=try VoiceReport(raw)
        precondition(admin.advanced && admin.report==raw && admin.access(capture:true)=="有读权限" && admin.access(capture:false)=="有写权限")
        let denied=try VoiceReport(raw.replacingOccurrences(of:" read",with:" write"))
        precondition(denied.access(capture:true)=="权限不足")
        for rate in VoiceRate.allCases {
            var frames=VoiceFrames(rate:rate)
            var bytes=Data()
            let stream=Data((0..<(rate.rawValue*4)).map{UInt8(truncatingIfNeeded:$0)})
            for i in stride(from:0,to:stream.count,by:333) {
                frames.append(Data(stream[i..<min(i+333,stream.count)])) { chunk in
                    precondition(chunk.count==rate.rawValue/25)
                    bytes.append(chunk)
                }
            }
            precondition(bytes==stream)
        }
        print("PASS · 端点识别、缺失权限、报告过滤、三种采样率各 100 帧 PCM 连续重组")
    }
}
