import AppKit
import SwiftUI

struct DeviceDisplay {
    let sender:Bool
    let local:String
    let peer:String
    let code:String
    var role:String {sender ? L("共享端") : L("接收端")}
    var title:String {local.isEmpty ? L("这台 Mac") : local}
    func direction(_ online:Bool)->String {
        guard online else{return L("已配对 · ")+peer}
        return (sender ? L("共享给 ") : L("接收自 "))+peer
    }
    var hint:String {
        let other=sender ? L("接收端") : L("共享端")
        let here=String(format:L("本机（%@）%@"),role,title)
        let there=String(format:L("对方（%@）%@"),other,peer)
        return here+"\n"+there+(code.isEmpty ? "" : "\n"+L("配对编号 ")+code)
    }
}

// The audio callback remains at its original cadence. Text gets one stable
// snapshot per second, independent of the waveform and transport feedback.
struct Readings: Equatable {
    var latency: Int = 0
    var rtt: Int = 0
    var jitter: Int = 0
    var peak: Int = -90
    var hasSample = false
    var quality: String {
        guard hasSample && rtt > 0 else { return "检测中" }
        if rtt > 150 || jitter > 40 {return "较差"}
        return rtt > 70 || jitter > 15 ? "波动" : "良好"
    }
    var latencyText: String { hasSample ? "\(latency) ms" : "—" }
    var rttText: String { hasSample && rtt > 0 ? "\(rtt) ms" : "—" }
    var jitterText: String { hasSample && rtt > 0 ? "\(jitter) ms" : "—" }
    var peakText: String { hasSample ? "\(peak) dBFS" : "—" }
}

struct ReadingWindow {
    private var last: Double?
    private var peak = -90
    private var pending: Readings?
    mutating func collect(level: Int, latency: Int, rtt: Int, jitter: Int) {
        peak = max(peak,level)
        pending = Readings(latency:latency,rtt:rtt,jitter:jitter,peak:peak,hasSample:true)
    }
    mutating func take(at clock: Double) -> Readings? {
        guard let pending, last.map({clock-$0 >= 0.95}) ?? true else {return nil}
        last=clock
        peak = -90
        self.pending=nil
        return pending
    }
}

struct MenuSnapshot: Equatable {
    var paired = false
    var online = false
    var sender = false
    var canStop = true
    var status = "尚未配对"
    var local = ""
    var peer = ""
    var display:DeviceDisplay {DeviceDisplay(sender:sender,local:local,peer:peer,code:peerCode)}
    var peerCode = ""
    var device = ""
    var route = ""
    var message = "打开控制台，配对附近的 Mac。"
    var numbers = Readings()
    var drops = 0
    var blanks = 0
    var protection=""
    var switching=false
}

final class HeaderState: ObservableObject {
    @Published var value=MenuSnapshot()
    @Published var visible=false
}

struct QuickActions {
    var console: () -> Void
    var stop: () -> Void
    var start: () -> Void
    var quit: () -> Void
    var selectRoute:(Route)->Void
    var changeSpeech:(Bool)->Void = {_ in}
}

private struct MenuActionStyle: ButtonStyle {
    var prominent = false
    var footer = false
    @Environment(\.accessibilityReduceMotion) var still
    @State private var hovered=false

    func makeBody(configuration: Configuration) -> some View {
        let pressed=configuration.isPressed
        return configuration.label
            .font(.system(size:footer ? 12 : 13,weight:.medium))
            .foregroundStyle(prominent ? Color.white : Color.primary.opacity(footer && !hovered ? 0.78 : 1))
            .padding(.horizontal,footer ? 7 : 10)
            .frame(maxWidth:footer ? nil : .infinity,minHeight:footer ? 26 : 35)
            .background {
                if prominent {
                    Capsule().fill(LinearGradient(colors:[Color(red:0.35,green:0.29,blue:0.80),Color(red:0.16,green:0.36,blue:0.79)],startPoint:.leading,endPoint:.trailing))
                        .brightness(hovered ? 0.07 : 0)
                } else {
                    Capsule().fill(.primary.opacity(hovered ? 0.14 : footer ? 0 : 0.085))
                }
            }
            .contentShape(Capsule())
            .scaleEffect(still ? 1 : pressed ? 0.955 : hovered ? 1.018 : 1)
            .opacity(pressed ? 0.74 : 1)
            .animation(still ? nil : .easeOut(duration:0.14),value:hovered)
            .animation(still ? nil : .spring(duration:0.2,bounce:0.15),value:pressed)
            .onHover {hovered=$0}
    }
}

private struct Reveal: ViewModifier {
    let shown:Bool
    let delay:Double
    @Environment(\.accessibilityReduceMotion) var still
    func body(content:Content) -> some View {
        content
            .offset(y:shown || still ? 0 : -8)
            .opacity(shown || still ? 1 : 0)
            .animation(still ? nil : shown ? .easeOut(duration:0.20).delay(delay) : .easeIn(duration:0.11),value:shown)
    }
}

