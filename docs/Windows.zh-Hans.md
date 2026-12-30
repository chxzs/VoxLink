# VoxLink 的 Windows 客户端方案

建议先交付 Windows 发送端，直接与现有 Mac 接收端互通。沿用一个项目与版本计划，分别生成 macOS 和 Windows 安装包。下述内容属于设计建议。

| 模块 | Mac | Windows 首版 |
|---|---|---|
| 控制台和托盘 | SwiftUI、AppKit | C#、[WinUI 3](https://learn.microsoft.com/en-us/windows/apps/winui/winui3/) 与系统托盘 |
| 采集 | Core Audio | [WASAPI](https://learn.microsoft.com/en-us/windows/win32/coreaudio/wasapi) 采集并转为 24 kHz PCM16 单声道 |
| 设备发现与连接 | Bonjour、TCP、Apple 点对点 Wi-Fi | 先接入同一局域网的服务发现与 TCP |
| 接收为系统输入 | BlackHole 2ch | 后续独立评估现成虚拟音频设备或自研驱动，参考 [SysVAD](https://learn.microsoft.com/en-us/samples/microsoft/windows-driver-samples/sysvad-virtual-audio-device-driver-sample/) |
| 开机启动和权限 | 当前用户登录项、麦克风授权 | 由 Windows 客户端接入系统登录启动与麦克风隐私设置 |

## 首次互通

1. 在 Windows 跑离线样例，独立验证音频与反馈数据的编码。对照 Pairing.swift、Routes.swift、Transport.swift、PairControl.swift、Recovery.swift 和 Sender.swift 实现双向确认、服务发现、路径探测、设备控制和断线补发。使用测试材料，不复制个人配对文件。
2. 先发合成音频，再接真实麦克风。验证配对取消、未授权设备、休眠恢复、热插拔和网络重连，记录丢帧、补静音和延迟分布。确认只切换缓冲时不会断开音频连接。
3. 单独验收 Windows 作为接收端。必须让其他应用能在系统输入列表中选择设备，单纯播放音频不能通过此项。Windows 端仍需实机验证。Apple 的点对点 Wi-Fi 只用于苹果设备间，详见 [TN3151](https://developer.apple.com/documentation/Technotes/tn3151-choosing-the-right-networking-api)。

## 什么时候考虑共用技术栈

如果两端都要维护多套复杂工作流且团队以 Web 为主，可将 Electron 作为共享界面，音频仍由平台服务负责。使用 [Electron 原生模块](https://www.electronjs.org/docs/latest/tutorial/using-native-node-modules) 时还要管理打包与 ABI 兼容。对当前这种常驻、界面精简的工具，优先共享协议、状态定义和测试样例。等两端运行数据表明重复维护缓冲与重连策略成本较高，再评估把这些模块提取为 Rust 或 C++ 库。
