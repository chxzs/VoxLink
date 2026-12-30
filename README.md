<p align="center">
  <img src="docs/icon.png" alt="" width="96">
</p>

# VoxLink

Share a microphone between two Macs. Plug a headset into one Mac and use it for calls or dictation on the other. The same menu bar app runs on both. No account or cloud relay is required.

[简体中文使用指南](docs/Guide.zh-Hans.md) · [Windows 端开发计划](docs/Windows.zh-Hans.md) · [Apache 2.0](LICENSE)

<p align="center">
  <img src="docs/sender.png" alt="Sender sharing a microphone" width="350" valign="top">
  <img src="docs/receiver.png" alt="Receiver with connection and buffering controls" width="350" valign="top">
</p>

*The screenshots use example devices and simulated network readings.*

## How it works

- **Sender** captures a built-in, USB or headset microphone. You can select the input from either Mac after pairing.
- **Receiver** sends audio to BlackHole 2ch. Select it as the microphone in your call or dictation app.
- **Connection** can use peer-to-peer Wi-Fi, the local network, or automatically compare both routes. The menu shows the active route, estimated audio delay, jitter and peak level.
- **Buffering** offers three presets. Optional speech recovery holds up to 60 seconds in memory during a dropout. Replaying buffered audio can add delay.

The interface supports English, Simplified Chinese and Traditional Chinese. Use the globe on the pairing screen or at the bottom of the console to override the system language on either Mac.

## Build and pair

This source build targets Apple silicon Macs running macOS 14 or later. Use the Swift toolchain and macOS 26 SDK from Xcode 26 or its command line tools. Windows support is planned.

1. On the **receiver**, install [BlackHole 2ch](https://github.com/ExistentialAudio/BlackHole) and [switchaudio-osx](https://github.com/deweller/switchaudio-osx) separately. The receiver currently expects `/opt/homebrew/bin/SwitchAudioSource`. With Homebrew, run `brew install switchaudio-osx`.
2. Build on each Mac from the repository root.

   ```sh
   bash build.sh
   ```

3. Quit any running copy. Move `build/VoxLink.app` into Applications and open it. Allow local network and microphone access when prompted. The build is signed locally. macOS may ask for permission again after a rebuild.
4. Choose **Share Microphone** on the sender and **Receive Audio** on the receiver. Select the matching device ID. Compare the six digits on both Macs and confirm only if they match and you recognize the other device.
5. Select **BlackHole 2ch** in the receiving app. The receiver can also switch your system input and attempt to restore it on disconnect.

## Privacy and control

Pairing starts sharing when both Macs are connected. An existing pair can reconnect automatically on launch. Closing the console with ⌘W leaves the menu bar app running. To stop capture immediately, choose **Pause Sharing** on the sender or quit VoxLink there.

When **Preserve speech** is on, the sender may continue capturing for up to 60 seconds after the connection drops. Pausing on the sender clears its buffer. Resuming cannot recover audio lost to expiry, sleep or an app restart.

Audio uses authenticated encryption. Paired Macs exchange their computer names and microphone information. Local pairing data lives under `~/Library/Application Support/ProMic` for compatibility. Never attach that directory, pairing files, audio or unredacted logs to an issue.

## Development

The app uses SwiftUI, AppKit, Core Audio, Network and CryptoKit. The receiver is a separate helper bundled with the app.

| Area | Files |
| --- | --- |
| Discovery, pairing and control | `Routes.swift`, `Pairing.swift`, `PairControl.swift` |
| Capture and output | `Microphones.swift`, `Sender.swift`, `receiver.swift` |
| Transport and recovery | `Transport.swift`, `Recovery.swift`, `BufferMode.swift` |
| App and interface | `main.swift`, `Console.swift`, `MenuSummary.swift`, `Studio.swift`, `MicModel.swift`, `Language.swift` |

Run `bash tests/check.sh` with Python 3 and the Swift toolchain. The checks use synthetic PCM, disposable test identities and local network connections. They include a simulated ten-second outage and a byte-for-byte replay check.

After building, run `bash tests/menu/run.sh` for popover tests, `bash tests/dock/run.sh` for window behavior, and `bash tests/setup/run.sh` for the pairing UI. These tests open windows in a graphical macOS session. Automated button presses need Accessibility access. Screenshot capture needs Screen Recording access. Generated artifacts stay in `build/` and `preview/`.

## License

Copyright 2026 VoxLink contributors. Distributed under the [Apache License, Version 2.0](LICENSE). BlackHole and switchaudio-osx are separate projects with their own licenses. Neither is bundled here.
