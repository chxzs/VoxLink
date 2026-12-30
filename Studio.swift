import SwiftUI
import AppKit

struct StudioCanvas: View {
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceTransparency) var opaque
    var dark: Bool { scheme == .dark }

    var body: some View {
        ZStack {
            if opaque {
                Color(nsColor: .windowBackgroundColor)
            } else {
                Rectangle().fill(.regularMaterial)
                LinearGradient(colors: dark
                    ? [Color(red:0.11,green:0.13,blue:0.23), Color(red:0.07,green:0.08,blue:0.13)]
                    : [Color(red:0.91,green:0.94,blue:1), Color(red:0.95,green:0.96,blue:0.98)],
                    startPoint:.top, endPoint:.bottom).opacity(0.91)
                RadialGradient(colors:[.indigo.opacity(dark ? 0.45 : 0.18),.clear],
                    center:UnitPoint(x:0.63,y:0.08),startRadius:4,endRadius:285)
                RadialGradient(colors:[.cyan.opacity(dark ? 0.23 : 0.15),.clear],
                    center:UnitPoint(x:0.96,y:0.22),startRadius:0,endRadius:180)
            }
        }.ignoresSafeArea()
    }
}

struct Surface: ViewModifier {
    @Environment(\.colorScheme) var scheme
    @Environment(\.colorSchemeContrast) var contrast
    @Environment(\.accessibilityReduceTransparency) var opaque
    func body(content:Content) -> some View {
        let shape=RoundedRectangle(cornerRadius:21, style:.continuous)
        content.background {
            shape.fill(opaque ? Color(nsColor:.controlBackgroundColor) :
                       Color.white.opacity(scheme == .dark ? 0.064 : 0.68))
                .overlay(shape.strokeBorder(.primary.opacity(contrast == .increased ? 0.36 : 0.07)))
        }
    }
}

struct StudioButton<Content: View>: View {
    var primary = false
    let action: () -> Void
    @ViewBuilder var label: () -> Content
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme
    private var button: some View {
        Button(action:action) {
            label().font(.system(size:13,weight:.medium)).foregroundStyle(primary ? Color.white : Color.primary)
                .padding(.horizontal,primary && !opaque ? 16 : 5).frame(minHeight:primary && !opaque ? 35 : 22).contentShape(Capsule())
        }.buttonBorderShape(.capsule).controlSize(.large)
    }

    var body: some View {
        if #available(macOS 26, *), !opaque {
            if primary {
                button.buttonStyle(.plain)
                  .background(Capsule().fill(Color(red:0.28,green:0.27,blue:0.77))
                    .glassEffect(.regular.tint(.indigo.opacity(0.55)).interactive(),in:.capsule))
                  .contentShape(Capsule())
            }
            else {button.buttonStyle(.glass)}
        } else {
            if primary { button.buttonStyle(.borderedProminent).tint(.indigo) }
            else { button.buttonStyle(.bordered) }
        }
    }
}

protocol StripOption: CaseIterable, Hashable {
    var title: String { get }
    var shortTitle: String { get }
    var symbol: String { get }
    var explanation: String { get }
    var stripID: String { get }
}

extension BufferMode: StripOption {
    var shortTitle: String { title }
    var explanation: String { description }
    var stripID: String { "buffer-" + rawValue }
    var symbol: String {
        switch self {
        case .low: return "bolt.fill"
        case .balanced: return "slider.horizontal.3"
        case .stable: return "shield.lefthalf.filled"
        }
    }
}

struct ModeStrip<Option: StripOption>: View {
    @Binding var selection: Option
    @Environment(\.accessibilityReduceMotion) var still
    @Environment(\.accessibilityReduceTransparency) var opaque
    @Environment(\.colorSchemeContrast) var contrast
    @Environment(\.colorScheme) var scheme
    var compact = false
    var onHoverChange: (Option?) -> Void = { _ in }
    @State private var hovering: Option?
    private let modes = Array(Option.allCases)
    private var index: Int {modes.firstIndex(of:selection) ?? 0}
    private var motion: Animation? {still ? nil : .spring(duration:0.34,bounce:0.13)}

