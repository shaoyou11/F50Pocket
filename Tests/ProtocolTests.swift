import Foundation

// 仅回放固定样本。URLProtocol 拦截全部请求，测试不连接路由器。
final class Stub: URLProtocol {
    static var systemState="CURRENT"
    static var dials=[String]()
    static var posts = [String]()
    static var needsLogin = false
    static var fail = false
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let q = URLComponents(url:url,resolvingAgainstBaseURL:false)!.queryItems ?? []
        var obj: Object = [:], headers: Fields = [:]
        var status = 200
        if !["/api/version_info","/api/need_token"].contains(url.path) {
            let t = request.value(forHTTPHeaderField:"kano-t")!
            precondition(request.value(forHTTPHeaderField:"kano-sign") == Wire.sign(request.httpMethod!,url.path,t))
            precondition(request.value(forHTTPHeaderField:"authorization") != nil)
        }
        switch url.path {
        case "/api/root_shell":
            var body=request.httpBody ?? Data()
            if let stream=request.httpBodyStream{
                stream.open();defer{stream.close()}
                var buf=[UInt8](repeating:0,count:2048)
                while true{
                    let count=stream.read(&buf,maxLength:buf.count)
                    if count<=0 {break}
                    body.append(contentsOf:buf.prefix(count))
                }
            }
            let cmd=(try! JSONSerialization.jsonObject(with:body) as! Fields)["command"]!
            if cmd.contains("dumpsys telecom"){obj=["result":Self.systemState]}
            else if cmd.contains("input keyevent KEYCODE_CALL "){Self.dials.append("answer");obj=["result":"OK"]}
            else if cmd.contains("input keyevent KEYCODE_ENDCALL "){Self.dials.append("hang");obj=["result":"OK"]}
            else {
                precondition(cmd.contains("android.intent.action.CALL") && cmd.contains("tel:5550100"))
                Self.dials.append("system");obj=["result":"REQUESTED"]
            }
        case "/api/version_info": obj = ["app_ver":"4.1.1"]
        case "/api/need_token": obj = ["need_token":true]
        case "/api/baseDeviceInfo": obj = ["monthly_data":1073741824,"cpu_temp":43]
        case "/api/goform/goform_get_cmd_process":
            switch q.first(where:{$0.name=="cmd"})?.value {
            case "LD": obj = ["LD":"nonce"]
            case "RD": obj = ["RD":"another"]
            case "Language,cr_version,wa_inner_version": obj = ["wa_inner_version":"a","cr_version":"b"]
            case "sms_data_total":
                if !Self.needsLogin || request.value(forHTTPHeaderField:"kano-cookie") != nil {
                    obj = ["messages":[["content":"5qC35pys"]]]
                }
            default: obj = ["realtime_rx_thrpt":"1048576","network_type":"5G"]
            }
        case "/api/goform/goform_set_cmd_process":
            var body = request.httpBody ?? Data()
            if let stream = request.httpBodyStream {
                stream.open(); defer { stream.close() }
                var buf = [UInt8](repeating:0,count:2048)
                while true { let n = stream.read(&buf,maxLength:2048); if n <= 0 { break }; body.append(contentsOf:buf.prefix(n)) }
            }
            let items = URLComponents(string:"?"+String(decoding:body,as:UTF8.self))!.queryItems!
            let fields = Dictionary(uniqueKeysWithValues:items.map { ($0.name,$0.value ?? "") })
            let action = fields["goformId"]!
            Self.posts.append(action)
            if action.hasPrefix("LOGIN") {
                headers["kano-cookie"] = "sid=test; Path=/"
            } else {
                precondition(request.value(forHTTPHeaderField:"kano-cookie") == "sid=test")
                precondition(fields["AD"] == Wire.zte(Wire.zte("ab")+"another"))
                if action == "SEND_SMS" { precondition(fields["MessageBody"] == "6837672C") }
            }
            obj = ["result":Self.fail && action == "NR_BAND_LOCK" ? "failure":"success"]
        default: status = 404
        }
        let resp = HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,headerFields:headers)!
        client!.urlProtocol(self,didReceive:resp,cacheStoragePolicy:.notAllowed)
        client!.urlProtocol(self,didLoad:try! JSONSerialization.data(withJSONObject:obj))
        client!.urlProtocolDidFinishLoading(self)
    }
}

