import AppKit
import CryptoKit
let app=NSApplication.shared
app.setActivationPolicy(.accessory)
let config = VoxLinkConfiguration.current
let prefs = UserDefaults.standard
do {
    try config.migrateStorage()
    config.migratePreferences(from: prefs.persistentDomain(forName: "local.ecoaudio.promic") ?? [:], into: prefs)
} catch {
    let alert = NSAlert()
    alert.messageText = L("无法迁移配对数据。请保留原目录，检查文件权限后重新打开 VoxLink。")
    alert.runModal()
    exit(0)
}
let dir = config.directory
let pairURL = dir.appendingPathComponent("pair")
let marker = dir.appendingPathComponent("sender")
var paired = (try? Data(contentsOf:pairURL).count) == 32
var sending=FileManager.default.fileExists(atPath:dir.appendingPathComponent("sender").path)
do {
    try config.migrateLoginItems(app: Bundle.main.bundleURL)
} catch {
    let alert = NSAlert()
    alert.messageText = L("无法迁移登录项。请在系统设置中检查登录时启动。")
    alert.runModal()
}
prefs.register(defaults:["autoRetry":true,"switchInput":true,"delay":2])
prefs.set(BufferMode.load(prefs).rawValue,forKey:"bufferMode")
var speechFirst:Bool {prefs.bool(forKey:"speechFirst")}
var backlog=0,expired=0
var lastAuto=true
var lost=false
var lastDirect=false, fallback=false, failedAttempts=0
var routeMode:Route { Route(rawValue:prefs.string(forKey:"routeMode") ?? "") ?? .auto }
func peerLabel(_ sender:Bool)->String {
    if !dashboard.peerName.isEmpty {return dashboard.peerName}
    return L("已配对的 Mac")
}
var management:PairControl?
var nextNameCheck=Date.distantPast
func startManagement(){
    guard paired, let bytes=try? Data(contentsOf:pairURL),bytes.count==32 else{return}
    management?.stop()
    let key=SymmetricKey(data:bytes)
    let link=PairControl(key:key,sender:sending,remove:{actions.removeLocalPair()})
    let identity=streamID(key)
    dashboard.peerCode=String(identity.suffix(6)).uppercased()
    let cache=prefs.dictionary(forKey:"pairedComputer") as? [String:String]
    dashboard.peerName=cache?["id"] == identity ? (ComputerLabel.clean(cache?["name"]) ?? "") : ""
    prefs.removeObject(forKey:"peerLabel")
    dashboard.localName=ComputerLabel.local() ?? ""
    link.localName={
        let name=ComputerLabel.local()
        if let name,dashboard.localName != name {dashboard.localName=name}
        return name
    }
    link.onPeerName={ [weak link] name in
        guard let link,management === link,paired,dashboard.peerName != name else{return}
        dashboard.peerName=name
        prefs.set(["id":identity,"name":name],forKey:"pairedComputer")
        refresh()
        header.update()
    }
    link.onPeerRemoval={ [weak link] in
        guard management === link else{return}
        management=nil
        actions.returnToPairing("对方已解除配对，本机也已解除。")
    }
    link.onFailure={ [weak link] in
        if management === link && paired {dashboard.error="无法接收解除配对请求，请检查本地网络权限。"}
    }
    microphones.reset()
    if sending {
        link.onInput={ [weak link] id, done in
            guard let link,management === link,paired,sending else{return}
            chooseInput(id,done:done)
        }
        microphones.request={ id,done in chooseInput(id){done($0)} }
    } else {
        microphones.request={ [weak link] id,done in
            guard let link,management === link,paired,!sending else{done(nil);return}
            link.input(id,done:done)
        }
    }
    management=link
    link.start()
    nextNameCheck=Date().addingTimeInterval(1)
}
func startPaired(){
    guard paired else{return}
    startManagement()
    if sending {
        do { try serve() } catch {dashboard.error="无法打开共享服务，请检查配对与端口。";actions.showConsole()}
    }
    tick()
}
func installPair(_ key:SymmetricKey,_ sender:Bool) throws {
    guard !paired,!FileManager.default.fileExists(atPath:pairURL.path) else {throw CocoaError(.fileWriteFileExists)}
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:dir.path)
    if sender {try Data().write(to:marker,options:.atomic)}
    else if FileManager.default.fileExists(atPath:marker.path){try FileManager.default.removeItem(at:marker)}
    try key.withUnsafeBytes{try Data($0).write(to:pairURL,options:.withoutOverwriting)}
    do {try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:pairURL.path)}
    catch {try? FileManager.default.removeItem(at:pairURL);throw error}
    prefs.removeObject(forKey:"pairedComputer")
    pairing.notice=""
    sending=sender;paired=true;enabled=true;retry = .distantPast
    dashboard.isPaired=true
    dashboard.error=""
    startPaired()
}

