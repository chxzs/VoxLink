<p align="center">
  <img src="docs/icon.png" alt="" width="96">
</p>

<h1 align="center">VoxLink</h1>
<p align="center"><strong>Use the microphone on one Mac as the input on another.</strong><br>把一台 Mac 的麦克风，变成另一台 Mac 的音频输入。</p>
<p align="center">
  <a href="https://github.com/chxzs/VoxLink/releases/latest/download/VoxLink-macOS-arm64.dmg"><strong>Download for Mac · 下载安装包</strong></a>
  ｜ <a href="docs/Guide.zh-Hans.md">简体中文指南</a>
  ｜ <a href="docs/Guide.zh-Hant.md">繁體中文指南</a>
  ｜ <a href="https://github.com/chxzs/VoxLink/releases/latest">Release notes &amp; SHA-256</a>
</p>

**Apple silicon · macOS 14+** · [BlackHole 2ch](https://existential.audio/blackhole/) required on the receiving Mac only. No account, server or command-line tools needed.

> This download is locally signed and **not notarized by Apple**. macOS may block it on first launch. Review [Apple’s safety guidance](https://support.apple.com/en-us/102445) before opening it.
>
> 仅支持 Apple 芯片的 Mac。接收端需另装 BlackHole 2ch。本版未经 Apple 公证，首次打开可能被系统拦截。请先核对下载来源和校验值，参阅 [Apple 安全说明](https://support.apple.com/zh-cn/102445)。

Your headset is plugged into your MacBook Pro, but your meeting is on your MacBook Air. Leave the headset where it is. Run VoxLink on both Macs and select **BlackHole 2ch** in the meeting app. Audio travels over direct Wi-Fi or your local network.

<p align="center">
  <img src="docs/sender-console.png" alt="VoxLink sender console with microphone, sharing and login settings" width="380" align="top">
  <img src="docs/receiver-console.png" alt="VoxLink receiver console with connection, audio buffer and speech recovery settings" width="380" align="top">
</p>

*Sender and receiver consoles with sample devices and audio readings.*

## Get started

1. **Both Macs** — [Download the DMG](https://github.com/chxzs/VoxLink/releases/latest/download/VoxLink-macOS-arm64.dmg), open it and drag VoxLink to Applications. Eject the disk image.
2. **Receiver only** — Install [BlackHole 2ch](https://existential.audio/blackhole/). Check that it appears in System Settings → Sound → Input. Choose the two-channel edition.
3. **Pair** — Open VoxLink on both Macs. Choose **Share Microphone** on the Mac with the mic and **Receive Audio** on the other. Select the matching device ID. Confirm only if you recognize the other Mac and the six digits match on both screens. Grant microphone and local network access when prompted.
4. **Use your mic** — Choose **BlackHole 2ch** as the input in your call or dictation app. Speak into the sender’s mic and check the input meter on the receiver.

## Upgrading to 1.0.1

Quit VoxLink on both Macs, replace each app in its existing location, eject the disk image and open the installed copy. Leave the old data in place. The first launch moves the old ProMic data folder to VoxLink and imports settings, including your microphone choice. Your existing pair can reconnect automatically. If both folders already exist, VoxLink keeps the new folder and leaves the old one untouched.

The new app identity fixes the placeholder icon in the macOS microphone menu. macOS may ask for microphone and local network access again. The early per-user launch agents migrate with their login preference. If you used the standard macOS login item, check **Launch at Login** in the console on each Mac and re-enable it if needed.

## Choose a setup

| Use case | Suggested settings | What to expect |
| --- | --- | --- |
| Calls on a stable network | Auto + Fast | Shorter buffer, more sensitive to jitter |
| Everyday dictation | Auto + Balanced | Buffer adjusts to changing network conditions |
| Longer voice notes | Balanced + Preserve speech | Up to 60 seconds of in-memory recovery during dropouts. Replay adds delay |
| Devices on a managed network | LAN Only | Uses the local network without attempting peer-to-peer Wi-Fi |

You can select the sender’s built-in, USB or headset microphone from either Mac. The menu shows the active route, estimated audio latency, jitter and peak level. Use the globe in the console to choose English, 简体中文 or 繁體中文.

## Troubleshooting

- **No sound in one app** — Check its own input selector. Some apps keep their previous microphone after the system input changes.
- **The other Mac is missing** — Check local network access on both Macs. Try the same local network and allow the devices to communicate.
- **Words arrive late** — Check the route and buffer settings. Audio delay excludes the time a speech recognition service takes to return text.

## Privacy and control

Pairing starts sharing when both Macs are connected. An existing pair can reconnect automatically on launch. Closing the console with ⌘W leaves the menu bar app running. To stop capture immediately, choose **Pause Sharing** on the sender or quit VoxLink there.

When **Preserve speech** is on, the sender may continue capturing for up to 60 seconds after the connection drops. Pausing on the sender clears its buffer. Resuming cannot recover audio lost to expiry, sleep or an app restart.

Audio uses authenticated encryption. Paired Macs exchange their computer names and microphone information. Local pairing data lives under `~/Library/Application Support/VoxLink`. Never attach that directory, pairing files, audio or unredacted logs to an issue.

## Development

Build from source on Apple silicon using the Swift toolchain and macOS 26 SDK in Xcode 26. The app targets macOS 14 or later.

```sh
bash build.sh           # build/VoxLink.app
bash tests/check.sh     # Swift and Python 3
bash packaging/dmg.sh   # build/release/<version>/, local signing only
```

The app uses SwiftUI, AppKit, Core Audio, Network and CryptoKit. The receiver is a separate helper bundled with the app.

| Area | Files |
| --- | --- |
| Discovery, pairing and control | `Routes.swift`, `Pairing.swift`, `PairControl.swift` |
| Capture and output | `Microphones.swift`, `AudioRouting.swift`, `Sender.swift`, `receiver.swift` |
| Transport and recovery | `Transport.swift`, `Recovery.swift`, `BufferMode.swift` |
| Local data and upgrade logic | `Configuration.swift` |
| App and interface | `main.swift`, `Console.swift`, `MenuSummary.swift`, `Studio.swift`, `MicModel.swift`, `Language.swift` |

Run `bash tests/check.sh` with Python 3 and the Swift toolchain. The checks use synthetic PCM, disposable test identities and local network connections. They include a simulated ten-second outage and a byte-for-byte replay check.

After building, run `bash tests/menu/run.sh` for popover tests, `bash tests/dock/run.sh` for window behavior, and `bash tests/setup/run.sh` for the pairing UI. These tests open windows in a graphical macOS session. Automated button presses need Accessibility access. Screenshot capture needs Screen Recording access. Generated artifacts stay in `build/` and `preview/`.

Windows support is planned. See the [Windows implementation notes](docs/Windows.zh-Hans.md).

## License

Copyright 2026 VoxLink contributors. Distributed under the [Apache License, Version 2.0](LICENSE). [BlackHole](https://github.com/ExistentialAudio/BlackHole) is a separate project with its own license. It is installed independently.
