import SwiftUI
import AppKit
import ServiceManagement

private func jobURL(_ label: String) -> URL {
    FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/LaunchAgents/").appendingPathComponent(label + ".plist")
}
// A role change does not replace the original login item.
var agent: String {
    let preferred = sending ? "local.voxlink.send" : "local.voxlink.receive"
    let other = sending ? "local.voxlink.receive" : "local.voxlink.send"
    return [preferred, other].first { FileManager.default.fileExists(atPath: jobURL($0).path) } ?? preferred
}
var hasLegacyLoginItem: Bool { FileManager.default.fileExists(atPath: jobURL(agent).path) }
func loginCommand(_ command:String)->String? {
 let task=Process(),pipe=Pipe()
 task.executableURL=URL(fileURLWithPath:"/bin/launchctl")
 let domain="gui/\(getuid())"
 task.arguments=[command,command=="print-disabled" ? domain : domain+"/"+agent]
 task.standardOutput=pipe
 do {try task.run()} catch {return nil}
 let data=pipe.fileHandleForReading.readDataToEndOfFile()
 task.waitUntilExit()
 return task.terminationStatus==0 ? String(decoding:data,as:UTF8.self) : nil
}
func loginEnabled()->Bool? {
 if !hasLegacyLoginItem {return SMAppService.mainApp.status == .enabled}
 guard let result=loginCommand("print-disabled") else{return nil}
 if let disabled = VoxLinkConfiguration.disabled(agent, in: result) { return !disabled }
 guard let data = try? Data(contentsOf: jobURL(agent)),
       let job = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
 return job["Disabled"] as? Bool != true
}
final class Dashboard:ObservableObject {
 @Published var switching=false
 @Published var protection=""
 @Published var route="局域网"
 @Published var isPaired=false
 @Published var login=loginEnabled() ?? true
 @Published var error=""
 @Published var title="正在连接"
 @Published var subtitle=""
 @Published var online=false
 @Published var canStop=true
 @Published var localName=""
 @Published var peerName=""
 @Published var peerCode=""
 @Published var mic="系统默认麦克风"
 @Published var readings=Readings()
 private var window=ReadingWindow()
 func publishNumbers(){
  if let next=window.take(at:now()), next != readings {readings=next}
 }
 func resetNumbers(){
  window=ReadingWindow()
  readings=Readings()
  wave=Array(repeating:0,count:19)
  rtt=0;jitter=0;latency=0
 }
 var latency=0
 var rtt=0
 var jitter=0
 @Published var wave=Array(repeating:0.0,count:19)
 func update(_ level:Double,_ lag:Double,_ ping:Double,_ variance:Double){
  guard [level,lag,ping,variance].allSatisfy({$0.isFinite && abs($0)<1e9}) else{return}
  latency=Int(lag);rtt=Int(ping);jitter=Int(variance)
  window.collect(level:Int(level),latency:latency,rtt:rtt,jitter:jitter)
  if !readings.hasSample && rtt>0 {publishNumbers()}
  wave=Array(wave.dropFirst())+[max(0,min(1,(level+60)/56))]
 }
 func setLogin(_ value:Bool){
  if hasLegacyLoginItem {
   guard loginCommand(value ? "enable":"disable") != nil else {
    error="未能更改登录启动设置，请重试。";return
   }
  } else {
   do {
    if value {try SMAppService.mainApp.register()}
    else {try SMAppService.mainApp.unregister()}
   } catch {
    self.error="未能更改登录启动设置，请重试。";return
   }
   if SMAppService.mainApp.status == .requiresApproval {
    SMAppService.openSystemSettingsLoginItems()
    login=false
    return
   }
  }
  guard loginEnabled()==value else {
   error="未能更改登录启动设置，请重试。";return
  }
  login=value;error=""
 }
}
let dashboard=Dashboard()

private struct LevelWave: View {
    let wave: [Double]
    let online: Bool
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceMotion) var still
    var body: some View {
        let dark=scheme == .dark
        LinearGradient(colors:dark ? [Color(red:0.71,green:0.61,blue:1),.cyan,.mint] : [.indigo,.blue,.teal],
                       startPoint:.leading,endPoint:.trailing)
        .frame(width:186,height:78)
        .mask {
            HStack(spacing:4) {
                ForEach(wave.indices,id:\.self) { i in
                    let envelope = 0.24 + 0.76 * sin(Double(i) * .pi / Double(max(1,wave.count - 1)))
                    Capsule().frame(width:6,height:online ? 5+72*wave[i]*envelope : 5)
                }
            }
            .animation(still ? nil : .easeInOut(duration:0.18),value:wave)
            .animation(still ? nil : .easeOut(duration:0.26),value:online)
        }
        .opacity(online ? 1 : 0.30)
        .accessibilityHidden(true)
    }
}

