![F50 随行 · 在 iPhone 上管理中兴 F50 Pro](docs/images/cover.png)

# F50Pocket · F50 随行

连接随身 Wi-Fi 后，在 iPhone 上看实时网速、查每日用量、收发设备 SIM 卡的短信。支持中兴 F50 Pro 搭配 UFI-TOOLS 完整版，无需 OpenWrt。独立开发，与中兴及运营商无隶属关系。

[编译安装](docs/BUILD.md) · [自建短信推送](docs/PUSH.md) · [使用与排障](docs/GUIDE.md) · [隐私与反馈](SECURITY.md)

| 适配设备 | 手机系统 | 界面 | 可选组件 |
| --- | --- | --- | --- |
| F50 Pro，参考固件 UFI-TOOLS 4.1.1 完整版 | iOS 26 及以上 | SwiftUI · Charts | Go 音频桥、Node.js 推送中转 |

## 界面

| 浅色概览 | 深色概览 | 短信收件箱 |
| :---: | :---: | :---: |
| ![浅色概览](docs/images/0.jpg) | ![深色概览](docs/images/16.jpg) | ![短信](docs/images/2.jpg) |
| 短信通知 | F50 系统拨号 | 设置 |
| ![通知](docs/images/9.jpg) | ![电话](docs/images/3.jpg) | ![设置](docs/images/8.jpg) |

截图使用模拟数据。通知状态、运营商、号码和速率仅供界面展示。

## 可以做什么

- 概览 · 同一张图对比最近 60 秒的下载和上传。轻点流量圆环看今天、昨天和历史用量，轻点网速数字看单项详情。
- 网络 · 查询信号、运营商和当前 SIM 卡。可选卡槽由设备上报，切卡会短暂断网。
- 短信 · 读写设备短信，打开未读消息时同步已读。下拉或轻点放大镜展开搜索。自动转发在「设置 → 短信」中管理。
- 通知 · 可选自建中转。支持新短信事件、正文预览和重启恢复，需额外部署并授予设备权限。
- 电话 · 控制 F50 系统拨号、接听和挂断。双向音频仍在实验中，接通状态和音频测试成功都不能证明双方能听见声音。
- 设备 · 查看联网终端、温度和设备状态，按固件能力管理高级功能、浏览 SMB 共享文件。
- 外观 · 薄荷、海蓝、鸢尾、果冻四套主题，支持浅色、深色和跟随系统。

## 从源码运行

准备一台装有 Xcode、XcodeGen、Python 3 和 Git 的 Mac。以下命令在终端运行。第二个仓库只用于读取公开协议文档。

```sh
git clone https://github.com/shaoyou11/F50Pocket.git
git clone https://github.com/kanoqwq/UFI-TOOLS.git
cd F50Pocket
python3 scripts/configure.py ../UFI-TOOLS/API_Doc.md
sh scripts/project.sh
open F50Pocket.xcodeproj
```

在 Xcode 中选择自己的 Team 和唯一 Bundle ID，连接 iPhone 后运行。允许本地网络访问，连接 F50 的 Wi-Fi，打开右上角设置，填写设备地址、端口和自己的登录信息。先确认首页能显示运营商和信号，再按需配置高级功能。

仓库不提供安装包、私人推送服务、签名证书或设备凭据。普通本地使用无需部署服务器。需要双向音频实验或锁屏推送时，请先阅读[构建选项](docs/BUILD.md)。

## 代码导航

| 位置 | 内容 |
| --- | --- |
| App/Model.swift、Client.swift、Protocol.swift | 连接状态、设备接口、认证、编解码 |
| App/Home.swift、Daily.swift、Insights.swift | 概览、历史数据和图表 |
| App/Inbox.swift、Push.swift、Monitor.txt、BootTask.txt | 短信界面、通知注册、设备端检测和启动任务 |
| App/Voice*.swift、VoiceBridge/ | 通话状态、音频会话和 ARM64 桥接程序 |
| App/SharedFiles.swift、Vendor/SMBClient/ | 共享目录浏览和本地 Swift 包 |
| Relay/、Tests/、scripts/ | 推送中转、离线测试和构建脚本 |

## 参考与授权

感谢 [UFI-TOOLS](https://github.com/kanoqwq/UFI-TOOLS) 的设备接口文档。相关项目可参考 [MiFiBar](https://github.com/xxooioo/MiFiBar) 和 [f50pro-suite](https://github.com/yushu-ing/f50pro-suite)。

随附的 SMBClient 保留[原 MIT 许可](Vendor/SMBClient/LICENSE)。本仓库自有代码和设计暂未指定开源许可证。公开可见不代表授予再分发或商业使用许可。
