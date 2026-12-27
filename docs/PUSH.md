# 可选功能 · 自建短信推送

普通收件箱不依赖中转。锁屏提醒的路径为 F50 检测未读数变化 → 自建 HTTPS 中转 → Apple APNs → iPhone。iPhone 无需持续打开 App。F50 和 iPhone 都需要能访问中转。

## 1. 准备服务

参考实现面向个人单实例。建议部署在本人可控、两端均能访问的受限网络中。注册接口没有独立用户审核，最多 64 个订阅，不能直接当作开放的多租户服务。限制入站来源，禁止代理记录请求正文。服务器需要能通过 HTTP/2 访问 Apple 推送服务。

在 Linux 上准备 Node.js 20 或更新版本、systemd 和专用低权限用户 f50notify。示例命令从仓库根目录执行。已有同名服务时先检查现有配置。

```sh
sudo useradd --system --no-create-home --shell /usr/sbin/nologin f50notify
sudo install -d -m 0755 /opt/f50notify
sudo install -d -m 0750 -o root -g f50notify /etc/f50notify
sudo install -d -m 0700 -o f50notify -g f50notify /var/lib/f50notify
sudo install -m 0644 Relay/relay.cjs /opt/f50notify/
sudo install -m 0644 Relay/f50notify.service /etc/systemd/system/
```

确认 Node 位于服务文件指定的位置。通过安全渠道在 /etc/f50notify 准备以下文件，属主 root、属组 f50notify、权限 0640。所有文件均留在仓库之外。

| 文件 | 用途 |
| --- | --- |
| provider.json | JSON 对象，字符串字段 team、kid、topic 分别对应 Apple Team ID、APNs Key ID 和自有 App 的完整 Bundle ID |
| provider.p8 | 自有 Apple APNs 签名私钥 |
| relay.key | HTTPS 服务器私钥 |
| relay.pem | 服务端 PEM 证书链，SAN 中的 IP 必须匹配客户端连接地址 |

服务默认监听 TCP 28443。保护好 /var/lib/f50notify/subscriptions.json，内含设备令牌、订阅标识摘要和发送时间。单实例写入，不要让多进程共享该文件。

```sh
sudo systemctl daemon-reload
sudo systemctl enable --now f50notify
sudo systemctl is-active f50notify
```

## 2. 配置客户端

在 Apple 开发者账户为自己的显式 App ID 启用 Push Notifications。project.yml 的包标识、描述文件和 provider.json 的 topic 必须一致。参考中转连接生产 APNs，使用生产推送环境的签名构建，例如 TestFlight。开发环境令牌不能用于该中转。

在 App 目录放置两个仅供本机构建的文件：

- RelayCA.cer 为签发服务证书的专用 CA 的 DER 公钥证书，不能放入私钥。
- Relay.plist 是字典，字符串键 url 的值为 HTTPS 协议、数字 IPv4 和显式端口组成的根地址。不要带尾斜杠、路径或查询参数。当前启动脚本不接受域名。

执行 `sh scripts/project.sh push` 后签名构建。构建脚本为该主机生成 ATS 配置。检查构建结果，客户端仍要求 HTTPS、匹配的主机和专用 CA。

## 3. 注册和验证

1. 连接自己的 F50，确认 UFI-TOOLS 完整版、高级功能和文件共享可用。打开短信页铃铛，允许 iOS 通知并完成注册。
2. 发送测试通知。成功仅说明服务接受请求，还需在手机实际查看。短时间连续请求可能被限流，间隔至少 5 秒。
3. 按需开启「显示短信正文」。关闭时仅发送事件。开启后可能包含发件人、最多 140 字预览、验证码及消息定位信息。预览读取失败可能只显示通用通知。
4. 「随设备启动」会写入设备启动任务。操作前备份原启动脚本。配置后先回查，待设备方便断网时再重启，确认任务恢复并用一条非敏感短信验证。不要只依赖测试按钮。
5. 若只在通知中心显示，检查 iOS 锁定屏幕、横幅、显示预览、专注模式和通知摘要。设备约每 8 秒轮询一次，未读数量未增加或两次检查间已读可能漏报。

## 4. 排障与停用

注册失败先检查 CA、服务器时间、手机路由和 TLS 主机匹配。HTTP 403 检查订阅是否仍有效，429 等待后重试，502 检查 APNs 签名、令牌环境和 topic。避免公开服务日志或设备输出。

停用时先在设备在线状态下关闭随设备启动并核对，再关闭短信通知。检查服务端订阅已移除、设备已停止检测，最后按需停用服务器。仅删除 iPhone App 可能留下设备任务。
