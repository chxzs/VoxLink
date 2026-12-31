import AppKit
import SwiftUI
import CoreGraphics

let args = CommandLine.arguments
let app=NSApplication.shared
app.setActivationPolicy(.accessory)
let dark = !args.contains("light")
app.appearance=NSAppearance(named:dark ? .darkAqua : .aqua)
let sending=args.contains("send")
func peerLabel(_ sender:Bool)->String{sender ? "Studio MacBook Air" : "Studio MacBook Pro"}
class Controls:NSObject {
    func selectRoute(_ choice:Route){prefs.set(choice.rawValue,forKey:"routeMode")}
    func changeSpeech(_ value:Bool) {prefs.set(value,forKey:"speechFirst")}
    func disconnect() {}
    func forget() {}
    func reconnect() {}
}
let actions=Controls()
let appIcon=NSImage(contentsOfFile:"../build/VoxLink.iconset/icon_128x128.png")!
app.applicationIconImage=appIcon
let suite = "io.github.chxzs.voxlink.preview.\(UUID().uuidString)"
let prefs=UserDefaults(suiteName:suite)!
defer {prefs.removePersistentDomain(forName:suite)}
prefs.register(defaults:["speechFirst":true,"autoRetry":true,"switchInput":true,"routeMode":"direct","bufferMode":"low","delay":2])
if args.contains("centered") {
    prefs.set("auto",forKey:"routeMode")
    prefs.set("balanced",forKey:"bufferMode")
}
dashboard.localName=sending ? "Studio MacBook Pro" : "Studio MacBook Air"
dashboard.login=true
dashboard.mic="EarPods 麦克风"
dashboard.isPaired = !args.contains("setup")
dashboard.online = !args.contains("offline")
dashboard.title = "已手动断开"
dashboard.canStop = dashboard.online
dashboard.route="Wi-Fi 直连"
dashboard.update(-31,123,7,1)
dashboard.wave=[0.41,0.58,0.63,0.69,0.78,0.88,0.46,0.52,0.81,0.87,0.66,0.69,0.71,0.59,0.54,0.61,0.52,0.39,0.31]
microphones.list=MicList(choices:[MicChoice(id:"1",name:"EarPods 麦克风"),MicChoice(id:"2",name:"MacBook Pro 麦克风")],systemID:"1")
if args.contains("search") {
    dashboard.isPaired=false
    pairing.busy=true
    pairing.status="请在另一台 Mac 上选择「共享麦克风」。"
}
if args.contains("off") {
    prefs.set(false,forKey:"speechFirst")
    prefs.set(false,forKey:"autoRetry")
}
let content = ControlRoot().defaultAppStorage(prefs)
let controller = NSHostingController(rootView:content)
controller.safeAreaRegions = []
let w=NSWindow(contentViewController:controller)
w.title="VoxLink UI test"
w.styleMask=[.titled,.closable,.miniaturizable,.fullSizeContentView];w.titleVisibility = .hidden;w.titlebarAppearsTransparent=true;w.isMovableByWindowBackground=true
w.isReleasedWhenClosed=false;w.isOpaque=false;w.backgroundColor = .clear
w.center()
app.finishLaunching()
app.activate(ignoringOtherApps:true)
w.makeKeyAndOrderFront(nil)
func spin(_ duration:Double){RunLoop.main.run(until:Date(timeIntervalSinceNow:duration))}
func capture(_ name:String){
    guard CGPreflightScreenCaptureAccess(), w.windowNumber > 0 else {exit(2)}
    let p=Process()
    p.executableURL=URL(fileURLWithPath:"/usr/sbin/screencapture")
    p.arguments=["-x","-o","-l",String(w.windowNumber), name+".png"]
    try! p.run()
    while p.isRunning {spin(0.01)}
    precondition(p.terminationStatus==0)
}
spin(0.55)
if args.contains("languages") {
    for language in [AppLanguage.english,.traditional,.simplified] {
        Languages.shared.select(language)
        spin(0.55)
        capture(args[1]+"-"+language.rawValue)
    }
    Languages.shared.select(.system)
} else if args.contains("animate") {
    var finished=false
    Task { @MainActor in
        do {try await recordSwitches(window:w, settings:prefs)}
        catch {print(error);exit(1)}
        finished=true
    }
    while !finished {spin(0.02)}
} else { capture(args[1]) }
if args.contains("switch"){
    prefs.set("balanced",forKey:"bufferMode")
    spin(0.085);capture("between")
    spin(0.45);capture("balanced")
    prefs.set("stable",forKey:"bufferMode")
    spin(0.50);capture("stable")
}
w.orderOut(nil)
print(w.frame.size)