    @ViewBuilder private var marker: some View {
        if #available(macOS 26,*), !opaque && contrast == .standard {
            Capsule().fill(LinearGradient(colors:[Color(red:0.37,green:0.29,blue:0.80),Color(red:0.14,green:0.38,blue:0.79)],startPoint:.topLeading,endPoint:.bottomTrailing))
                .glassEffect(.regular.tint(.indigo.opacity(0.52)).interactive(), in:.capsule)
        } else {
            Capsule().fill(Color(red:0.28,green:0.28,blue:0.78))
        }
    }

    var body: some View {
        HStack(spacing:0) {
            ForEach(modes,id:\.self) { item in
                let active = selection == item
                Button {
                    if !active {selection=item}
                } label: {
                    HStack(spacing:compact ? 5 : 7) {
                        Image(systemName:item.symbol).font(.system(size:compact ? 12 : 13,weight:.medium))
                            .scaleEffect(!still && active ? 1.08 : 1)
                        Text(L(item.shortTitle)).lineLimit(1).minimumScaleFactor(0.9).font(.system(size:compact ? 12 : 13,weight:.medium))
                    }
                    .frame(maxWidth:.infinity, minHeight:compact ? 32 : 35)
                    .foregroundStyle(active ? Color.white : Color.primary)
                    .background(Capsule().fill(.primary.opacity(hovering == item && !active ? 0.06 : 0)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside { hovering = item }
                    else if hovering == item { hovering = nil }
                }
                .accessibilityIdentifier(item.stripID)
                .help(L(item.explanation)).accessibilityLabel(L(item.title))
                .accessibilityHint(L(item.explanation))
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .background {
            GeometryReader { proxy in
                let step=proxy.size.width/CGFloat(modes.count)
                marker.frame(width:step,height:proxy.size.height)
                    .offset(x:step*CGFloat(index))
                    .animation(motion,value:index)
            }.allowsHitTesting(false)
        }
        .animation(still ? nil : .easeInOut(duration:0.18),value:selection)
        .padding(3).background(.primary.opacity(scheme == .dark ? 0.095 : 0.055),in:Capsule())
        .onChange(of:hovering) { _, option in onHoverChange(option) }
        .onMoveCommand { direction in
            if direction == .left && index > 0 { selection=modes[index-1] }
            if direction == .right && index+1 < modes.count { selection=modes[index+1] }
        }
    }
}

struct BufferSelector: View {
    @Binding var selection: BufferMode
    @Environment(\.accessibilityReduceMotion) var still
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(L("音频缓冲模式")).font(.system(size:14,weight:.semibold))
                Spacer()
                Text(String(format:L("最低目标 %d ms"),selection.minimum * 20))
                    .font(.system(size:12,weight:.medium)).monospacedDigit().foregroundStyle(.secondary)
                    .transaction {tx in tx.animation=nil;tx.disablesAnimations=true}
            }
            ModeStrip(selection:$selection)
            Text(L(selection.description))
                .font(.system(size:12)).foregroundStyle(.secondary)
                .frame(maxWidth:.infinity,alignment:.leading).lineLimit(1).minimumScaleFactor(0.8)
                .contentTransition(still ? .identity : .opacity)
                .animation(still ? nil : .easeInOut(duration:0.22), value:selection)
        }
        .padding(.horizontal,17).padding(.vertical,14)
        .modifier(Surface())
    }
}

