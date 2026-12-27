import SwiftUI
import UserNotifications
import Security

enum RelayIssue:String,LocalizedError {
    case handshake="无法验证推送服务证书，请检查系统时间和网络代理。"
    case unreachable="未连上推送服务，请检查 iPhone 网络和分流设置。"
    case invalid="推送注册信息未通过校验，请重新开启通知。"
    case limited="请求较多，请稍后再试。"
    case service="推送服务未确认请求，请检查互联网连接。"
    case monitor="设备未能启动提醒，请检查 UFI-TOOLS 完整版和访问权限。"
    case count="设备未提供未读数量，无法开启提醒。"
    case tls="F50 无法连接推送服务，请检查设备时间和互联网连接。"
    case denied="请在 iPhone 设置中允许「F50 随行」发送通知。"
    var errorDescription:String? {rawValue}
}

final class RelayTrust:NSObject,URLSessionTaskDelegate {
    static let ca=Bundle.main.url(forResource:"RelayCA",withExtension:"cer").flatMap{try? Data(contentsOf:$0)}
    static let address=Bundle.main.url(forResource:"Relay",withExtension:"plist").flatMap{try? Data(contentsOf:$0)}.flatMap{try? PropertyListDecoder().decode(Fields.self,from:$0)}?["url"] ?? ""
    func urlSession(_ session:URLSession,didReceive challenge:URLAuthenticationChallenge,completionHandler:@escaping (URLSession.AuthChallengeDisposition,URLCredential?)->Void) {
        guard let trust=challenge.protectionSpace.serverTrust,challenge.protectionSpace.host==URL(string:Self.address)?.host,
              let der=Self.ca,let cert=SecCertificateCreateWithData(nil,der as CFData),
              SecTrustSetAnchorCertificates(trust,[cert] as CFArray)==errSecSuccess,
              SecTrustSetAnchorCertificatesOnly(trust,true)==errSecSuccess,SecTrustEvaluateWithError(trust,nil)
        else {completionHandler(.cancelAuthenticationChallenge,nil);return}
        completionHandler(.useCredential,URLCredential(trust:trust))
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void){completionHandler(nil)}
    static func post(_ path:String,_ fields:Fields) async throws {
        guard let url=URL(string:address+"/"+path),url.scheme=="https" else {throw RelayIssue.service}
        var r=URLRequest(url:url,timeoutInterval:12)
        r.httpMethod="POST";r.setValue("application/json",forHTTPHeaderField:"Content-Type")
        r.httpBody=try JSONEncoder().encode(fields)
        let session=URLSession(configuration:.ephemeral,delegate:RelayTrust(),delegateQueue:nil)
        defer {session.finishTasksAndInvalidate()}
        let response:URLResponse
        do { (_,response)=try await session.data(for:r) }
        catch let error as URLError {
            if (-1206 ... -1200).contains(error.errorCode) || error.code == .cancelled { throw RelayIssue.handshake }
            throw RelayIssue.unreachable
        } catch {throw RelayIssue.unreachable}
        switch (response as? HTTPURLResponse)?.statusCode {
        case 204:return
        case 400,403:throw RelayIssue.invalid
        case 429:throw RelayIssue.limited
        default:throw RelayIssue.service
        }
    }
}

@MainActor final class Notifications:NSObject,UIApplicationDelegate,UNUserNotificationCenterDelegate {
    func application(_ application:UIApplication,didFinishLaunchingWithOptions options:[UIApplication.LaunchOptionsKey:Any]?=nil)->Bool {
        UNUserNotificationCenter.current().delegate=self
        return true
    }
    func application(_ application:UIApplication,didRegisterForRemoteNotificationsWithDeviceToken data:Data){
        Push.shared.register(data.map{ String(format:"%02x",$0) }.joined())
    }
    func application(_ application:UIApplication,didFailToRegisterForRemoteNotificationsWithError error:Error){
        Push.shared.fail("Apple 推送注册失败，请检查网络和安装签名。")
    }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification) async -> UNNotificationPresentationOptions {
        let date=notification.date
        let isTest=notification.request.content.body=="推送已连通"
        await MainActor.run {
            Push.shared.received=date
            if Push.shared.testing != nil && isTest {
                Push.shared.testing=nil
                Push.shared.status="本机已收到测试通知。"
            }
        }
        return [.banner,.list,.sound]
    }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,didReceive response:UNNotificationResponse) async {
        let content=response.notification.request.content
        let isSMS=content.userInfo["kind"] as? String=="sms" || content.body=="F50 Pro 收到新短信"
        let id=content.userInfo["messageID"] as? String
        await MainActor.run {
            Push.shared.focusSMS=isSMS ? (id ?? ""):nil
            Push.shared.openInbox=true
        }
    }
}

