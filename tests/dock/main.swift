import AppKit
import SwiftUI

// Isolated application with no launch agent, transport or microphone access.
let app=NSApplication.shared
app.setActivationPolicy(.accessory)
let sending=CommandLine.arguments.contains("send")
func peerLabel(_ sender:Bool)->String { sender ? "MacBook Air":"MacBook Pro" }
final class Controls:NSObject,NSApplicationDelegate {
    func selectRoute(_ choice:Route) {}
    func changeSpeech(_ value:Bool) {}
    func disconnect(){fatalError("Closing must not disconnect")}
    func forget(){fatalError("Unexpected unpair")}
    func reconnect(){fatalError("Unexpected reconnect")}
}
let actions=Controls()
app.delegate=actions
let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
item.button?.image=NSImage(systemSymbolName:"waveform",accessibilityDescription:"VoxLink Dock Test")
item.button?.target=actions
item.button?.action=#selector(Controls.showConsole)
dashboard.isPaired=true
dashboard.online=true
dashboard.route="Wi-Fi 直连"
dashboard.mic="EarPods"
microphones.list=MicList(choices:[MicChoice(id:"1",name:"EarPods")],systemID:"1")
func check(_ value:Bool,_ what:String){
    if !value {print("FAIL",what,"policy",app.activationPolicy().rawValue,"active",app.isActive,"visible",consoleWindow?.isVisible as Any);exit(1)}
    print("PASS",what);fflush(stdout)
}
func later(_ seconds:Double=0.5,_ step:@escaping()->Void){
    DispatchQueue.main.asyncAfter(deadline:.now()+seconds,execute:step)
}
func isShown()->Bool{
    app.activationPolicy() == .regular && consoleWindow?.isVisible==true && consoleWindow?.isMiniaturized==false
}
func hidden()->Bool{
    app.activationPolicy() == .accessory && consoleWindow?.isVisible==false && item.isVisible && dashboard.online
}
// A synthetic Dock reopen does not bring this test process to the front.
// Wait for the test window to actually receive focus before sending a key.
func whenFocused(_ window:NSWindow, attempts:Int=30, _ action:@escaping()->Void) {
    if app.isActive && window.isKeyWindow {action();return}
    guard attempts>0 else{check(false,"test window activation");return}
    app.activate(ignoringOtherApps:true)
    window.makeKeyAndOrderFront(nil)
    later(0.1){whenFocused(window,attempts:attempts-1,action)}
}
func testOpen(){
    check(app.activationPolicy() == .accessory && consoleWindow==nil,"menu bar at startup")
    item.button?.performClick(nil)
    later(0.85){
        check(isShown(),"open with Dock")
        let w=consoleWindow!
        let key=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,characters:"w",charactersIgnoringModifiers:"w",isARepeat:false,keyCode:13)!
        app.sendEvent(key)
        later(0.7) {
            check(hidden(),"Command-W closes window only")
            item.button?.performClick(nil)
            later(0.7) {
                check(isShown() && consoleWindow===w,"reopen same console")
                w.miniaturize(nil)
                later(0.7) {
                    check(w.isMiniaturized && app.activationPolicy() == .regular,"minimize keeps Dock")
                    _=actions.applicationShouldHandleReopen(app,hasVisibleWindows:false)
                    later(0.7) {
                        check(isShown(),"Dock restores minimized window")
                        whenFocused(w) {
                        app.sendEvent(key)
                        check(!w.isVisible,"Command-W also closes after restoring")
                        actions.showConsole()
                        later {
                            check(isShown(),"rapid close and reopen")
                            w.standardWindowButton(.closeButton)?.performClick(nil)
                            later(0.8) {
                                check(hidden(),"red close keeps status item")
                                print("PASS process stayed alive",getpid())
                                exit(0)
                            }
                        }
                        }
                    }
                }
            }
        }
    }
}
later(0.5,testOpen)
app.run()