struct MenuSummary: View {
    @ObservedObject var state: HeaderState
    let commands: QuickActions
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceTransparency) var opaque
    @AppStorage("bufferMode") var buffer = BufferMode.balanced
    @Environment(\.accessibilityReduceMotion) private var still
    private var data:MenuSnapshot {state.value}
    private var dark:Bool {scheme == .dark}
    private var qualityColor:Color {
        switch data.numbers.quality {
        case "良好": return dark ? Color(red:0.38,green:0.92,blue:0.78) : Color(red:0,green:0.39,blue:0.30)
        case "波动": return dark ? .orange : Color(red:0.59,green:0.31,blue:0.02)
        case "较差": return dark ? .pink : Color(red:0.71,green:0.10,blue:0.18)
        default: return .secondary
        }
    }
    private var heading:some View {
        HStack(spacing:10) {
            Image(nsImage:NSApp.applicationIconImage)
                .resizable().frame(width:44,height:44).accessibilityHidden(true)
            VStack(alignment:.leading,spacing:4) {
                HStack(alignment:.firstTextBaseline,spacing:6) {
                    Text(data.paired ? data.display.title : "VoxLink").font(.system(size:17,weight:.semibold))
                        .lineLimit(1).minimumScaleFactor(0.82).truncationMode(.middle)
                    if data.paired {
                        Text(data.display.role).font(.system(size:11,weight:.medium))
                            .foregroundStyle(.secondary).fixedSize()
                    }
                }
                Text(data.paired ? data.display.direction(data.online) : L(data.status))
                    .contentTransition(.opacity).animation(still ? nil : .easeOut(duration:0.18),value:data.online)
                    .font(.system(size:12)).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.85).truncationMode(.middle)
            }.help(data.paired ? data.display.hint : "VoxLink")
            Spacer(minLength:1)
            if data.online {
                VStack(alignment:.trailing,spacing:4) {
                    HStack(spacing:5) {
                        Circle().frame(width:6,height:6)
                        Text(L("网络")+L(data.numbers.quality)).font(.system(size:12,weight:.medium))
                    }.foregroundStyle(qualityColor)
                    Text(L(data.route)).font(.system(size:12)).foregroundStyle(.secondary)
                }.fixedSize()
            } else if data.paired {
                Text(L(data.status)).font(.system(size:12)).foregroundStyle(.secondary).fixedSize()
            }
        }
    }

    private func reading(_ label:String,_ n:Int,_ unit:String,valid:Bool=true)->some View {
        VStack(spacing:5) {
            Text(label).font(.system(size:12)).foregroundStyle(.secondary)
            HStack(alignment:.firstTextBaseline,spacing:2) {
                Text(data.online && data.numbers.hasSample && valid ? String(n) : "—")
                    .font(.system(size:18,weight:.semibold,design:.rounded)).monospacedDigit()
                if data.online && data.numbers.hasSample && valid {
                    Text(unit).font(.system(size:11,weight:.medium)).foregroundStyle(.secondary)
                }
            }.lineLimit(1).minimumScaleFactor(0.74).frame(height:22)
        }.frame(maxWidth:.infinity).accessibilityElement(children:.combine)
    }

    private var readings:some View {
        HStack(spacing:0) {
            reading(L("估算延迟"),data.numbers.latency,"ms").help(L("音频路径估算，不含语音识别时间。"))
            reading(L("网络往返"),data.numbers.rtt,"ms",valid:data.numbers.rtt>0)
            reading(L("抖动"),data.numbers.jitter,"ms",valid:data.numbers.rtt>0)
            reading(L("音频峰值"),data.numbers.peak,"dBFS").help(L("最近一秒的音频峰值。"))
        }
        .padding(.vertical,13)
        .background(.primary.opacity(dark ? 0.067 : 0.042),in:RoundedRectangle(cornerRadius:16,style:.continuous))
    }

    private var detail:some View {
        HStack(spacing:6) {
            if data.sender {
                Image(systemName:"mic")
                InputPicker(sender:true,compact:true)
            } else {
                Label(data.device,systemImage:"speaker.wave.2").lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength:2)
            if data.sender {
                Label(data.online ? L("加密传输") : L("未传输"),systemImage:"lock").fixedSize()
            } else {
                Text(data.online ? String(format:L("丢弃 %d 帧  ·  补静音 %d 帧"),data.drops,data.blanks) : L("暂无音频"))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
            }
        }.font(.system(size:12)).foregroundStyle(.secondary).padding(.horizontal,5)
    }

    private var actions:some View {
        HStack(spacing:9) {
            if data.canStop {
                Button(action:commands.stop) {
                    Label(data.sender ? L("暂停共享") : L("断开连接"),systemImage:data.sender ? "pause.fill" : "stop.fill")
                }.buttonStyle(MenuActionStyle())
            }
            if !data.sender || !data.canStop {
                Button(action:commands.start) {
                    Label(data.sender ? L("恢复共享") : data.canStop ? L("重新连接") : L("连接"),
                          systemImage:data.canStop ? "arrow.clockwise" : "play.fill")
                }.buttonStyle(MenuActionStyle(prominent:true))
            }
        }
    }

    private var footer:some View {
        HStack {
            Button(action:commands.console) {
                Label(data.paired ? L("打开控制台") : L("开始配对"),systemImage:"slider.horizontal.3")
            }
            Spacer()
            Button(action:commands.quit) {
                Label(L("退出 VoxLink"),systemImage:"power")
            }
        }.buttonStyle(MenuActionStyle(footer:true))
    }

    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            heading.modifier(Reveal(shown:state.visible,delay:0))
            if data.paired {
                VStack(spacing:10) {
                    readings
                    detail
                }
                .transaction {tx in tx.animation=nil; tx.disablesAnimations=true}
                .modifier(Reveal(shown:state.visible,delay:0.035))
            }
            if !data.online {
                Text(L(data.message)).font(.system(size:12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal:false,vertical:true).padding(.horizontal,5)
            }
            if data.paired {
                VStack(spacing:12) {
                    if !data.sender {
                        HStack {
                            Label(L("输入麦克风"),systemImage:"mic").font(.system(size:13,weight:.semibold)).fixedSize()
                            Spacer(minLength:4)
                            InputPicker(sender:false,compact:true)
                        }.padding(.horizontal,4)
                        ConnectionSelector(compact:true,enabled:data.canStop,online:data.online,actual:data.route,switching:data.switching,select:commands.selectRoute)
                        VStack(spacing:7) {
                            HStack {
                                Text(L("音频缓冲")).font(.system(size:13,weight:.semibold))
                                Spacer()
                                Text(L("切换无需重连")).font(.system(size:12)).foregroundStyle(.secondary)
                            }.padding(.horizontal,4)
                            ModeStrip(selection:$buffer,compact:true)
                        }
                    }
                    SpeechOption(sender:data.sender,status:data.protection,change:commands.changeSpeech)
                    actions
                }.modifier(Reveal(shown:state.visible,delay:0.065))
            }
            VStack(spacing:7) {
                Divider()
                footer
            }.modifier(Reveal(shown:state.visible,delay:0.09))
        }
        .padding(.horizontal,16).padding(.top,16).padding(.bottom,10).frame(width:366)
        .background {
            ZStack {
                if opaque { Color(nsColor:.windowBackgroundColor) }
                else {
                    if !dark { Color.white.opacity(0.58) }
                    LinearGradient(colors:[Color.indigo.opacity(dark ? 0.17 : 0.085),Color.clear],
                        startPoint:.topLeading,endPoint:.bottomTrailing)
                }
            }.ignoresSafeArea()
        }
    }
}

