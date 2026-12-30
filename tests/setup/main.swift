import AppKit
import SwiftUI
if CommandLine.arguments.count==4 && CommandLine.arguments[1]=="press" {
    guard AXIsProcessTrusted(),let pid=Int32(CommandLine.arguments[2]),pid==getppid() else {exit(2)}
    let root=AXUIElementCreateApplication(pid)
    func attr(_ n:AXUIElement,_ key:String)->AnyObject?{
        var v:CFTypeRef?
        AXUIElementCopyAttributeValue(n,key as CFString,&v)
        return v
    }
    func press(_ element:AXUIElement,_ depth:Int)->Bool {
        guard depth<14 else{return false}
        if attr(element,"AXIdentifier") as? String==CommandLine.arguments[3] {
            return AXUIElementPerformAction(element,kAXPressAction as CFString)==AXError.success
        }
        for c in attr(element,"AXChildren") as? [AXUIElement] ?? [] {
            if press(c,depth+1){return true}
        }
        return false
    }
    for w in attr(root,"AXWindows") as? [AXUIElement] ?? [] {
        if press(w,0){exit(0)}
    }
    exit(3)
}
let app=NSApplication.shared
app.setActivationPolicy(.accessory)
app.appearance=NSAppearance(named:.darkAqua)
app.applicationIconImage=NSImage(contentsOfFile:"build/VoxLink.iconset/icon_128x128.png")!
let board=NSPasteboard.withUniqueName()
defer{board.releaseGlobally()}
let view=NSHostingController(rootView:SetupView(board:board))
view.safeAreaRegions=[]
let w=NSWindow(contentViewController:view)
w.styleMask=[.borderless]
w.center()
app.finishLaunching()
w.orderFrontRegardless()
func pause(_ t:Double){RunLoop.main.run(until:Date(timeIntervalSinceNow:t))}
func capture(_ name:String){
    guard w.windowNumber>0,CGPreflightScreenCaptureAccess() else{return}
    let p=Process()
    p.executableURL=URL(fileURLWithPath:"/usr/sbin/screencapture")
    p.arguments=["-x","-o","-l",String(w.windowNumber),"preview/"+name+".png"]
    try! p.run();p.waitUntilExit()
}
func click(_ id:String,_ expected:String){
    board.clearContents()
    let p=Process()
    p.executableURL=URL(fileURLWithPath:CommandLine.arguments[0])
    p.arguments=["press",String(getpid()),id]
    try! p.run()
    while p.isRunning {pause(0.02)}
    pause(0.25)
    guard p.terminationStatus==0,board.string(forType:.string)==expected else{print("failed",id,p.terminationStatus);exit(1)}
    print("PASS",id,"private clipboard exact string")
}
pairing.busy=true
pairing.offer=PairFlow.displayOffer("ProMic-012ABC")
precondition(pairing.offer=="VoxLink-012ABC")
pairing.status="在另一台 Mac 上点「接收音频」，选择下方设备编号。"
pause(0.7)
capture("device")
click("copy-device",pairing.offer)
pairing.offer=""
pairing.code="012034"
pairing.status="核对两台 Mac 的六位数。不同或不认识对方，请取消。"
pause(0.6)
capture("code")
click("copy-code",pairing.code)
capture("copied")
pairing.stop("双方已解除配对。可重新选择共享或接收。")
pause(0.6)
capture("unpaired")
w.orderOut(nil)