struct PairingValue:View {
    let value:String
    let isCode:Bool
    var board:NSPasteboard = .general
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var feedback:String=""
    @State private var lastCopy=0
    static func copy(_ string:String,to board:NSPasteboard)->Bool {
        guard !string.isEmpty else{return false}
        board.clearContents()
        return board.setString(string,forType:.string)
    }
    private func copyValue(){
        let success=Self.copy(value,to:board)
        feedback=success ? L("已复制") : L("复制失败")
        lastCopy+=1
        let thisCopy=lastCopy
        DispatchQueue.main.asyncAfter(deadline:.now()+1.6){
            if thisCopy==lastCopy {feedback=""}
        }
    }
    var body:some View {
        HStack(spacing:16) {
            Text(value)
                .font(.system(size:isCode ? 33 : 23,weight:.semibold,design:.monospaced))
                .tracking(isCode ? 4 : 0)
                .textSelection(.enabled)
                .accessibilityLabel(isCode ? value.map(String.init).joined(separator:" ") : value)
            Divider().frame(height:25)
            Button(action:copyValue){
                Label(feedback.isEmpty ? L("复制") : feedback,systemImage:feedback==L("已复制") ? "checkmark" : "doc.on.doc")
                    .font(.system(size:13,weight:.medium))
                    .foregroundStyle(feedback==L("已复制") ? Color.green : Color.primary)
                    .frame(width:82,height:34)
                    .contentShape(Rectangle())
                    .contentTransition(.opacity)
            }
            .buttonStyle(.plain)
            .animation(still ? nil : .easeOut(duration:0.14),value:feedback)
            .accessibilityIdentifier(isCode ? "copy-code":"copy-device")
            .accessibilityLabel(isCode ? L("复制配对码") : L("复制设备编号"))
            .help(isCode ? L("复制六位配对码") : L("复制完整设备编号"))
        }
        .padding(.leading,23).padding(.trailing,9).frame(height:65)
        .modifier(Surface())
    }
}

struct SetupView: View {
    @ObservedObject var flow = pairing
    @Environment(\.accessibilityReduceMotion) private var still
    var board:NSPasteboard = .general
    private var title:String {
        if !flow.code.isEmpty {return L("核对配对码")}
        if !flow.offer.isEmpty {return L("共享麦克风")}
        if flow.busy {return flow.choices.isEmpty ? L("正在查找附近的 Mac") : L("选择共享设备")}
        return L("配对附近的 Mac")
    }
    var body: some View {
        VStack(spacing:15) {
            Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:58,height:58)
            Text(title).font(.title2.bold())
            if !flow.busy {
                Text(L(flow.status)).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    .fixedSize(horizontal:false,vertical:true)
            }
            if !flow.busy {
                HStack(spacing:12) {
                    StudioButton(primary:true,action:{flow.begin(sender:true)}) { Label(L("共享麦克风"),systemImage:"mic.fill") }
                    StudioButton(action:{flow.begin(sender:false)}) { Label(L("接收音频"),systemImage:"waveform") }
                }
            } else {
                if !flow.code.isEmpty {
                    PairingValue(value:flow.code,isCode:true,board:board).id(flow.code)
                    StudioButton(primary:true,action:flow.accept) {
                        Text(flow.approved ? L("等待对方确认") : L("两边一致，确认配对"))
                    }.disabled(flow.approved)
                } else if !flow.offer.isEmpty {
                    PairingValue(value:flow.offer,isCode:false,board:board).id(flow.offer)
                } else if !flow.choices.isEmpty {
                    ScrollView {
                        VStack(spacing:8) { ForEach(flow.choices,id:\.self) { label in
                            StudioButton(action:{flow.select(label)}) { Label(label,systemImage:"laptopcomputer") }
                        }}
                    }.frame(height:104)
                } else {
                    ProgressView().controlSize(.small)

                }
                Button(L("取消配对")) {flow.stop()}.buttonStyle(.link)
            }
            if flow.busy || !flow.notice.isEmpty {
                VStack(spacing:5) {
                    if flow.busy { Text(L(flow.status)).font(.system(size:13)) }
                    if !flow.notice.isEmpty { Text(L(flow.notice)).font(.system(size:12,weight:.medium)) }
                    if flow.busy { Text(L("配对请求 2 分钟内有效，双方确认后开始共享。")).font(.system(size:12)) }
                }.multilineTextAlignment(.center).foregroundStyle(.secondary)
                    .fixedSize(horizontal:false,vertical:true)
            }
        }
        .padding(24).frame(width:540,height:420).background(StudioCanvas())
        .overlay(alignment:.topTrailing){LanguagePicker().foregroundStyle(.secondary).padding(18)}
        .animation(still ? nil : .easeInOut(duration:0.24),value:flow.busy)
        .animation(still ? nil : .easeInOut(duration:0.24),value:flow.code.isEmpty)
    }
}