struct Console: View {
    @ObservedObject var state = dashboard
    var isSender = sending
    var icon: NSImage = NSApp.applicationIconImage
    @AppStorage("autoRetry") var autoRetry = true
    @AppStorage("switchInput") var switchInput = true
    @AppStorage("bufferMode") var bufferMode = BufferMode.balanced
    @AppStorage("delay") var delay = 2
    @Environment(\.accessibilityReduceMotion) var still
    @Environment(\.colorScheme) var scheme
    @Environment(\.colorSchemeContrast) var contrast

    private var quality: String { state.readings.quality }
    private var mint: Color { scheme == .dark ? Color(red:0.41,green:0.96,blue:0.81) : Color(red:0,green:0.39,blue:0.30) }
    private var warning: Color { scheme == .dark ? .orange : Color(red:0.62,green:0.30,blue:0.02) }
    private var peer: String { peerLabel(isSender) }
    private var display:DeviceDisplay {
        DeviceDisplay(sender:isSender,local:state.localName,peer:peer,code:state.peerCode)
    }
    private var motion: Animation? { still ? nil : .easeInOut(duration:0.23) }
    private var status: String {
        if state.online {return isSender ? L("正在共享") : L("正在接收")}
        if !state.canStop {return state.title}
        if isSender {return state.protection.hasPrefix(L("断线缓存中")) ? L("断线缓存中") : L("等待连接")}
        return state.title==L("等待重试") ? state.subtitle : L("正在连接")
    }

    private var heading: some View {
        HStack(spacing:8) {
            Image(nsImage:icon).resizable().frame(width:32,height:32)
            Text("VoxLink").font(.system(size:17,weight:.semibold))
            Text(display.role).font(.system(size:13)).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity).padding(.bottom,14)
    }

    @ViewBuilder private var actionsRow: some View {
        HStack(spacing:9) {
            if !state.canStop {
                StudioButton(primary:true,action:{actions.reconnect()}) {
                    Label(isSender ? L("恢复共享") : L("连接"),systemImage:isSender ? "play.fill" : "link")
                }
            } else {
                StudioButton(primary:isSender,action:{actions.disconnect()}) {
                    Label(isSender ? L("暂停共享") : state.online ? L("断开连接") : L("取消连接"),
                          systemImage:isSender ? "pause.fill" : "stop.fill")
                }
                if !isSender {
                    StudioButton(primary:true,action:{actions.reconnect()}) {
                        Label(L("重新连接"),systemImage:"arrow.clockwise")
                    }.help(L("重新比较网络路径，音频会短暂停顿。"))
                }
            }
        }
        .animation(motion,value:state.canStop)
    }

    private var banner: some View {
        HStack(spacing:4) {
            VStack(alignment:.leading,spacing:6) {
                HStack(spacing:6) {
                    if !state.online && state.canStop {
                        ProgressView().controlSize(.small).frame(width:15,height:15)
                    } else {
                        Circle().fill(state.online ? mint : Color.secondary).frame(width:8,height:8)
                    }
                    Text(status).foregroundStyle(state.online ? mint : Color.primary)
                    if state.online {
                        Text("·").foregroundStyle(.secondary)
                        Label(L(state.route),systemImage:state.route == "Wi-Fi 直连" ? "antenna.radiowaves.left.and.right" : "network")
                            .labelStyle(.titleAndIcon)
                    }
                }.font(.system(size:13,weight:.medium)).lineLimit(1)
                .animation(motion,value:state.online)
                Text(display.title).font(.system(size:30,weight:.bold)).lineLimit(1).minimumScaleFactor(0.76).truncationMode(.middle).help(display.hint)
                Text(display.direction(state.online)).font(.system(size:14,weight:.medium))
                    .lineLimit(1).truncationMode(.middle).help(display.hint)
                Text((isSender ? L(state.mic) : "BlackHole 2ch") + (state.online ? "  ·  24 kHz" : ""))
                    .font(.system(size:14)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).help(isSender ? L(state.mic) : "BlackHole 2ch")
                actionsRow.padding(.top,9)
            }
            Spacer(minLength:0)
            LevelWave(wave:state.wave,online:state.online)
        }
        .padding(.horizontal,12).padding(.top,3).padding(.bottom,20)
    }

