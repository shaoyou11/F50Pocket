import Foundation
import CryptoKit
import Security

typealias Fields = [String: String]
typealias Object = [String: Any]

extension Dictionary where Key == String, Value == Any {
    func string(_ keys: String...) -> String {
        for k in keys {
            if let n = self[k] as? NSNumber { return n.stringValue }
            if let s = self[k] as? String, !s.isEmpty, s != "null" { return s }
        }
        return ""
    }
    func rows(_ key: String) -> [Object]? {
        if let a = self[key] as? [Object] { return a }
        return (try? JSONSerialization.jsonObject(with: Data(string(key).utf8))) as? [Object]
    }
}

enum Problem: String, LocalizedError {
    case setup = "请按 README 生成 UFIConfig.plist 后重新构建。"
    case address = "请填写局域网 IPv4 地址和正确的端口。"
    case auth = "请在连接设置中填写或检查 UFI-TOOLS 口令。"
    case login = "此操作需要中兴后台口令，请检查口令和登录方式。"
    case offline = "无法连接。请检查本地网络权限、Wi-Fi 或网络路由。"
    case device = "未识别到 UFI-TOOLS，请检查连接地址。"
    case response = "设备未返回有效结果，请检查固件支持和后台登录状态。"
    case keychain = "无法访问本机钥匙串，请解锁后重试。"
    case busy = "正在处理上一项操作。"
    case unknown = "设备未确认操作结果，请刷新核对后再决定是否重试。"
    var errorDescription: String? { rawValue }
}

struct Endpoint: Equatable {
    let host: String
    let port: Int
    let remote: Bool
    init(_ ip: String, _ port: Int, remote: Bool) throws {
        let parts = ip.split(separator: ".", omittingEmptySubsequences: false)
        let bytes = parts.compactMap { UInt8($0) }
        guard parts.count == 4, bytes.count == 4, bytes.map(String.init).joined(separator: ".") == ip,
              (1...65535).contains(port), bytes[0] == 10 || (bytes[0] == 192 && bytes[1] == 168) ||
                (bytes[0] == 172 && (16...31).contains(bytes[1])) else { throw Problem.address }
        self.host = ip
        self.port = port
        self.remote = remote
    }
    var key: String { "\(remote ? "fn" : "wifi")-\(host)-\(port)" }
    var root: String { "http://\(host):\(port)" }
}

enum Vault {
    static func query(_ id: String) -> Object {
        [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:"F50Pocket.device",
         kSecAttrAccount as String:id]
    }
    static func read(_ id: String) throws -> String {
        var q = query(id)
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        let code = SecItemCopyMatching(q as CFDictionary, &result)
        if code == errSecItemNotFound { return "" }
        guard code == errSecSuccess, let data = result as? Data else { throw Problem.keychain }
        return String(decoding: data, as: UTF8.self)
    }
    static func save(_ value: String, _ id: String) throws {
        let q = query(id)
        if value.isEmpty {
            let status = SecItemDelete(q as CFDictionary)
            guard [errSecSuccess,errSecItemNotFound].contains(status) else { throw Problem.keychain }
            return
        }
        let attrs: Object = [kSecValueData as String:Data(value.utf8),
                             kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            guard SecItemAdd(q.merging(attrs){_,v in v} as CFDictionary, nil) == errSecSuccess else { throw Problem.keychain }
        } else if status != errSecSuccess { throw Problem.keychain }
    }
}