@MainActor @Observable final class Push {
    static let shared=Push()
    var received:Date?
    var testing:Date?
    var openInbox=false
    private(set) var preview=UserDefaults.standard.bool(forKey:"smsPreview")
    func setPreview(_ api:Client,_ value:Bool){
        guard enabled==api.endpoint.key,!busy else{return}
        busy=true
        status="正在同步短信预览…"
        Task{
            do{
                let event=try secret("relay.event")
                try await api.monitor(event,enable:true,preview:value)
                preview=value
                UserDefaults.standard.set(value,forKey:"smsPreview")
                fail(value ? "已开启发件人和正文预览。":"已关闭正文预览，仅发送新短信提示。")
            }catch{fail("未确认预览设置，请检查连接后重试。")}
        }
    }
    var focusSMS:String?
    var busy=false
    var ready=false
    var boot=BootStatus.unknown
    private(set) var checkingBoot=false
    func checkBoot(_ api:Client) async {
        guard !busy,!checkingBoot,enabled==api.endpoint.key else{return}
        checkingBoot=true
        defer{checkingBoot=false}
        let checked:BootStatus
        do{checked=try await api.bootTask(secret("relay.event"),.check)}
        catch{checked = .unknown}
        guard !Task.isCancelled,!busy,enabled==api.endpoint.key else{return}
        boot=checked
    }
    func configure(_ api:Client,mode:BootMode) {
        guard enabled==api.endpoint.key,!busy else {return}
        busy=true
        status="正在检查开机任务…"
        Task {
            do {
                let event=try secret("relay.event")
                if mode == .on {
                    do{try await api.monitor(event,enable:true,preview:preview)}
                    catch{fail(error.localizedDescription);return}
                }
                boot=try await api.bootTask(event,mode)
                if mode == .on && boot.installed { fail(ready ? "开机任务已保存并回读。":"开机任务已保存，请重新连接 Apple 推送。") }
                else if mode == .off && boot == .off { fail("已关闭随设备启动，本次提醒仍有效。") }
                else {fail(boot.title)}
            } catch {fail("未能确认开机任务，请检查设备连接。")}
        }
    }
    var enabled=UserDefaults.standard.string(forKey:"pushEndpoint")
    var status=""
    private weak var target:Client?
    private var generation=0
    private func secret(_ name:String) throws -> String {
        var key=try Vault.read(name)
        if key.isEmpty {
            var bytes=[UInt8](repeating:0,count:32)
            guard SecRandomCopyBytes(kSecRandomDefault,32,&bytes)==errSecSuccess else {throw Problem.keychain}
            key=bytes.map{String(format:"%02x",$0)}.joined()
            try Vault.save(key,name)
        }
        return key
    }
    func fail(_ text:String){busy=false;status=text;target=nil;generation+=1}
    func reconnect(_ api:Client){
        if enabled==api.endpoint.key && !busy { start(api) }
    }
    private var enableBoot=false
    func start(_ api:Client,withBoot:Bool=false) {
        guard !busy else {return}
        enableBoot=withBoot
        target=api;busy=true;ready=false;boot = .unknown;status="正在连接 Apple 推送…"
        generation+=1
        let attempt=generation
        Task {
            guard (try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound,.badge]))==true else {fail(RelayIssue.denied.rawValue);return}
            UIApplication.shared.registerForRemoteNotifications()
            try? await Task.sleep(for:.seconds(25))
            if generation==attempt {fail("等待 Apple 注册超时，请重试。")}
        }
    }
    func register(_ token:String){
        guard busy,let api=target else {return}
        generation+=1;target=nil
        status="正在检查设备提醒…"
        Task {
            do {
                let key=try secret("relay.owner"),event=try secret("relay.event")
                try await RelayTrust.post("register",["key":key,"event":event,"token":token])
                if enabled != api.endpoint.key {preview=false;UserDefaults.standard.removeObject(forKey:"smsPreview")}
                enabled=api.endpoint.key; UserDefaults.standard.set(enabled,forKey:"pushEndpoint")
                try await api.monitor(event,enable:true,preview:preview)
                ready=true
                boot=(try? await api.bootTask(event,enableBoot ? .on:.check)) ?? .unknown
                if enableBoot {
                    fail(boot.installed ? "已配置。下次开机会发送一条测试通知。":"本次提醒已开启，开机任务未确认。"+boot.title)
                    return
                }
                fail("设备已连接，可发送测试通知。")
            } catch {fail(error.localizedDescription)}
        }
    }
    func manage(_ api:Client?,disable:Bool){
        guard !busy else {return}
        busy=true
        Task {
            do {
                if disable {
                    guard let api,api.endpoint.key==enabled else {fail("请先连接原设备。");return}
                    let event=try secret("relay.event")
                    do {
                        let result=try await api.bootTask(event,.off)
                        if result != .off {fail("未能移除开机任务。请检查设备后重试。");return}
                        try await api.monitor(event,enable:false)
                    }
                }
                testing=disable ? nil:Date()
                try await RelayTrust.post(disable ? "disable":"test",["key":try secret("relay.owner")])
                if disable {
                    enabled=nil;UserDefaults.standard.removeObject(forKey:"pushEndpoint")
                    ready=false; boot = .unknown
                    preview=false;UserDefaults.standard.removeObject(forKey:"smsPreview")
                    try Vault.save("","relay.event")
                    fail("已关闭短信通知。")
                } else {fail(testing == nil ? "本机已收到测试通知。":"Apple 已接受请求，等待本机收到通知。")}
            } catch {testing=nil;fail(error.localizedDescription)}
        }
    }
}