final class MenuHeader: NSObject, NSPopoverDelegate {
    let state=HeaderState()
    let popover=NSPopover()
    let menu:NSMenu
    private var snapshot:()->MenuSnapshot
    private var anchor:NSStatusBarButton?
    private var commands:QuickActions?
    private var pendingClose:DispatchWorkItem?
    init(in menu:NSMenu,snapshot:@escaping ()->MenuSnapshot){
        self.menu=menu
        self.snapshot=snapshot
        super.init()
        // Keep controls within the safe area and tint the whole popover, including its arrow.
        popover.hasFullSizeContent = true
        popover.behavior = .transient
        popover.delegate=self
    }
    func attach(_ button:NSStatusBarButton,commands:QuickActions){
        self.commands=commands
        anchor=button
        button.target=self
        button.action=#selector(clicked(_:))
        button.sendAction(on:[.leftMouseUp,.rightMouseUp])
    }
    private func cancelClose(){
        pendingClose?.cancel()
        pendingClose=nil
    }
    func dismiss(animated:Bool=false){
        cancelClose()
        guard popover.isShown else{return}
        state.visible=false
        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let work=DispatchWorkItem { [weak self] in
                guard let self, !self.state.visible else {return}
                self.dismiss()
            }
            pendingClose=work
            DispatchQueue.main.asyncAfter(deadline:.now()+0.12,execute:work)
            return
        }
        popover.animates=false
        popover.close()
    }
    func popoverDidClose(_ notification:Notification){
        cancelClose()
        state.visible=false
        anchor?.highlight(false)
    }
    @objc private func clicked(_ sender:NSStatusBarButton){
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            dismiss()
            menu.popUp(positioning:nil,at:NSPoint(x:0,y:sender.bounds.minY),in:sender)
            return
        }
        if popover.isShown {
            if pendingClose != nil {cancelClose();state.visible=true}
            else {dismiss(animated:true)}
            return
        }
        guard let commands else{return}
        update(force:true)
        let host=NSHostingController(rootView:MenuSummary(state:state,commands:commands))
        host.sizingOptions=[.preferredContentSize]
        popover.contentViewController=host
        popover.contentSize=host.view.fittingSize
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.show(relativeTo:sender.bounds,of:sender,preferredEdge:.minY)
        sender.highlight(true)
        host.view.window?.makeKey()
        DispatchQueue.main.async { [weak self,weak host] in
            guard let self,let host,self.popover.contentViewController === host,
                  self.popover.isShown,self.pendingClose == nil else{return}
            self.state.visible=true
        }
    }
    func update(force:Bool=false){
        guard popover.isShown || force else{return}
        let next=snapshot()
        if state.value != next {state.value=next}
    }
}