let bar=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
let menu=NSMenu()
menu.autoenablesItems=false
let header=MenuHeader(in:menu) {
    guard paired else {return MenuSnapshot()}
    let status=dashboard.online ? (sending ? L("正在共享") : L("正在接收")) :
        (dashboard.canStop ? (sending ? L("等待连接") : L("正在连接")) : dashboard.title)
    var hint=dashboard.subtitle
    if !dashboard.error.isEmpty {hint=dashboard.error}
    else if sending {hint=dashboard.canStop ? L("等待已配对的接收端连接。") : L("点击恢复共享即可重新使用麦克风。")}
    if sending && !dashboard.online && speech != nil {hint=L("正在本机缓存，暂停共享可立即停止并清空。")}
    return MenuSnapshot(paired:true,online:dashboard.online,sender:sending,canStop:dashboard.canStop,
        status:status,local:dashboard.localName,peer:peerLabel(sending),peerCode:dashboard.peerCode,device:sending ? dashboard.mic : "BlackHole 2ch",
        route:dashboard.route,message:hint,numbers:dashboard.readings,drops:discarded,blanks:gaps,protection:dashboard.protection,switching:dashboard.switching)
}
var gaps=0,discarded=0,depth=0,logAt=0.0
func logStats(_ force:Bool=false){
 guard !sending && (force || now()-logAt>=30) else{return}
 logAt=now()
 NSLog("VoxLink output: depth=%d dropped=%d empty=%d link=%@ estimate=%d rtt=%d jitter=%d",depth,discarded,gaps,dashboard.route,dashboard.latency,dashboard.rtt,dashboard.jitter)
}
var worker:Process?
var control:FileHandle?
var lastBufferMode:BufferMode?
func syncBufferMode(){
 guard let worker, worker.isRunning, let control else { return }
 let auto=prefs.bool(forKey:"autoRetry")
 if auto != lastAuto {
  do {try control.write(contentsOf:Data([auto ? 31:30]));lastAuto=auto}
  catch {NSLog("VoxLink: retry setting unavailable")}
 }
 let desired=BufferMode.load(prefs)
 guard desired != lastBufferMode else { return }
 do {
  try control.write(contentsOf:Data([desired.command]))
  lastBufferMode=desired
 } catch {
  NSLog("VoxLink: failed to update buffer mode")
 }
}
var enabled=true, quitting=false
var retry=Date.distantPast,beat=Date.distantPast
var rate=""
class Controls:NSObject,NSApplicationDelegate {
 func changeSpeech(_ enabledValue:Bool){
  guard paired,!sending,enabledValue != speechFirst else{return}
  prefs.set(enabledValue,forKey:"speechFirst")
  if enabledValue {prefs.set(true,forKey:"autoRetry")}
  if enabled {reconnect()} else {refresh()}
 }
 func selectRoute(_ choice:Route) {
  guard paired,!sending,choice != routeMode else{return}
  prefs.set(choice.rawValue,forKey:"routeMode")
  guard enabled else {refresh();return}
  if speechFirst, prefs.bool(forKey:"autoRetry"),dashboard.online,let control {
   do {
    try control.write(contentsOf:Data([choice.command]))
    dashboard.switching=true
    header.update()
    refreshBufferMenu()
    return
   } catch {NSLog("VoxLink: reconnecting for path switch")}
  }
  reconnect()
 }
 @objc func chooseRouteItem(_ item:NSMenuItem) {
  guard let raw=item.representedObject as? String, let choice=Route(rawValue:raw) else{return}
  selectRoute(choice)
 }
 @objc func chooseBuffer(_ item:NSMenuItem) {
  guard paired,!sending,let raw=item.representedObject as? String,let mode=BufferMode(rawValue:raw) else {return}
  prefs.set(mode.rawValue,forKey:"bufferMode")
  syncBufferMode()
  refreshBufferMenu()
 }
 func removeLocalPair()->Bool {
  guard paired else{return false}
  disconnect()
  do {try FileManager.default.removeItem(at:pairURL)}
  catch {dashboard.error="未能删除本机配对信息，请重试。";return false}
  try? FileManager.default.removeItem(at:dir.appendingPathComponent("legacyPeer"))
  prefs.removeObject(forKey:"peerLabel")
  prefs.removeObject(forKey:"pairedComputer")
  dashboard.peerName="";dashboard.peerCode=""
  listener?.cancel();listener=nil;streamKey=nil
  microphones.reset()
  paired=false;fallback=false;lastDirect=false;failedAttempts=0
  dashboard.resetNumbers();dashboard.error="";dashboard.protection=""
  dashboard.switching=false;dashboard.online=false
  pairing.stop("本机已解除配对，可以重新配对。")
  dashboard.isPaired=false
  header.dismiss()
  refresh()
  return true
 }
 func returnToPairing(_ message:String){
  pairing.notice=""
  pairing.stop(message)
  if !quitting {showConsole()}
 }
 @objc func forget(){
  guard paired else{return}
  let original=management
  let alert=NSAlert()
  alert.messageText=String(format:L("解除与%@的配对？"),peerLabel(sending))
  alert.informativeText=L("这会停止共享并清空本机音频缓存。将同时通知对方解除配对。如果对方离线，需要在另一台 Mac 上单独解除。")
  alert.addButton(withTitle:L("取消"))
  alert.addButton(withTitle:L("解除配对")).hasDestructiveAction=true
  guard alert.runModal() == .alertSecondButtonReturn,paired,original === management else{return}
  let uncertain="对方未确认。如仍显示已配对，请在另一台 Mac 上解除。"
  guard let link=management else {
   if removeLocalPair(){returnToPairing(uncertain)}
   return
  }
  link.forget{ [weak link] result in
   guard let link,management === link else{return}
   if result == .localFailure {self.showConsole();return}
   management=nil
   // A late acknowledgement must not cancel a new pairing attempt.
   guard !paired else{return}
   switch result {
   case .both:pairing.notice="对方已确认解除配对。"
   case .remoteFailure:pairing.notice="对方无法删除记录，请在另一台 Mac 上重试。"
   case .localOnly:pairing.notice=uncertain
   case .localFailure:break
   }
  }
  if !paired {
   pairing.notice="正在后台通知对方，可直接开始新配对。"
   showConsole()
  }
 }
 @objc func disconnect(){
  if sending {pauseSharing()}
  lost=false;enabled=false;beat = .distantPast
  if let p=worker,p.isRunning {p.terminate()}
  refresh()
 }
 @objc func reconnect(){
  guard paired else {showConsole();return};fallback=false;failedAttempts=0
  lost=false;enabled=true;retry = .distantPast;beat = .distantPast
  if let p=worker,p.isRunning {p.terminate()}
  tick()
 }
 func applicationWillTerminate(_ notification:Notification){
  quitting=true
  management?.stop()
  if sending {pauseSharing()}
  if let p=worker,p.isRunning {p.terminate();p.waitUntilExit()}
 }
}
let actions=Controls()
app.delegate=actions
func symbol(_ name:String)->NSImage? {
 let image=NSImage(systemSymbolName:name,accessibilityDescription:nil)
 image?.isTemplate=true
 return image
}
let openConsole=menu.addItem(withTitle:L("打开控制台…"),action:#selector(Controls.showConsole),keyEquivalent:",")
openConsole.target=actions
openConsole.image=symbol("slider.horizontal.3")
let routeDivider=NSMenuItem.separator()
menu.addItem(routeDivider)
let routeHeading=NSMenuItem.sectionHeader(title:L("连接方式"))
menu.addItem(routeHeading)
let routeItems=Route.allCases.map { choice -> NSMenuItem in
 let item=menu.addItem(withTitle:L(choice.title),action:#selector(Controls.chooseRouteItem(_:)),keyEquivalent:"")
 item.representedObject=choice.rawValue
 item.image=symbol(choice.icon)
 item.toolTip=choice.explanation
 item.target=actions
 return item
}
let modeDivider=NSMenuItem.separator()
menu.addItem(modeDivider)
let bufferHeading=NSMenuItem.sectionHeader(title:L("音频缓冲"))
menu.addItem(bufferHeading)
let modeItems = BufferMode.allCases.map { mode -> NSMenuItem in
 let item=menu.addItem(withTitle:L(mode.title),action:#selector(Controls.chooseBuffer(_:)),keyEquivalent:"")
 item.representedObject=mode.rawValue
 item.image=symbol(mode.symbol)
 item.toolTip=L(mode.description)
 item.target=actions
 return item
}
func refreshBufferMenu(){
 let hidden = sending || !paired
 if modeDivider.isHidden != hidden {
  for item in [routeDivider,routeHeading,modeDivider,bufferHeading]+modeItems+routeItems {item.isHidden=hidden}
 }
 guard !hidden else{return}
 let selected=routeMode.rawValue
 for item in routeItems {
  let checked:NSControl.StateValue = (item.representedObject as? String) == selected ? .on : .off
  if item.state != checked {item.state=checked}
 }
 let current=BufferMode.load(prefs).rawValue
 for item in modeItems {
  let checked:NSControl.StateValue = (item.representedObject as? String) == current ? .on : .off
  if item.state != checked {item.state=checked}
 }
}
var lastStatusIcon=""
menu.addItem(.separator())
let stop=menu.addItem(withTitle:sending ? L("暂停共享"):L("断开连接"),action:#selector(Controls.disconnect),keyEquivalent:"")
let start=menu.addItem(withTitle:sending ? L("恢复共享"):L("重新连接"),action:#selector(Controls.reconnect),keyEquivalent:"")
stop.target=actions;start.target=actions
menu.addItem(.separator())
let quitItem=menu.addItem(withTitle:L("退出 VoxLink"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
quitItem.target=app
let languageToken=NotificationCenter.default.addObserver(forName:Languages.changed,object:nil,queue:.main){_ in
 openConsole.title=L("打开控制台…")
 routeHeading.title=L("连接方式")
 bufferHeading.title=L("音频缓冲")
 quitItem.title=L("退出 VoxLink")
 for (item,route) in zip(routeItems,Route.allCases){
  item.title=L(route.title);item.toolTip=route.explanation
 }
 for (item,mode) in zip(modeItems,BufferMode.allCases){
  item.title=L(mode.title);item.toolTip=L(mode.description)
 }
 actions.updateConsoleLanguage()
 refresh()
 header.update()
}
if let button = bar.button {
 header.attach(button,commands:QuickActions(
  console:{header.dismiss();actions.showConsole()},
  stop:{actions.disconnect();header.update()},
  start:{actions.reconnect();header.update()},
  quit:{header.dismiss();app.terminate(nil)},
  selectRoute:actions.selectRoute,changeSpeech:actions.changeSpeech))
}
func refresh(){
 refreshBufferMenu()
 let symbolStop=sending ? "pause.fill" : "stop.fill"
 if stop.image == nil || stop.title != (sending ? L("暂停共享"):L("断开连接")){
  stop.image=symbol(symbolStop)
  start.image=symbol(sending ? "play.fill":"arrow.clockwise")
 }
 stop.title=sending ? L("暂停共享"):L("断开连接")
 start.title=sending ? L("恢复共享"):L("重新连接")
 if !paired {
  header.update()
  stop.isEnabled=false;start.isEnabled=false
  lastStatusIcon=""
  bar.button?.alphaValue=1
  bar.button?.setAccessibilityLabel(L("VoxLink · 尚未配对"))
  bar.button?.toolTip=L("VoxLink · 尚未配对")
  bar.button?.image=symbol("waveform.badge.plus")
  return
 }
 let online=sending ? (enabled && active != nil && recorder?.running == true) : enabled && worker?.isRunning==true && Date().timeIntervalSince(beat)<3
 let protection:String
 if sending {
   if let s=speech {
     protection=online ? L("已启用 · 意外断线最多缓存 60 秒") : String(format:L("断线缓存中 · 剩余 %d 秒"),max(0,Int(ceil(s.deadline.timeIntervalSinceNow))))
   } else {protection=online ? L("实时优先，断线不缓存") : ""}
 } else if !speechFirst {protection=""}
 else if !prefs.bool(forKey:"autoRetry"){protection=L("自动重连已关，无法自动补发")}
 else if expired>0 {protection=L("缓存过期或发送端已重启，部分语音未恢复")}
 else if backlog>0 && online {protection=String(format:L("补播中 · 积压约 %.1f 秒"),Double(backlog)/50)}
 else if enabled && !online {protection=L("正在尝试连接 · 断线缓存上限 60 秒")}
 else {protection=""}
 if dashboard.protection != protection {dashboard.protection=protection}
 let label = sending ? (!enabled ? L("共享已暂停") : online ? L("正在共享给 ")+peerLabel(true) : String(format:L("等待 %@ 连接"),peerLabel(true))) : !enabled ? (lost ? L("连接已中断"):L("已手动断开")) : online ? L("接收自 ")+peerLabel(false) : worker == nil ? L("等待重试") : L("正在连接 ")+peerLabel(false)
 let display=DeviceDisplay(sender:sending,local:dashboard.localName,peer:peerLabel(sending),code:dashboard.peerCode)
 let title=display.title+"（"+display.role+"） · "+(sending && speech != nil && !online ? protection : label)
 start.isEnabled = !sending || !enabled
 var summary=sending ? L("共享端 · ")+L(dashboard.mic) : online ? "BlackHole 2ch · "+rate+" Hz" : enabled ? (prefs.bool(forKey:"autoRetry") ? L("自动重连已开启"):L("自动重连已关闭")) : L("点击重新连接以恢复接收")
 if online {summary+=" · "+L(dashboard.route)}
 if !sending && enabled && !online && worker == nil && retry > Date() {
   summary=String(format:L("将在 %d 秒后重试"),Int(ceil(retry.timeIntervalSinceNow)))
 }
 if dashboard.title != label {dashboard.title=label}
 if dashboard.subtitle != summary {dashboard.subtitle=summary}
 if dashboard.online != online {
  if !online {dashboard.resetNumbers();dashboard.switching=false}
  dashboard.online=online
  if online && !sending {nextNameCheck = .distantPast}
  header.update()
 }
 if dashboard.canStop != enabled {dashboard.canStop=enabled}
 if !online {header.update()}
 stop.isEnabled=enabled
 let imageName=sending && !online && speech != nil ? "mic.fill" : online ? "waveform" : enabled ? "waveform.badge.magnifyingglass":"waveform.slash"
 if imageName != lastStatusIcon {
   bar.button?.image=symbol(imageName);lastStatusIcon=imageName
   bar.button?.alphaValue=enabled && !online ? 0.65 : 1
 }
 bar.button?.setAccessibilityLabel(title)
 var tooltip=title
 if online {
  tooltip+=" · "+L(dashboard.route)
  if dashboard.readings.rtt>0 {
   tooltip+=" · "+L("网络")+L(dashboard.readings.quality)+" · "+L("抖动")+" "+dashboard.readings.jitterText
  }
 }
 if !dashboard.peerCode.isEmpty {tooltip+="\n"+L("配对编号 ")+dashboard.peerCode}
 if bar.button?.toolTip != tooltip {bar.button?.toolTip=tooltip}
}
func tick(){
 syncBufferMode()
 dashboard.publishNumbers()
 defer{refresh();header.update()}
 // Reuse read-only input discovery. Never select a device or start capture here.
 if paired && !sending && !quitting && Date() >= nextNameCheck {
  nextNameCheck=Date().addingTimeInterval(dashboard.peerName.isEmpty ? 15 : 120)
  if dashboard.online || dashboard.peerName.isEmpty {microphones.load()}
 }
 guard paired,!sending,enabled,!quitting,worker==nil,retry<=Date() else{return}
 let missingDriver="请在接收端安装 BlackHole 2ch，然后重新连接。"
 guard AudioRouting.id(for: AudioRouting.loopback) != nil else {
  if dashboard.error != missingDriver {dashboard.error=missingDriver}
  return
 }
 if dashboard.error == missingDriver {dashboard.error=""}
 let p=Process(),pipe=Pipe()
 p.executableURL=Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("receive")
 p.arguments=prefs.bool(forKey:"switchInput") ? [] : ["--no-switch"]
 let mode:Route = fallback && routeMode != .lan ? .lan : routeMode
 fallback=false
 lastDirect=false
 let initial=BufferMode.load(prefs)
 let input=Pipe()
 p.standardInput=input
 _=fcntl(input.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1)
 lastAuto=prefs.bool(forKey:"autoRetry")
 if speechFirst {
  p.arguments?.append("--speech")
  if prefs.bool(forKey:"autoRetry"){p.arguments?.append("--resume")}
 }
 p.arguments=(p.arguments ?? [])+["--live-buffer","--buffer="+initial.rawValue,mode.rawValue]
 p.standardOutput=pipe
 pipe.fileHandleForReading.readabilityHandler={h in
  let data=h.availableData
  if data.isEmpty {h.readabilityHandler=nil;return}
  guard let s=String(data:data,encoding:.utf8)?.split(separator:"\n").last,!s.isEmpty else{return}
  let fields=s.split(separator:" ").compactMap{Double($0)}
  guard fields.count==12, fields.allSatisfy({ $0.isFinite && abs($0)<1e12 }) else{return}
  DispatchQueue.main.async{
   guard worker===p,enabled,retry != .distantPast else{return}
   lastDirect=fields[8]==1
   failedAttempts=0
   let route=lastDirect ? "Wi-Fi 直连":"局域网"
   if dashboard.route != route {dashboard.route=route}
   if dashboard.switching && Int(fields[11])==Int(routeMode.command) {dashboard.switching=false}
   backlog=Int(fields[9]);expired=Int(fields[10])
   depth=Int(fields[5]);discarded=Int(fields[6]);gaps=Int(fields[7])
   beat=Date();rate=String(Int(fields[0]));dashboard.update(fields[1],fields[2],fields[3],fields[4]);logStats();refresh()
  }
 }
 p.terminationHandler={proc in DispatchQueue.main.async{
  guard worker===proc else{return}
  if beat != .distantPast {logStats(true)}
  backlog=0;expired=0;gaps=0;discarded=0;depth=0;logAt=0
  control=nil;lastBufferMode=nil
  worker=nil;beat = .distantPast
  if retry != .distantPast && enabled {
   if !prefs.bool(forKey:"autoRetry"){enabled=false;lost=true}
   fallback=lastDirect
   failedAttempts=min(5,failedAttempts+1)
   let backoff=min(60,Double(max(2,prefs.integer(forKey:"delay")))*pow(2,Double(failedAttempts-1)))
   retry=Date().addingTimeInterval(fallback ? 0.1 : backoff)
  }
  tick()
 }}
 retry=Date().addingTimeInterval(3)
 do{try p.run();worker=p;control=input.fileHandleForWriting;lastBufferMode=initial}catch{NSLog("VoxLink receiver unavailable")}
}
let timer=Timer(timeInterval:1,repeats:true){_ in tick()}
RunLoop.main.add(timer,forMode:.common)
signal(SIGTERM,SIG_IGN)
let sig=DispatchSource.makeSignalSource(signal:SIGTERM,queue:.main)
sig.setEventHandler{app.terminate(nil)};sig.resume()
pairing.onPaired = installPair
dashboard.isPaired=paired
if paired { startPaired() } else { refresh();actions.showConsole() }
app.run()