@main struct Tests {
    static func main() async throws {
        let onlyLAN:Object=["station_list":[],"lan_station_list":[["hostname":"desktop"]]]
        precondition((try? Metrics.stations(onlyLAN).count)==1)
        precondition((try? Metrics.stations(["station_list":[["mac":"aa:bb:cc:dd:ee:ff"]],"lan_station_list":[["mac_addr":"AA-BB-CC-DD-EE-FF"]]]).count)==1)
        precondition((try? Metrics.stations([:]))==nil)
        precondition(Metrics.temperature("25580")=="25.6 °C" && Metrics.temperature("42")=="42.0 °C" && Metrics.temperature("999")=="—")
        precondition(Metrics.sim(["usim_esim_type":"usim2"])=="12")
        precondition(Metrics.unread(["sms_dev_unread_num":"2","sms_sim_unread_num":1])==3)
        precondition(Wire.sign("GET","/api/baseDeviceInfo","1700000000000") == "d09e70e77942254265d4b12b88db44e0705210bdd49b6d78fac04e5e9e446b4b")
        precondition(Wire.decode(Wire.encode("短信🙂")) == "短信🙂")
        for sample in ["流量已用 18.7 GB", "中文🙂", "【通知】换行\r\n下一行", "Hello", "123456"] {
            let base = Data(sample.utf8).base64EncodedString()
            precondition(Wire.decode(base)==sample)
            precondition(Wire.decode(base.replacingOccurrences(of:"=",with:""))==sample)
            precondition(Wire.decode(Wire.encode(sample))==sample)
        }
        precondition(Wire.decode("原文")=="原文" && Wire.decode("12345678")=="12345678")
        precondition(Wire.sender("00310030003000380036")=="10086")
        precondition(Wire.timestamp("26,12,27,09,06,00,+32",now:Calendar.current.date(from:DateComponents(year:2026,month:12,day:27))!) == "09:06")
        precondition(Wire.query(["n":"+12&"]) == "n=%2B12%26")
        for address in ["localhost","192.168.00.1","203.0.113.7","10.1.1.1/path"] {
            precondition((try? Endpoint(address,2333,remote:false)) == nil)
        }
        let ep = try Endpoint("192.168.0.1",2333,remote:true)
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [Stub.self]
        let empty = Client(ep,token:"",zteHash:"",modern:false,configuration:cfg)
        do { _ = try await empty.probe(); fatalError() } catch Problem.auth {}
        let api = Client(ep,token:Wire.digest("sample"),zteHash:Wire.zte("sample"),modern:false,configuration:cfg)
        do {try await api.controlCall(["op":"dial","number":"5550100","route":"radio"]);fatalError()}catch{}
        try await api.controlCall(["op":"dial","number":"5550100"])
        for bad in ["5;","123\n","*123#","", "12 3"] {
            do {try await api.controlCall(["op":"dial","number":bad]);fatalError()}catch{}
        }
        for (label,state) in [("CONNECTING",2),("RINGING",4),("ACTIVE",0),("ON_HOLD",1),("SELECT_PHONE_ACCOUNT",6)] {
            Stub.systemState="CURRENT\n"+label
            let seen=try await api.callStatus()
            precondition(seen==state)
        }
        do {try await api.controlCall(["op":"dial","number":"5550100"]);fatalError()}catch{}
        Stub.systemState="CURRENT\nRINGING"
        try await api.controlCall(["op":"answer"])
        Stub.systemState="CURRENT\nACTIVE"
        try await api.controlCall(["op":"hang"])
        precondition(Stub.dials==["system","answer","hang"])
        Stub.systemState="CURRENT"
        for bad in ["", "CURRENT\nOTHER","CURRENT\nACTIVE\nRINGING"]{
            precondition((try? Metrics.telecomState(bad))==nil)
        }
        print("PASS · 仅 F50 系统拨号、接听和挂断、接通识别、无重复拨号")

        let v = try await api.probe()
        let data = try await api.samples()
        precondition(v=="4.1.1" && data.string("cpu_temp")=="43" && data.string("network_type")=="5G")
        let sms = try await api.inbox()
        precondition(Wire.decode(sms[0].string("content"))=="样本" && Stub.posts.isEmpty)
        Stub.needsLogin = true
        _ = try await api.inbox()
        precondition(Stub.posts == ["LOGIN","LOGOUT"])
        try await api.apply("SEND_SMS",["MessageBody":Wire.encode("样本")])
        precondition(Stub.posts.suffix(3) == ["LOGIN","SEND_SMS","LOGOUT"])
        Stub.fail = true
        do { try await api.apply("NR_BAND_LOCK",["nr_band_lock":"41"]); fatalError() } catch Problem.unknown {}
        precondition(Stub.posts.suffix(3) == ["LOGIN","NR_BAND_LOCK","LOGOUT"])
        print("PASS · 签名、编码、地址、认证、读数、短信、命令失败与退出")
    }
}