struct StudioSwitch: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let active = configuration.isOn
        return Button {
            configuration.isOn.toggle()
        } label: {
            ZStack {
                Capsule().fill(active ? Color(red:0.18,green:0.42,blue:0.94) : Color.secondary.opacity(0.32))
                Capsule().strokeBorder(.primary.opacity(contrast == .increased ? 0.52 : 0.08))
                if #available(macOS 26,*), !opaque {
                    Circle().fill(.white.opacity(0.94)).frame(width:19,height:19)
                        .glassEffect(.regular.interactive(),in:.circle)
                        .offset(x:active ? 8 : -8)
                } else {
                    Circle().fill(.white).frame(width:19,height:19)
                        .offset(x:active ? 8 : -8)
                }
            }
            .frame(width:39,height:23)
            .animation(still ? nil : .spring(duration:0.24,bounce:0.10),value:active)
            .frame(width:43,height:34).contentShape(Rectangle())
        }.buttonStyle(.plain)
         .opacity(enabled ? 1 : 0.5)
         .accessibilityRepresentation {
             Toggle(isOn:configuration.$isOn) {configuration.label}.toggleStyle(.switch)
         }
    }
}

extension Route: StripOption {
    var symbol: String { icon }
    var stripID: String { "route-" + rawValue }
    var shortTitle:String {self == .direct ? L("优先直连") : title}
    var icon:String {
        switch self {
        case .auto: return "arrow.triangle.branch"
        case .direct: return "antenna.radiowaves.left.and.right"
        case .lan: return "network"
        }
    }
    var explanation:String {
        switch self {
        case .auto: return L("连接时比较延迟和波动，自动选择直连或局域网。")
        case .direct: return L("两台 Mac 优先用 Wi-Fi 直连，不可用时走局域网。")
        case .lan: return L("只使用同一局域网，两台 Mac 不建立 Wi-Fi 直连。")
        }
    }
}

struct ConnectionSelector:View {
    @AppStorage("routeMode") private var selected = Route.auto
    @AppStorage("speechFirst") private var protect=false
    @AppStorage("autoRetry") private var retry=true
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.colorScheme) private var scheme
    @State private var hover:Route?
    var compact = false
    let enabled:Bool
    let online:Bool
    let actual:String
    let switching:Bool
    let select:(Route)->Void
    private var dark:Bool {scheme == .dark}
    private var busy:Bool {enabled && (switching || !online)}
    private var fallback:Bool {online && !switching && selected == .direct && actual == "局域网"}
    private var status:String {
        if !enabled {return L("已断开")}
        if switching {return L("正在探测")}
        if !online {return L("正在连接")}
        return L("当前 · ")+L(actual)
    }
    private var tint:Color {
        if fallback {return dark ? .orange : Color(red:0.60,green:0.30,blue:0.02)}
        return .secondary
    }
    private var caption:String {
        if switching {return String(format:L("正在测试可用路径，当前仍通过 %@ 传输"),L(actual))}
        if let hover,hover != selected {return hover.explanation}
        if !enabled {return L("偏好已保存，下次连接时生效")}
        if !online {return String(format:L("正在按「%@」连接配对的 Mac…"),L(selected.shortTitle))}
        if fallback {return L("未能直连，已使用局域网。点「重新连接」可重试")}
        if !protect || !retry {return L("切换会重新连接。")+(selected == .lan ? L("仅使用同一局域网") : selected == .auto ? L("根据延迟和波动选择路径") : L("直连不可用时走局域网"))}
        switch selected {
        case .auto:return L("连接时比较延迟和波动，选择更稳定的路径")
        case .direct:return L("两台 Mac 优先直连，不可用时切到局域网")
        case .lan:return L("只通过同一局域网传输，不尝试点对点直连")
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:7) {
            HStack {
                Text(L("连接偏好")).font(.system(size:13,weight:.semibold))
                Spacer()
                HStack(spacing:5) {
                    if busy && !still {ProgressView().controlSize(.mini).frame(width:12,height:12)}
                    else {Image(systemName:!enabled ? "pause.circle" : busy ? "clock" : fallback ? "exclamationmark.circle" : actual == "Wi-Fi 直连" ? "antenna.radiowaves.left.and.right" : "network")}
                    Text(status).contentTransition(.opacity)
                }.font(.system(size:12,weight:.medium)).foregroundStyle(tint)
                 .animation(still ? nil : .easeInOut(duration:0.18),value:status)
            }.padding(.horizontal,4).frame(height:17)
            // Route changes must go through the transport controller before preferences change.
            ModeStrip(selection:Binding(get:{ selected }, set:select), compact:compact,
                      onHoverChange:{ hover = $0 })
            Text(caption).font(.system(size:12)).foregroundStyle(fallback && hover==nil ? tint : Color.secondary)
                .lineLimit(1).minimumScaleFactor(0.82).padding(.horizontal,4).frame(height:16)
                .contentTransition(.opacity)
                .animation(still ? nil : .easeInOut(duration:0.16),value:caption)
        }
    }
}