extension Client {
    func monitor(_ event:String,enable:Bool,preview:Bool=false) async throws {
        guard event.range(of:"^[0-9a-f]{64}$",options:.regularExpression) != nil,
              let ca=RelayTrust.ca,let file=Bundle.main.url(forResource:"Monitor",withExtension:"txt"),
              RelayTrust.address.range(of:"^https://[0-9.]+:[0-9]+$",options:.regularExpression) != nil else {throw RelayIssue.service}
        let folder="sms-notify-"+Wire.digest(event).prefix(16)
        var cmd="umask 077; cd /data/data/com.minikano.f50_sms/files || exit 1; mkdir -p "+folder+" && cd "+folder+" || exit 1; "
        if enable {
            let pem="-----BEGIN CERTIFICATE-----\n"+ca.base64EncodedString(options:[.lineLength64Characters,.endLineWithLineFeed])+"\n-----END CERTIFICATE-----\n"
            let revision=6
            let script="port=\(endpoint.port)\nserver='\(RelayTrust.address)'\n"+(try String(contentsOf:file,encoding:.utf8))
            cmd += """
            echo \(preview ? 1:0) > preview.next && mv preview.next preview && [ "$(cat preview)" = \(preview ? 1:0) ] || exit 1
            if [ "$(cat revision 2>/dev/null)" = \(revision) ] && [ "$(cat session 2>/dev/null)" = "$(cat /proc/sys/kernel/random/boot_id)" ] && [ -s heartbeat ] && [ "$(cat active)" != stop ] && [ $(($(date +%s)-$(cat heartbeat))) -ge 0 ] && [ $(($(date +%s)-$(cat heartbeat))) -lt 30 ]; then echo ready; exit; fi
            echo '\(Data(pem.utf8).base64EncodedString())' | base64 -d > ca.pem || exit 1
            echo '{"key":"\(event)"}' > event.json
            echo '\(Data(script.utf8).base64EncodedString())' | base64 -d > monitor.next && sh -n monitor.next && mv monitor.next monitor || exit 1
            answer=$(sh monitor start \(UUID().uuidString))
            if [ "$answer" = ready ]; then echo \(revision) > revision || exit 1; fi
            echo "$answer"
            """
        } else {cmd+="echo stop > active && echo ready"}
        let result=try await monitorRequest(cmd)
        switch result {
        case "ready":return
        case "count":throw RelayIssue.count
        case "tls":throw RelayIssue.tls
        default:throw RelayIssue.monitor
        }
    }
}
