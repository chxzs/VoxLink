import AppKit
import SwiftUI

UserDefaults.standard.register(defaults:["interfaceLanguage":"zh-Hans"])
precondition(Route.allCases == [.direct,.auto,.lan])
precondition(Route.allCases.firstIndex(of:.auto) == BufferMode.allCases.firstIndex(of:.balanced))
for (choice,raw,command) in [(Route.direct,"direct",22),(.auto,"auto",21),(.lan,"lan",23)] {
    precondition(Route(rawValue:raw) == choice && Route(command:UInt8(command)) == choice)
}
print("Passed route order, center alignment, stored values and command mapping")
var gate=ReadingWindow()
gate.collect(level:-44,latency:160,rtt:7,jitter:1)
precondition(gate.take(at:0)?.peak == -44)
gate.collect(level:-13,latency:167,rtt:15,jitter:4)
precondition(gate.take(at:0.3) == nil)
gate.collect(level:-32,latency:123,rtt:12,jitter:17)
let next=gate.take(at:1)!
precondition(next.peak == -13 && next.rtt == 12 && next.quality == "波动")
precondition(gate.take(at:2)==nil)
print("Passed refresh throttle, peak aggregation and quality checks")
let store=UserDefaults.standard
store.register(defaults:["speechFirst":true,"bufferMode":"balanced","routeMode":"direct"])
defer {store.removeObject(forKey:"bufferMode");store.removeObject(forKey:"routeMode")}
let app=NSApplication.shared
app.setActivationPolicy(.accessory)
app.appearance=NSAppearance(named:.darkAqua)
app.finishLaunching()
app.applicationIconImage=NSImage(contentsOfFile:"build/VoxLink.iconset/icon_128x128.png")!
microphones.list=MicList(choices:[MicChoice(id:"1",name:"EarPods 麦克风")],systemID:"1")
let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
defer{NSStatusBar.system.removeStatusItem(item)}
let button=item.button!
button.image=NSImage(systemSymbolName:"waveform",accessibilityDescription:"VoxLink Test")
let normal=MenuSnapshot(paired:true,online:true,sender:false,status:"正在接收",
    local:"Studio MacBook Air",peer:"Studio MacBook Pro",peerCode:"A1B2C3",device:"BlackHole 2ch",route:"Wi-Fi 直连",message:"已手动断开",
    numbers:Readings(latency:123,rtt:7,jitter:1,peak:-31,hasSample:true))
if CommandLine.arguments.contains("--localize") {
    let expected=Languages.shared.effective == .english ? "Receiving from " : "接收自 "
    precondition(normal.display.direction(true)==expected+normal.peer)
} else {
precondition(normal.display.title=="Studio MacBook Air" && normal.display.role=="接收端")
precondition(normal.display.direction(true)=="接收自 Studio MacBook Pro")
precondition(normal.display.direction(false)=="已配对 · Studio MacBook Pro")
precondition(normal.display.hint=="本机（接收端）Studio MacBook Air\n对方（共享端）Studio MacBook Pro\n配对编号 A1B2C3")
}
var snapshot=normal
let controller=MenuHeader(in:NSMenu()){snapshot}
let commands=QuickActions(console:{},stop:{},start:{},quit:{},selectRoute:{store.set($0.rawValue,forKey:"routeMode")})
precondition(controller.popover.hasFullSizeContent)
controller.attach(button,commands:commands)
func pauseUI(_ duration:Double=0.38){RunLoop.main.run(until:Date(timeIntervalSinceNow:duration))}
pauseUI()
button.performClick(nil)
pauseUI(0.55)
precondition(controller.popover.isShown)
func capture(_ name:String){
    controller.update()
    pauseUI()
    precondition(controller.state.value==snapshot)
    let window=controller.popover.contentViewController!.view.window!
    print(name,window.frame.size)
    guard window.windowNumber>0,window.frame.width<430,window.frame.height<580,CGPreflightScreenCaptureAccess() else{return}
    let p=Process()
    p.executableURL=URL(fileURLWithPath:"/usr/sbin/screencapture")
    p.arguments=["-x","-o","-l",String(window.windowNumber),"preview/"+name+".png"]
    try! p.run()
    p.waitUntilExit()
}
precondition(controller.state.visible)
if CommandLine.arguments.contains("--animate") {
    let w=controller.popover.contentViewController!.view.window!
    var finished=false
    Task { @MainActor in
        do {try await recordMenu(window:w,settings:store, state:controller.state)}
        catch {print(error);exit(1)}
        finished=true
    }
    while !finished {pauseUI(0.01)}
    controller.dismiss()
    pauseUI()
    exit(0)
}
if CommandLine.arguments.contains("--localize") {
    let suffix=Languages.shared.effective.rawValue
    capture("receive-menu-"+suffix)
    snapshot.sender=true;snapshot.local=normal.peer;snapshot.peer=normal.local
    capture("send-menu-"+suffix)
    controller.dismiss()
    pauseUI()
    exit(0)
}
capture("status")
snapshot.switching=true;capture("switching");snapshot.switching=false
snapshot.route="局域网"
capture("fallback")
commands.selectRoute(.lan)
capture("lan")
commands.selectRoute(.auto)
capture("auto")
commands.selectRoute(.direct)
snapshot=normal
snapshot.numbers=next
capture("status-wave")
snapshot.online=false;snapshot.canStop=false;snapshot.status="已断开";snapshot.message="点按“连接”即可重新接收麦克风音频。"
capture("status-offline")
snapshot=normal;snapshot.sender=true;snapshot.local=normal.peer;snapshot.peer="Studio MacBook Air";snapshot.status="正在共享";snapshot.device="EarPods 麦克风"
precondition(snapshot.display.title=="Studio MacBook Pro" && snapshot.display.role=="共享端")
precondition(snapshot.display.direction(true)=="共享给 Studio MacBook Air")
precondition(snapshot.display.hint.hasPrefix("本机（共享端）Studio MacBook Pro"))
print("Passed local device, role, direction, offline and tooltip checks")
capture("status-send")
controller.popover.contentViewController?.view.window?.appearance=NSAppearance(named:.aqua)
app.appearance=NSAppearance(named:.aqua)
snapshot=normal
capture("status-light")
button.performClick(nil)
pauseUI(0.65)
precondition(!controller.popover.isShown)
snapshot=MenuSnapshot()
button.performClick(nil)
pauseUI(0.5)
precondition(controller.popover.isShown && controller.state.value == snapshot)
controller.dismiss()
pauseUI(0.5)
precondition(!controller.popover.isShown)
snapshot=normal
button.performClick(nil)
pauseUI(0.45)
precondition(controller.state.visible)
controller.dismiss(animated:true)
precondition(!controller.state.visible)
if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
    _ = button.sendAction(button.action!,to:button.target)
    pauseUI(0.33)
    precondition(controller.popover.isShown && controller.state.visible)
}
controller.dismiss()
pauseUI(0.2)
precondition(!controller.popover.isShown)
print("Passed rapid close and reopen")
print("Passed popover open, live updates, offline, sender, light mode, close, reopen and unpaired state")
