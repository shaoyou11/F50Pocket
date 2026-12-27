import Foundation

enum Metric:String,CaseIterable,Identifiable {
    case usage="每日用量", signal="信号强度", clients="联网设备", heat="CPU 温度"
    var id:String{rawValue}
    func format(_ value:Double?)->String{
        guard let v=value,v.isFinite else{return "—"}
        switch self {
        case .usage:
            if v==0 {return "0 B"}
            if v>=1073741824{return String(format:"%.2f GB",v/1073741824)}
            if v>=1048576{return String(format:"%.1f MB",v/1048576)}
            if v>=1024{return String(format:"%.1f KB",v/1024)}
            return String(format:"%.0f B",v)
        case .signal:return String(format:"%.0f dBm",v)
        case .clients:return String(format:"%.0f 台",v)
        case .heat:return String(format:"%.1f °C",v)
        }
    }
}

struct Days {
    static let calendar:Calendar = {
        var c=Calendar(identifier:.gregorian)
        c.timeZone=TimeZone(identifier:"Asia/Shanghai")!
        return c
    }()
    static func key(_ date:Date)->String {
        let c=calendar.dateComponents([.year,.month,.day],from:date)
        return String(format:"%04d-%02d-%02d",c.year!,c.month!,c.day!)
    }
    static func range(_ count:Int,now:Date)->[Date] {
        (0..<count).compactMap{calendar.date(byAdding:.day,value: -$0,to:calendar.startOfDay(for:now))}
    }
    static func usage(_ object:Object,days:[Date])throws->[String:Double]{
        guard object.string("result")=="success",let records=object.rows("usage") else{throw Problem.response}
        let valid=Set(days.map(key))
        var result=[String:Double]()
        for r in records {
            let date=r.string("date")
            guard valid.contains(date),let n=Double(r.string("usage")),n.isFinite,n>=0 else{continue}
            result[date]=n
        }
        return result
    }
}

/// Only daily aggregate values are stored. Signal and temperature show the sample mean;
/// clients show the maximum simultaneous count (no device identifiers).
struct DaySummary:Codable {
    var signalTotal=0.0, heatTotal=0.0
    var signals=0, heats=0
    var peak:Int?
    mutating func add(_ data:Object,clients:Int?){
        if let s=Double(data.string("Z5g_rsrp","lte_rsrp")),(-160 ... -20).contains(s){
            signalTotal+=s;signals+=1
        }
        if let c=Metrics.celsius(data.string("cpu_temp")){
            heatTotal+=c;heats+=1
        }
        if let clients {peak=max(peak ?? 0,clients)}
    }
    func value(_ metric:Metric)->Double?{
        switch metric{
        case .heat:return heats>0 ? heatTotal/Double(heats):nil
        case .signal:return signals>0 ? signalTotal/Double(signals):nil
        case .clients:return peak.map(Double.init)
        case .usage:return nil
        }
    }
}

struct DayLog {
    private(set) var values=[String:DaySummary]()
    private var id=""
    private var saved=Date.distantPast
    private var lastDay=""
    mutating func record(_ data:Object,clients:Int?,endpoint:Endpoint,now:Date=Date()){
        let storage="observations.v1."+endpoint.key
        if storage != id{
            flush()
            id=storage
            values=(UserDefaults.standard.data(forKey:id).flatMap{try? JSONDecoder().decode([String:DaySummary].self,from:$0)}) ?? [:]
            lastDay=""
        }
        let key=Days.key(now)
        let changed=key != lastDay
        if changed {
            let valid=Set(Days.range(30,now:now).map(Days.key))
            values=values.filter{valid.contains($0.key)}
            lastDay=key
        }
        values[key,default:DaySummary()].add(data,clients:clients)
        if changed || now.timeIntervalSince(saved)>=45 {flush()}
    }
    mutating func flush(){
        guard !id.isEmpty,let data=try? JSONEncoder().encode(values) else{return}
        UserDefaults.standard.set(data,forKey:id)
        saved=Date()
    }
}
