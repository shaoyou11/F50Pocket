import Foundation

final class Client {
    let endpoint: Endpoint
    private let session: URLSession
    private let token: String
    private let zteHash: String
    private let modern: Bool
    init(_ ep: Endpoint, token: String, zteHash: String, modern: Bool, configuration: URLSessionConfiguration = .ephemeral) {
        endpoint = ep
        self.token = token
        self.zteHash = zteHash
        self.modern = modern
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 15
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.allowsCellularAccess = true
        session = URLSession(configuration:configuration,delegate:NoRedirect(),delegateQueue:nil)
    }
    deinit { session.invalidateAndCancel() }

    private func request(_ path: String, query: Fields = [:], form: Fields? = nil, json: Fields? = nil,
                         cookie: String = "", signed: Bool = true) async throws -> (Object,String) {
        try Task.checkCancellation()
        let target = endpoint.root + path + (query.isEmpty ? "" : "?" + Wire.query(query))
        guard let url = URL(string:target) else { throw Problem.address }
        var r = URLRequest(url:url)
        let method = form != nil || json != nil ? "POST" : "GET"
        r.httpMethod = method
        if signed {
            guard !Wire.protocolValue.isEmpty else { throw Problem.setup }
            let time = String(Int64(Date().timeIntervalSince1970 * 1000))
            r.setValue(time, forHTTPHeaderField:"kano-t")
            r.setValue(Wire.sign(method,path,time), forHTTPHeaderField:"kano-sign")
            if !token.isEmpty { r.setValue(token,forHTTPHeaderField:"authorization") }
        }
        if !cookie.isEmpty { r.setValue(cookie,forHTTPHeaderField:"kano-cookie") }
        if let form {
            r.setValue("application/x-www-form-urlencoded; charset=UTF-8",forHTTPHeaderField:"Content-Type")
            r.httpBody = Data(Wire.query(form).utf8)
        } else if let json {
            r.setValue("application/json",forHTTPHeaderField:"Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject:json)
        }
        let data: Data, response: URLResponse
        do { (data,response) = try await session.data(for:r) }
        catch { throw method == "POST" ? Problem.unknown : Problem.offline }
        guard let h = response as? HTTPURLResponse else { throw Problem.response }
        if h.statusCode == 401 { throw Problem.auth }
        guard h.statusCode == 200, let obj = (try? JSONSerialization.jsonObject(with:data)) as? Object, obj["error"] == nil
        else { throw method == "POST" ? Problem.unknown : Problem.response }
        return (obj,h.value(forHTTPHeaderField:"kano-cookie")?.components(separatedBy:";").first ?? "")
    }
    func probe() async throws -> String {
        let info = try await request("/api/version_info",signed:false).0
        let version = info.string("app_ver")
        guard !version.isEmpty else { throw Problem.device }
        let needs = try await request("/api/need_token",signed:false).0
        guard let auth = needs["need_token"] as? Bool else { throw Problem.device }
        if auth && token.isEmpty { throw Problem.auth }
        return version
    }
    func api(_ path: String, _ query: Fields = [:]) async throws -> Object {
        try await request("/api/"+path,query:query).0
    }
    func read(_ cmd: String, _ extra: Fields = [:], cookie: String = "") async throws -> Object {
        var args = ["isTest":"false","cmd":cmd,"_":String(Int64(Date().timeIntervalSince1970*1000))]
        if cmd != "LD" && cmd != "RD" { args["multi_data"] = "1" }
        return try await request("/api/goform/goform_get_cmd_process",query:args.merging(extra){_,v in v},cookie:cookie).0
    }
    func samples() async throws -> Object {
        let base = try await api("baseDeviceInfo")
        guard !base.string("model","app_ver","cpu_temp","monthly_data").isEmpty else { throw Problem.response }
        let cmd = "network_type,network_provider,Z5g_rsrp,lte_rsrp,Z5g_SINR,lte_snr,Z5g_dlbandwidth,Z5g_band,lte_band,Z5g_pci,lte_pci,wifi_access_sta_num,realtime_rx_thrpt,realtime_tx_thrpt,sim_slot,net_select,indicator_light_switch,performance_mode,nr_band_lock,lte_band_lock,ssid,dual_sim_support,simcard_active_slot_temp_web,usim_esim_type,is_support_esim_cm,is_support_esim_ct,is_support_esim_cu,sms_unread_num,sms_dev_unread_num,sms_sim_unread_num"
        var data = (try? await read(cmd)) ?? [:]
        if data.string("network_type","realtime_rx_thrpt").isEmpty {
            let core = "network_type,network_provider,Z5g_rsrp,lte_rsrp,wifi_access_sta_num,realtime_rx_thrpt,realtime_tx_thrpt,sim_slot"
            if let minimal = try? await read(core) { data.merge(minimal) { _,new in new } }
        }
        return base.merging(data) { old,_ in old }
    }
    private func login() async throws -> String {
        guard !zteHash.isEmpty else { throw Problem.login }
        let ld = try await read("LD").string("LD")
        guard !ld.isEmpty else { throw Problem.response }
        var args = ["goformId":modern ? "LOGIN_MULTI_USER":"LOGIN","isTest":"false",
                    "user":"admin","password":Wire.zte(zteHash+ld)]
        if modern { args["IP"] = "localhost" }
        let (obj,ck) = try await request("/api/goform/goform_set_cmd_process",form:args)
        guard ["success","0","4"].contains(obj.string("result")), !ck.isEmpty else { throw Problem.login }
        return ck
    }
    private func post(_ action: String, _ args: Fields, _ ck: String) async throws {
        let info = try await read("Language,cr_version,wa_inner_version",cookie:ck)
        let a = info.string("wa_inner_version"), b = info.string("cr_version")
        let rd = try await read("RD",cookie:ck).string("RD")
        guard !a.isEmpty, !b.isEmpty, !rd.isEmpty else { throw Problem.response }
        let form = args.merging(["AD":Wire.zte(Wire.zte(a+b)+rd),"isTest":"false","goformId":action]){_,v in v}
        let result = try await request("/api/goform/goform_set_cmd_process",form:form,cookie:ck).0
        guard result.string("result") == "success" else { throw Problem.unknown }
    }
    func apply(_ action: String, _ params: Fields) async throws {
        if action == "forward" {
            _ = try await request("/api/sms_forward_enabled",query:params,json:[:])
            let state = try await api("sms_forward_enabled")
            guard (params["enable"]=="1" ? ["1","true"]:["0","false"]).contains(state.string("enabled")) else { throw Problem.unknown }
            return
        }
        let ck = try await login()
        do { try await post(action,params,ck) }
        catch { try? await post("LOGOUT",[:],ck); throw error }
        try? await post("LOGOUT",[:],ck)
    }
    func inbox() async throws -> [Object] {
        let args = ["page":"0","data_per_page":"100","mem_store":"1","tags":"100","order_by":"order by id desc"]
        let data = try await read("sms_data_total",args)
        if let rows = data.rows("messages") { return rows }
        let ck = try await login()
        do {
            let result = try await read("sms_data_total",args,cookie:ck)
            guard let rows = result.rows("messages") else { throw Problem.response }
            try? await post("LOGOUT",[:],ck)
            return rows
        } catch { try? await post("LOGOUT",[:],ck); throw error }
    }
}

extension Client {
    // Restrict the output on the router to the active call state. No handles or history.
    func callStatus() async throws -> Int {
        let status=try await bridgeRequest(#"""
        dumpsys telecom | (
          while IFS= read -r line; do
            case "$line" in *mCalls:*) echo CURRENT; break;; esac
          done
          while IFS= read -r line; do
            case "$line" in
              *"[Call id="*", state="*)
                case "$line" in *"voip=true"*) echo OTHER; continue;; esac
                state=${line#*, state=}
                state=${state%%,*}
                case "$state" in ACTIVE|ON_HOLD|DIALING|CONNECTING|RINGING|SELECT_PHONE_ACCOUNT|DISCONNECTING|DISCONNECTED) echo "$state";; *) echo OTHER;; esac;;
              *"[Call "*) echo OTHER;;
              *) break;;
            esac
          done
        )
        """#)
        return try Metrics.telecomState(status)
    }
    func controlCall(_ fields:Fields) async throws {
        guard fields["route"]==nil else {throw Problem.response}
        let state=try await callStatus()
        let action:String
        switch fields["op"] {
        case "dial" where state == -1:
            guard let n=fields["number"], n.range(of:"^\\+?[0-9]{1,20}$",options:.regularExpression) != nil, !n.contains(where:{$0.isNewline}) else {throw Problem.response}
            // User-selected, one intent only. Never retry on timeout.
            let outcome=try await bridgeRequest("""
            result=$(am start -a android.intent.action.CALL -d 'tel:\(n)' 2>&1)
            case "$result" in *Error*|*Exception*|*denied*) echo FAILED;; *Starting:*) echo REQUESTED;; *) echo FAILED;; esac
            """)
            guard outcome=="REQUESTED" else {throw BridgeFailure("系统拨号未启动，设备可能缺少电话组件。")}
            return
        case "answer" where state==4: action="KEYCODE_CALL"
        case "hang" where (0...6).contains(state): action="KEYCODE_ENDCALL"
        default: throw BridgeFailure("通话状态已变化，请核对后再操作。")
        }
        guard try await callStatus()==state else {throw BridgeFailure("系统状态已变化，请核实后再操作。")}
        guard try await bridgeRequest("input keyevent "+action+" && echo OK")=="OK" else {throw Problem.unknown}
    }
}

extension Client {
    func monitorRequest(_ script:String) async throws -> String {
        let response=try await request("/api/user_shell",json:["command":script]).0
        guard let result=response["result"] as? Object,result["done"] as? Bool==true else {throw Problem.response}
        return result.string("content").trimmingCharacters(in:.whitespacesAndNewlines)
    }
}

extension Client {
    func advancedVoiceInventory() async throws -> String {
        guard let url=Bundle.main.url(forResource:"VoiceAdvanced",withExtension:"txt") else {throw Problem.response}
        let script=try String(contentsOf:url,encoding:.utf8)
        let response=try await request("/api/root_shell",json:["command":script,"timeout":"6000"]).0
        guard let raw=response["result"] as? String else {throw Problem.response}
        return raw.trimmingCharacters(in:.whitespacesAndNewlines)
    }
}

extension Client {
    func advancedAvailable() async throws ->Bool {
        let r=try await request("/api/root_shell",json:["command":"whoami","timeout":"2500"]).0
        return r.string("result").trimmingCharacters(in:.whitespacesAndNewlines)=="root"
    }

    func bootEditor(_ command:String) async throws -> String {
        let reply=try await request("/api/root_shell",json:["command":command,"timeout":"6000"]).0
        guard let text=reply["result"] as? String else{throw Problem.response}
        return text.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    fileprivate func bridgeRequest(_ fixed:String) async throws ->String {
        let cmd="(umask 077; "+fixed+"\n) 2>/dev/null"
        let result=try await request("/api/root_shell",json:["command":cmd,"timeout":"6000"]).0
        guard let text=result["result"] as? String else {throw Problem.response}
        return text.trimmingCharacters(in:.whitespacesAndNewlines)
    }
}

extension Client {
    func prepareBridge(publicKey:Data,live:Bool,progress:@escaping @MainActor (String)->Void) async throws ->(UInt16,String) {
        guard publicKey.count==32,let bin=Bundle.main.url(forResource:"VoiceBridge",withExtension:"bin"),
              let hashURL=Bundle.main.url(forResource:"VoiceHash",withExtension:"txt") else {throw Problem.response}
        let hash=try String(contentsOf:hashURL,encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines)
        guard hash.count==64,hash.allSatisfy({$0.isHexDigit}) else {throw Problem.response}
        let inventory=try await advancedVoiceInventory()
        guard inventory.contains("BOARD ums9632\n"),inventory.contains("MODE admin\n"),
              inventory.contains("ABI arm64-v8a\n"),inventory.contains("ACCESS pcmC0D9c both"),
              inventory.contains("ACCESS pcmC0D18p both"),inventory.contains("VOICE_CAPTURE_DOWNLINK"),
              inventory.contains("VOICE_PCM_PLAY_UPLINK_MIX") else {throw BridgeFailure("未确认管理员权限或语音路由，请先做高级只读检测。")}
        let base="d=/data/local/tmp/f50-voice; mkdir -m 700 $d 2>/dev/null; [ ! -L $d ] && [ \"$(stat -c '%u:%a' $d)\" = 0:700 ] && cd $d || exit 1; "
        let valid="[ \"$(sha256sum bridge | cut -d' ' -f1)\" = "+hash+" ]"
        if try await bridgeRequest(base+valid+" && echo OK || echo missing") != "OK" {
            guard !live else {throw BridgeFailure("请先在空闲时安装并测试音频桥。")}
            let payload=try Data(contentsOf:bin)
            let part=UUID().uuidString
            var finished=false
            defer {
                if !finished {
                    Task {
                        _ = try? await self.bridgeRequest(base+"unlink "+part+"; unlink "+part+".bin")
                    }
                }
            }
            for start in stride(from:0,to:payload.count,by:32768) {
                try Task.checkCancellation()
                await progress("安装音频桥 · \(start*100/payload.count)%")
                let chunk=payload[start..<min(start+32768,payload.count)].base64EncodedString()
                let append="printf '%s' '"+chunk+"' | base64 -d >> "+part+" && echo OK"
                guard try await bridgeRequest(base+append)=="OK" else {throw BridgeFailure("写入失败，请检查 F50 存储权限。")}
            }
            let finish="gzip -dc "+part+" > "+part+".bin && [ \"$(sha256sum "+part+".bin | cut -d' ' -f1)\" = "+hash+" ] && chmod 700 "+part+".bin && mv "+part+".bin bridge && echo OK; unlink "+part
            guard try await bridgeRequest(base+finish)=="OK" else {throw BridgeFailure("音频桥校验失败，未启动。")}
            finished=true
        }
        try Task.checkCancellation()
        guard try await callStatus()==(live ? 0 : -1) else {throw BridgeFailure(live ? "请在通话接通后操作。":"请在 F50 空闲时测试。")}
        await progress("正在连接 F50…")
        let key=publicKey.map{String(format:"%02x",$0)}.joined()
        let mode=live ? "voice":"test"
        let launch="""
        \(valid) || exit 1
        nohup ./bridge \(endpoint.host) \(key) \(mode) </dev/null > ready-\(key) 2>/dev/null &
        i=0; while [ ! -s ready-\(key) ] && [ "$i" -lt 20 ]; do sleep 0.1; i=$((i+1)); done
        cat ready-\(key); unlink ready-\(key)
        """
        let reply=try await bridgeRequest(base+launch).split(separator:" ")
        guard reply.count==2,let port=UInt16(reply[0]),port>1024,reply[1].count==64,reply[1].allSatisfy({$0.isHexDigit}) else {throw BridgeFailure("F50 未启动音频桥，请检查设备地址和运行权限。")}
        return (port,String(reply[1]))
    }
}

extension Client {
    func usage(days:[Date],now:Date) async throws -> [String:Double] {
        guard let start=days.last else{throw Problem.response}
        let info=try await api("cellularUsage",["method":"date-range",
            "startTime":String(Int64(start.timeIntervalSince1970*1000)),
            "endTime":String(Int64(now.timeIntervalSince1970*1000))])
        return try Days.usage(info,days:days)
    }
}
