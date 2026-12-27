import Foundation

enum BootMode:String { case on,off,check }
enum BootStatus:String {
    case on,off,restored,unavailable,conflict,version,unknown,storage,syntax,missing
    var installed:Bool { self == .on || self == .restored }
    var title:String {
        switch self {
        case .on:return "已配置 · 待重启验证"
        case .restored:return "本次开机已自动恢复"
        case .off:return "未开启"
        case .unavailable:return "请检查高级功能和文件共享"
        case .version:return "当前工具版本不兼容"
        case .conflict:return "启动脚本有变动，请检查"
        case .storage:return "启动文件读写失败，请检查文件共享权限"
        case .syntax:return "原启动脚本有语法错误，未修改"
        case .missing:return "短信检测任务缺失，请重新连接"
        case .unknown:return "状态未确认，点按重新检查"
        }
    }
}

extension Client {
    func bootTask(_ event:String,_ mode:BootMode) async throws -> BootStatus {
        guard let file=Bundle.main.url(forResource:"BootTask",withExtension:"txt") else { throw Problem.response }
        let folder="sms-notify-"+Wire.digest(event).prefix(16)
        let body=try String(contentsOf:file,encoding:.utf8)
            .replacingOccurrences(of:"@FOLDER@",with:String(folder))
            .replacingOccurrences(of:"@PORT@",with:String(endpoint.port))
        let command="mode="+mode.rawValue+"; folder="+folder+"; export mode folder; echo '"+Data(body.utf8).base64EncodedString()+"' | base64 -d | sh"
        let result=try await bootEditor(command)
        if result.isEmpty {return .unavailable}
        let state=BootStatus(rawValue:result) ?? .unknown
        if mode != .check && state.rawValue==mode.rawValue {
            let verified=try await bootTask(event,.check)
            if mode == .on && verified.installed {
                let marker="cd /data/data/com.minikano.f50_sms/files/"+folder+" && cat /proc/sys/kernel/random/boot_id > test-on-boot && echo ready"
                _ = try? await monitorRequest(marker)
            }
            return verified
        }
        return state
    }
}