    private func stat(_ title:String,_ value:String,_ tint:Color = .primary) -> some View {
        VStack(spacing:5) {
            Text(title).font(.system(size:12)).foregroundStyle(.secondary)
            Text(state.online ? value : "—").font(.system(size:17,weight:.semibold))
                .monospacedDigit().foregroundStyle(state.online ? tint : .secondary)
                .lineLimit(1).minimumScaleFactor(0.72)
                .transaction { tx in tx.animation=nil;tx.disablesAnimations=true }
        }.frame(maxWidth:.infinity).accessibilityElement(children:.combine)
    }
    private var metrics: some View {
        HStack(spacing:0) {
            stat(L("估算延迟"),state.readings.latencyText).help(L("包含采集分包、网络和缓冲，不含语音识别耗时。"))
            Divider().frame(height:29)
            stat(L("音频峰值"),state.readings.peakText)
            Divider().frame(height:29)
            stat(L("网络质量"),L(quality),state.readings.rtt == 0 ? .secondary : quality == "良好" ? mint : warning)
            Divider().frame(height:29)
            stat(L("往返 / 抖动"),state.readings.rtt > 0 ? "\(state.readings.rtt) / \(state.readings.jitter) ms" : "—")
        }.padding(.vertical,14).modifier(Surface())
    }

    private var rule: some View {
        Rectangle().fill(.primary.opacity(contrast == .increased ? 0.30 : 0.085))
            .frame(height:1).padding(.leading,30)
    }
    private var routing: some View {
        ConnectionSelector(enabled:state.canStop,online:state.online,actual:state.route,switching:state.switching,select:actions.selectRoute)
            .padding(.vertical,11)
    }
    private var microphoneRow: some View {
        settingRow("mic",L("输入麦克风")) { InputPicker(sender:isSender) }
    }
    private var options: some View {
        VStack(spacing:0) {
            if isSender {
                microphoneRow
                rule
                settingRow("laptopcomputer",L("已配对设备")) {
                    Text(peer).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        .help(display.hint)
                }
                rule
                settingRow("lock",L("传输加密")) {Text("AES-GCM").foregroundStyle(.secondary)}
                rule
            } else {
                routing
                rule
                microphoneRow
                rule
                settingRow("arrow.triangle.2.circlepath",L("意外断开后自动重连")) {
                    if autoRetry {
                        Picker(L("首次重试"),selection:$delay) {
                            ForEach([2,5,10,30],id:\.self) { Text(String($0)+L(" 秒")).tag($0) }
                        }.labelsHidden().frame(width:86).accessibilityLabel(L("首次重试间隔"))
                         .help(L("首次重试间隔。连续失败时会延长等待时间。"))
                         .transition(.opacity)
                    }
                    Toggle(L("意外断开后自动重连"),isOn:$autoRetry).labelsHidden().fixedSize()
                }.animation(motion,value:autoRetry)
                rule
                settingRow("arrow.left.arrow.right",L("自动切换默认麦克风")) {
                    Toggle(L("自动切换默认麦克风"),isOn:$switchInput).labelsHidden().fixedSize()
                }.help(L("下次连接时切换到 BlackHole，断开时尝试恢复之前的输入。"))
                rule
            }
            SpeechOption(sender:isSender,status:state.protection,change:actions.changeSpeech,inConsole:true)
            rule
            settingRow("power",L("登录时启动")) {
                Toggle(L("登录时启动"),isOn:Binding(get:{state.login},set:{state.setLogin($0)})).labelsHidden().fixedSize()
            }
        }
        .toggleStyle(StudioSwitch()).controlSize(.regular)
        .padding(.horizontal,17).padding(.vertical,3).modifier(Surface())
    }

