import Foundation

@main struct UsageTests{
    static func main() throws{
        let now=ISO8601DateFormatter().date(from:"2026-12-31T16:01:00Z")!
        let days=Days.range(30,now:now)
        precondition(days.count==30 && Days.key(days[0])=="2027-01-01" && Days.key(days[1])=="2026-12-31")
        let payload:Object=["result":"success","usage":[
            ["date":"2027-01-01","usage":"0"],
            ["date":"2026-12-31","usage":"1073741824"],
            ["date":"2026-12-30","usage":"-1"],
            ["date":"2025-12-30","usage":"1000"]]]
        let values=try Days.usage(payload,days:days)
        precondition(values.count==2 && Metric.usage.format(values["2026-12-31"])=="1.00 GB")
        precondition(Metric.usage.format(nil)=="—" && Metric.usage.format(values["2027-01-01"])=="0 B")
        precondition((try? Days.usage(["result":"error"],days:days))==nil)
        var day=DaySummary()
        day.add(["cpu_temp":25580,"Z5g_rsrp":-91],clients:2)
        day.add(["cpu_temp":35.42,"lte_rsrp":-95],clients:1)
        day.add(["cpu_temp":999,"Z5g_rsrp":0],clients:nil)
        let restored=try JSONDecoder().decode(DaySummary.self,from:JSONEncoder().encode(day))
        precondition(restored.value(.heat)==30.5 && restored.value(.signal) == -93 && restored.value(.clients)==2)
        var h=AudioHandoff()
        precondition(!h.consume(0))
        h.arm(answer:false,now:now)
        precondition(!h.consume(-1,now:now) && !h.consume(2,now:now) && h.consume(0,now:now) && !h.consume(0,now:now))
        h.arm(answer:true,now:now)
        precondition(!h.consume(4,now:now) && h.consume(0,now:now))
        for stop in [nil,-1,1,4,6,7] as [Int?] {
            h.arm(answer:false,now:now)
            _=h.consume(2,now:now)
            precondition(!h.consume(stop,now:now) && !h.consume(0,now:now))
        }
        h.arm(answer:false,now:now)
        precondition(!h.consume(0,now:now.addingTimeInterval(100)))
        h.arm(answer:true);h.cancel();precondition(!h.consume(0))
        print("PASS · 时区跨年、用量缺失和零值、统计均值和峰值、自动音频一次性授权与失效")
    }
}