struct SpeechOption:View {
    @AppStorage("speechFirst") private var active=false
    let sender:Bool
    let status:String
    let change:(Bool)->Void
    var inConsole=false
    private var title:String {sender ? L("断线保护") : L("语音完整优先")}
    private var detail:String {
        status.isEmpty ? (sender ? L("由接收端选择，暂停共享即清空") :
            (active ? L("断线后继续采集，最多缓存 60 秒") : L("实时优先，断线不补发"))) : status
    }
    @ViewBuilder private var control:some View {
        if !sender {
            Toggle(title,isOn:Binding(get:{active},set:change))
                .labelsHidden().toggleStyle(StudioSwitch()).fixedSize()
                .accessibilityIdentifier("speech-first")
                .help(L("切换会重新连接。断网后 Pro 最多继续采集 60 秒，仅存于内存。恢复后会补播，声音可能延后。"))
        }
    }
    var body:some View {
        if inConsole {
            settingRow("checkmark.shield",title,detail:detail) { control }
        } else {
            HStack(spacing:8) {
                VStack(alignment:.leading,spacing:3) {
                    Text(title).font(.system(size:13,weight:.semibold))
                    Text(detail).font(.system(size:12)).foregroundStyle(.secondary).monospacedDigit()
                        .lineLimit(2).fixedSize(horizontal:false,vertical:true)
                        .transaction {tx in tx.animation=nil;tx.disablesAnimations=true}
                }
                Spacer(minLength:0)
                if sender {SettingSymbol(name:"checkmark.shield")}
                control
            }.padding(.horizontal,4)
        }
    }
}

struct SettingSymbol:View {
    let name:String
    var body:some View {
        Image(systemName:name).resizable().scaledToFit()
            .fontWeight(.regular).frame(width:16,height:16)
            .frame(width:20,height:20).foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }
}

func settingRow<C:View>(_ symbol:String,_ title:String,detail:String?=nil,
                        @ViewBuilder controls:()->C) -> some View {
    HStack(spacing:10) {
        SettingSymbol(name:symbol)
        VStack(alignment:.leading,spacing:3) {
            Text(title).font(.system(size:14)).fixedSize()
            if let detail {
                Text(detail).font(.system(size:12)).foregroundStyle(.secondary).monospacedDigit()
                    .lineLimit(2).fixedSize(horizontal:false,vertical:true)
                    .transaction {tx in tx.animation=nil;tx.disablesAnimations=true}
            }
        }
        Spacer(minLength:5)
        controls()
    }.frame(minHeight:detail == nil ? 44 : 52)
}