    private var footer: some View {
        HStack {
            Button(action:{actions.forget()}) {
                Label(L("解除配对…"),systemImage:"link")
            }.buttonStyle(.plain).fixedSize().help(L("停止共享并通知对方解除配对，操作前需要确认"))
            Spacer()
            LanguagePicker()
            Spacer()
            Button {
                if let url=URL(string:"x-apple.systempreferences:com.apple.Sound-Settings.extension") {NSWorkspace.shared.open(url)}
            } label: {Label(L("声音设置"),systemImage:"speaker.wave.2")}
            .buttonStyle(.plain)
        }.font(.system(size:13)).foregroundStyle(.secondary).padding(.horizontal,5).padding(.top,16)
    }
    var body: some View {
        VStack(spacing:0) {
            heading
            banner
            metrics
            if !isSender {BufferSelector(selection:$bufferMode).padding(.top,12)}
            Text(isSender ? L("共享设置") : L("连接与输入")).font(.system(size:15,weight:.semibold))
                .frame(maxWidth:.infinity,alignment:.leading).padding(.leading,4).padding(.top,17).padding(.bottom,9)
            options
            if !state.error.isEmpty {
                Label(L(state.error),systemImage:"exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(warning).fixedSize(horizontal:false,vertical:true).padding(.top,8)
            }
            footer
        }
        .padding(.horizontal,20).padding(.top,14).padding(.bottom,19)
        .frame(width:540).background(StudioCanvas())
    }
}

struct ControlRoot: View {
    @ObservedObject var languages=Languages.shared
    @ObservedObject var model=dashboard
    @Environment(\.accessibilityReduceMotion) var still
    var body: some View {
        Group {
            if model.isPaired { Console(isSender:sending) }
            else { SetupView() }
        }.id(languages.effective)
        .animation(still ? nil : .easeInOut(duration:0.25),value:model.isPaired)
    }
}
private(set) var consoleWindow:NSWindow?

extension Controls: NSWindowDelegate {
    // The status item's menu is independent of the regular app's main menu.
    // Use AppKit key equivalents so the shortcuts work only in VoxLink.
    private func installConsoleMenu() {
        let main = NSMenu()
        func submenu(_ title:String) -> NSMenu {
            let item = main.addItem(withTitle:title,action:nil,keyEquivalent:"")
            let menu = NSMenu(title:title)
            item.submenu = menu
            return menu
        }
        let application = submenu("VoxLink")
        application.addItem(withTitle:L("隐藏 VoxLink"),action:#selector(NSApplication.hide(_:)),keyEquivalent:"h").target = app
        application.addItem(.separator())
        application.addItem(withTitle:L("退出 VoxLink"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q").target = app
        let edit = submenu(L("编辑"))
        edit.addItem(withTitle:L("复制"),action:#selector(NSText.copy(_:)),keyEquivalent:"c")
        edit.addItem(withTitle:L("全选"),action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        let windows = submenu(L("窗口"))
        windows.addItem(withTitle:L("关闭控制台"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        windows.addItem(withTitle:L("最小化"),action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        app.mainMenu = main
    }

    func updateConsoleLanguage(){
        guard let window=consoleWindow else{return}
        window.title=L("VoxLink 控制台")
        installConsoleMenu()
    }
    @objc func showConsole() {
        if consoleWindow == nil {
            let controller = NSHostingController(rootView:ControlRoot())
            controller.safeAreaRegions = []
            let window = NSWindow(contentViewController:controller)
            window.title = L("VoxLink 控制台")
            window.styleMask = [.titled,.closable,.miniaturizable,.fullSizeContentView]
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.delegate = self
            window.center()
            consoleWindow = window
            installConsoleMenu()
        }
        guard let window = consoleWindow else {return}
        if let value = loginEnabled() {dashboard.login = value}
        if app.activationPolicy() != .regular { app.setActivationPolicy(.regular) }
        if app.isHidden {app.unhide(nil)}
        if window.isMiniaturized {window.deminiaturize(nil)}
        app.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
        NSLog("VoxLink console opened")
    }

    func windowWillClose(_ notification:Notification) {
        guard let window = notification.object as? NSWindow, window === consoleWindow else {return}
        // Let AppKit finish closing before dropping the Dock icon. A fast
        // reopen in the same run loop must keep the new window in the Dock.
        NSLog("VoxLink console closed")
        DispatchQueue.main.async { [weak window] in
            guard let window, window === consoleWindow, !window.isVisible, !window.isMiniaturized else {return}
            app.setActivationPolicy(.accessory)
        }
    }

    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        showConsole()
        return false
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {false}
}