enum Wire {
    static func hex(_ data: some Sequence<UInt8>) -> String {
        data.map { String(format:"%02x",$0) }.joined()
    }
    static func digest(_ text: String) -> String { hex(SHA256.hash(data: Data(text.utf8))) }
    static func zte(_ text: String) -> String { digest(text).uppercased() }
    // UFI-TOOLS 公布的客户端协议常量，与用户口令无关。
    static let protocolValue = Bundle.main.url(forResource:"UFIConfig",withExtension:"plist")
        .flatMap { try? Data(contentsOf:$0) }
        .flatMap { try? PropertyListDecoder().decode(Fields.self,from:$0) }?["value"] ?? ""
    static func sign(_ method: String, _ path: String, _ stamp: String) -> String {
        let key = SymmetricKey(data: Data(protocolValue.utf8))
        let mac = Data(HMAC<Insecure.MD5>.authenticationCode(for: Data(("minikano"+method+path+stamp).utf8), using:key))
        let left = Data(SHA256.hash(data:mac.prefix(8)))
        let right = Data(SHA256.hash(data:mac.suffix(8)))
        return hex(SHA256.hash(data:left + right))
    }
    static func encode(_ s: String) -> String {
        s.utf16.map { String(format:"%04X",$0) }.joined()
    }
    // UFI-TOOLS 的收件箱返回 UTF-8 Base64，发送接口独立使用 UTF-16 十六进制。
    static func decode(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }
        let compact = s.filter { !$0.isWhitespace }
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let padded = compact + String(repeating:"=",count:(4 - compact.count % 4) % 4)
        if let data = Data(base64Encoded:padded), data.base64EncodedString() == padded,
           let result = String(data:data,encoding:.utf8), printable(result) {
            return result
        }
        guard s.count.isMultiple(of:4), s.allSatisfy({ $0.isASCII && $0.isHexDigit }),
              !s.allSatisfy(\.isNumber) || s.hasPrefix("00") || s.count > 12 else { return raw }
        var bytes = Data()
        var rest = s[...]
        while !rest.isEmpty {
            guard let b = UInt8(rest.prefix(2),radix:16) else { return raw }
            bytes.append(b)
            rest = rest.dropFirst(2)
        }
        guard let decoded = String(data:bytes,encoding:.utf16BigEndian),printable(decoded) else { return raw }
        return decoded
    }
    private static func printable(_ s: String) -> Bool {
        !s.isEmpty && s.unicodeScalars.allSatisfy {
            !CharacterSet.controlCharacters.contains($0) || [9,10,13].contains($0.value)
        }
    }
    static func sender(_ s: String) -> String {
        guard s.hasPrefix("00"), s.count.isMultiple(of:4) else { return s }
        let decoded = decode(s)
        return decoded.allSatisfy { $0.isASCII && ($0.isNumber || $0 == "+") } ? decoded : s
    }
    static func timestamp(_ raw: String, now: Date = Date()) -> String {
        let parts = raw.split(whereSeparator:{ $0 == "," || $0 == ";" }).prefix(6).compactMap { Int($0) }
        guard parts.count == 6 else { return raw.contains(",") || raw.contains(";") ? "" : raw }
        let calendar = Calendar.current
        let year = parts[0] < 100 ? 2000 + parts[0] : parts[0]
        guard (1...12).contains(parts[1]), (1...31).contains(parts[2]), (0...23).contains(parts[3]),
              (0...59).contains(parts[4]), (0...59).contains(parts[5]),
              let date = calendar.date(from:DateComponents(year:year,month:parts[1],day:parts[2],hour:parts[3],minute:parts[4],second:parts[5])) else { return "" }
        let clock = String(format:"%02d:%02d",parts[3],parts[4])
        if calendar.isDate(date,inSameDayAs:now) { return clock }
        if let yesterday = calendar.date(byAdding:.day,value:-1,to:now),calendar.isDate(date,inSameDayAs:yesterday) { return "昨天 " + clock }
        return (year == calendar.component(.year,from:now) ? "" : "\(year)/") + "\(parts[1])/\(parts[2])"
    }
    static func query(_ values: Fields) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn:"-._~"))
        return values.keys.sorted().map { key in
            key + "=" + (values[key]?.addingPercentEncoding(withAllowedCharacters:allowed) ?? "")
        }.joined(separator:"&")
    }
}

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum Metrics {
    static func stations(_ response:Object) throws -> [Object] {
        let wifi=response.rows("station_list"),lan=response.rows("lan_station_list")
        guard wifi != nil || lan != nil else {throw Problem.response}
        var seen=Set<String>()
        return ((wifi ?? []) + (lan ?? [])).filter { row in
            let mac=row.string("mac_addr","mac","mac_address").lowercased().filter{$0.isHexDigit}
            guard mac.count==12, mac != "000000000000",mac != "ffffffffffff" else {return true}
            return seen.insert(mac).inserted
        }
    }
    static func celsius(_ raw:String) -> Double? {
        guard let n = Double(raw), n.isFinite else { return nil }
        let c = abs(n) >= 1000 ? n / 1000 : n
        guard c > 0, c <= 125 else { return nil }
        return c
    }
    static func temperature(_ raw:String) -> String {
        guard let c=celsius(raw) else{return "—"}
        return String(format:"%.1f °C",c)
    }
    static let names = ["11":"SIM 1","12":"SIM 2","0":"移动 eSIM","1":"电信 eSIM","2":"联通 eSIM"]
    static func sim(_ data:Object) -> String {
        let id = data.string("sim_slot")
        let type = data.string("usim_esim_type").lowercased()
        let aliases = ["usim":"11","psim":"11","usim1":"11","psim1":"11","usim2":"12","psim2":"12","cm":"0","ct":"1","cu":"2","esimcm":"0","esimct":"1","esimcu":"2"]
        if names[id] != nil { return id }
        if id.isEmpty, let fallback=["0":"11","4":"12","1":"1","2":"0","3":"2"][data.string("simcard_active_slot_temp_web")] {return fallback}
        return aliases[type] ?? aliases[id.lowercased()] ?? id
    }
    static func unread(_ data:Object) -> Int {
        max(0,Int(data.string("sms_unread_num")) ?? 0,
            (Int(data.string("sms_dev_unread_num")) ?? 0) + (Int(data.string("sms_sim_unread_num")) ?? 0))
    }
    static func telecomState(_ reply:String)throws->Int {
        let items=reply.split(whereSeparator:\.isWhitespace)
        guard items.first=="CURRENT",items.count<=2 else {throw Problem.response}
        guard items.count==2 else {return -1}
        switch items[1] {
        case "ACTIVE":return 0
        case "ON_HOLD":return 1
        case "DIALING","CONNECTING":return 2
        case "RINGING":return 4
        case "SELECT_PHONE_ACCOUNT":return 6
        case "DISCONNECTING":return 7
        case "DISCONNECTED":return -1
        default:throw Problem.response
        }
    }
}

struct BridgeFailure:LocalizedError {
    let message:String
    init(_ text:String){message=text}
    var errorDescription:String? {message}
}

/// A single, expiring authorization from an explicit dial or answer confirmation.
struct AudioHandoff {
    private var expiry:Date?
    private var starting=false
    private var answering=false
    mutating func arm(answer:Bool,now:Date=Date()){
        expiry=now.addingTimeInterval(90)
        answering=answer
        starting=false
    }
    mutating func cancel(){expiry=nil}
    mutating func consume(_ state:Int?,now:Date=Date())->Bool{
        guard let expiry,now<expiry,let state else {cancel();return false}
        if state==0{cancel();return true}
        if state == -1 && !starting && expiry.timeIntervalSince(now)>78 {return false}
        if answering ? state==4 : (state==2 || state==3) {starting=true}
        else {cancel()}
        return false
    }
}
