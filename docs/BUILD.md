# 编译与测试

## 本地版

1. 安装支持 iOS 26 SDK 或更新 SDK 的 Xcode 并完成首次启动。使用 Homebrew 可执行 `brew install xcodegen`。
2. 执行 [README](../README.md) 中的克隆和配置命令。已验证的 UFI-TOOLS 文档版本为 `d8ddb10`。若上游格式改变，可在独立克隆内运行 `git -C ../UFI-TOOLS show d8ddb10:API_Doc.md > /tmp/F50-API_Doc.md`，再将该文件路径传给 configure.py。
3. 配置脚本离线读取公开文档，核对协议常量摘要并生成 App/UFIConfig.plist。它不读取路由器密码。缺少该文件时，可编译界面，但带签名的设备请求会停止并提示重新配置。
4. project.yml 是工程来源。新增或移除资源后重新运行 `sh scripts/project.sh`。要长期使用自己的包标识，请先改 project.yml 中的 PRODUCT_BUNDLE_IDENTIFIER，重新生成会覆盖 Xcode 工程内的手工修改。
5. 在 Signing & Capabilities 选择自己的开发团队。常规版不启用 APNs 权限。真机首次运行按系统提示信任开发者并允许本地网络访问。

仅检查编译，无需 Apple 签名：

```sh
xcodebuild -scheme F50Pocket -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## 可选音频桥

需 Go 1.23 或更新版本。先运行 `sh VoiceBridge/build.sh`，再生成工程。脚本交叉编译 Linux ARM64 程序，生成 App/VoiceBridge.bin 和 VoiceHash.txt。没有这两个资源时请跳过音频桥测试。两份文件必须来自同一次构建。

仅在本人设备和可信局域网中测试。设备端安装需要管理员权限。先在电话页做只读检测，再测试合成帧回传。不要把音频桥端口映射到互联网。实际语音受设备驱动、音频路由、网络和运营商影响。

## 可选推送版

完成[服务器和证书配置](PUSH.md)后运行 `sh scripts/project.sh push`。该模式额外生成 local-push.yml、推送权限和构建阶段的中转主机配置。切回本地版时先把 Relay.plist 和 RelayCA.cer 移出 App，再重新生成工程。

## 离线回归

先生成 UFIConfig.plist。准备 Swift、Python 3、Node.js、jq 和 Go，然后在项目根目录运行：

```sh
sh scripts/check.sh
```

测试覆盖请求签名、中文短信、状态解析、用量统计、开机脚本、通知预览和语音帧处理。测试使用本地样例，不向真实号码发送短信或拨号。真机仍需单独验证设备权限、重启恢复、锁屏可见性和通话上下行。
