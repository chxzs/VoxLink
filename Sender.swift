import AVFoundation
import Network
import CryptoKit
import AppKit
var active:NWConnection?
var listener:NWListener?
var heartbeat=Date()
var recorder:InputCapture?
var rtt=0.0
var watchingAudio=false
private var selectedInput:String {prefs.string(forKey:"inputDeviceUID") ?? ""}
private var changingInput=false
private var inputFailure=""

private func publishInputs(_ list:MicList) {
    if list != microphones.list { microphones.list=list }
    let name=list.name ?? "麦克风不可用"
    if dashboard.mic != name { dashboard.mic=name }
    header.update()
}

private func readInputs()->MicList {
    var list=InputDevices.list(selection:selectedInput)
    if !inputFailure.isEmpty {list.error=inputFailure}
    else if list.name == nil {list.error="麦克风不可用，请重新选择"}
    return list
}

// Selecting a device must never enable a paused sender. Only an existing
// capture is replaced. The authenticated stream and its history stay intact.
func chooseInput(_ id:String?,done:@escaping(MicList)->Void) {
    var list=readInputs()
    guard let id else {publishInputs(list);done(list);return}
    guard !changingInput else{list.error="正在切换…";done(list);return}
    guard list.accepts(id) else{list.error="设备已断开，请重新选择";done(list);return}
    let previous=selectedInput
    inputFailure=""
    func commit(){
        if id.isEmpty {prefs.removeObject(forKey:"inputDeviceUID")}
        else {prefs.set(id,forKey:"inputDeviceUID")}
        let updated=readInputs()
        publishInputs(updated)
        done(updated)
    }
    guard id != previous,recorder != nil,let key=streamKey,enabled,paired,sending,!quitting else {commit();return}
    changingInput=true
    replaceCapture(key,device:id) { ok in
        changingInput=false
        if ok { commit();return }
        if paired,sending,enabled,!quitting,recorder != nil {
            inputFailure="切换失败，正在恢复原麦克风"
            capture(key)
        }
        var updated=readInputs()
        updated.error="切换失败，请重试"
        done(updated)
    }
}

private func devicesChanged(){
    guard paired,sending,!changingInput else{return}
    inputFailure=""
    let list=readInputs()
    publishInputs(list)
    // The default input queue follows macOS. An explicitly selected
    // microphone must not silently start recording another device.
    if !list.accepts(list.selection),recorder != nil {endSharing()}
}
func transmit(_ pcm:Data,_ c:NWConnection,_ nonce:Data,_ key:SymmetricKey){
 guard active === c,enabled else{return}
 let raw=numbers(now(),rtt)+pcm
 guard let box=try? AES.GCM.seal(raw,using:key,authenticating:nonce).combined else{return}
 let header=withUnsafeBytes(of:UInt32(box.count).bigEndian){Data($0)}
 send(c,header+box)
}
// Session retained only during the recovery window. Audio is never written to disk.
final class SpeechSession {
    let id:Data
    var history:History
    var cursor:Int
    var acknowledged:Int
    var replayThrough=0
    var deadline:Date
    var nonce=Data()
    var interrupted=false
    init(_ id:Data,base:Int){
        self.id=id
        history=History(base:base)
        cursor=base+1;acknowledged=base
        deadline=Date().addingTimeInterval(SpeechWire.seconds)
    }
    func pump(_ c:NWConnection,_ key:SymmetricKey){
        guard active === c, speech === self else{return}
        history.expire(at:now())
        cursor=max(cursor,history.first)
        // A discontinuity after expiry is explicit in the sequence numbers.
        while cursor<=max(acknowledged+SpeechWire.window,history.first),let frame=history[cursor] {
            let raw=numbers(now(),rtt,Double(frame.seq),Double(replayThrough),interrupted ? 1 : 0)+frame.pcm
            guard let box=SpeechWire.seal(raw,"pcm",nonce,key) else {c.cancel();return}
            let header=withUnsafeBytes(of:UInt32(box.count).bigEndian){Data($0)}
            send(c,header+box)
            interrupted=false
            cursor+=1
        }
    }
}
var speech:SpeechSession?
func stopMic() {
    speech=nil
    let old=recorder
    recorder=nil
    changingInput=false
    old?.stop()
}
func dropLink(keep:Bool) {
    let old=active
    active=nil
    old?.cancel()
    if !keep || !enabled || !paired || quitting || (speech?.deadline ?? .distantPast)<=Date() {stopMic()}
    refresh()
}
func endSharing(){dropLink(keep:false)}
func pauseSharing(){
    guard let s=speech,let c=active,let k=streamKey,
          let box=SpeechWire.seal(Data(),"stop",s.nonce,k) else{endSharing();return}
    active=nil
    stopMic()
    let header=withUnsafeBytes(of:UInt32(box.count).bigEndian){Data($0)}
    c.send(content:header+box,completion:.contentProcessed{_ in c.cancel()})
    q.asyncAfter(deadline:.now()+0.3){c.cancel()}
}
var streamKey:SymmetricKey?
func watchCapture(){
    if let s=speech {
        s.history.expire(at:now())
        if Date()>=s.deadline {
            NSLog("VoxLink: speech recovery expired")
            endSharing()
            return
        }
    }
    if active != nil && Date().timeIntervalSince(heartbeat) > (speech == nil ? 6 : 3) {
        dropLink(keep:true)
    }
}
func receiveAck(_ c:NWConnection,_ nonce:Data,_ key:SymmetricKey){
    read(c,SpeechWire.ackLength){box in
        guard active === c,let s=speech,
              let d=SpeechWire.open(box,"ack",nonce,key), d.count==40 else{c.cancel();return}
        if value(d,4) == -1 {endSharing();return}
        guard let ack=SpeechWire.sequence(value(d,4)),ack>=s.acknowledged,ack<s.cursor else{c.cancel();return}
        s.acknowledged=ack
        s.history.acknowledge(ack)
        heartbeat=Date();s.deadline=heartbeat.addingTimeInterval(SpeechWire.seconds)
        rtt=max(0,min(10000,(now()-value(d,0))*1000))
        dashboard.update(value(d,1),value(d,2),rtt,value(d,3))
        s.pump(c,key)
        receiveAck(c,nonce,key)
    }
}
private func replaceCapture(_ key:SymmetricKey,device:String,completion:@escaping(Bool)->Void) {
    recorder?.stop()
    let input=InputCapture(device:device)
    recorder=input
    input.start(deliver:{ [weak input] data in
        guard let input,recorder===input,paired,enabled,!quitting else{return}
        if let s=speech {
            guard s.deadline>Date() else {endSharing();return}
            s.history.append(data,at:now())
            if let c=active {s.pump(c,key)}
        } else if let c=active {transmit(data,c,liveNonce,key)}
    },completion:{ [weak input] ok in
        guard let input,recorder===input else{return}
        completion(ok)
        refresh()
    })
}
func capture(_ key:SymmetricKey) {
    let list=readInputs()
    guard list.accepts(list.selection) else{publishInputs(list);endSharing();return}
    replaceCapture(key,device:list.selection){ok in
        inputFailure=ok ? "" : "麦克风不可用，请重新选择"
        publishInputs(readInputs())
        if !ok {endSharing()}
    }
}
var liveNonce=Data()
func serve() throws {
 let key=SymmetricKey(data:try Data(contentsOf:dir.appendingPathComponent("pair")))
 streamKey=key
 let stream=try NWListener(using:network(),on:port)
 listener=stream
 stream.service=NWListener.Service(name:streamID(key),type:streamType)

 if !watchingAudio {
 watchingAudio=true
 let timer=Timer(timeInterval:0.5,repeats:true){_ in watchCapture()}
 RunLoop.main.add(timer,forMode:.common)
 InputDevices.observe(devicesChanged)
 }
 devicesChanged()
 func ping(_ c:NWConnection,_ nonce:Data){
 read(c,60){data in
 guard active === c,let raw=try? AES.GCM.open(AES.GCM.SealedBox(combined:data),using:key,authenticating:nonce) else {c.cancel();return}
 heartbeat=Date()
 rtt=max(0,min(10000,(now()-value(raw,0))*1000))
 dashboard.update(value(raw,1),value(raw,2),rtt,value(raw,3))
 ping(c,nonce)
 }}
 stream.stateUpdateHandler={ [weak stream] state in
 guard let stream,listener === stream else{return}
 if case .failed = state {
  dashboard.error="共享服务不可用。请检查本地网络权限或其他 VoxLink 实例，然后重启应用。"
 }
 }
 stream.newConnectionHandler={ [weak stream] c in
 guard let stream, listener === stream, enabled else { c.cancel();return }
 c.start(queue:q)
 q.asyncAfter(deadline:.now()+7){if active !== c {c.cancel()}}
 func attach(_ nonce:Data,_ id:Data?,_ base:Int) {
    guard enabled,listener === stream,paired,!quitting else {c.cancel();return}
    if let s=speech,let id,s.id==id,base<s.acknowledged || base>s.history.last {c.cancel();return}
    if let current=active {
        // A new authenticated route can supersede a half-open connection.
        guard let id,speech?.id==id else {c.cancel();return}
        active=nil;current.cancel()
    }
    if let id {
        if let s=speech, s.id==id, s.deadline>Date() {
            guard base>=s.acknowledged,base<=s.history.last else {c.cancel();return}
            s.history.acknowledge(base)
            s.cursor=base+1;s.acknowledged=base
            s.replayThrough=s.history.last
            NSLog("VoxLink resume after=%ld through=%ld",base,s.replayThrough)
        } else {
            stopMic()
            speech=SpeechSession(id,base:base)
            speech?.interrupted=base>0
        }
        speech?.nonce=nonce
        speech?.deadline=Date().addingTimeInterval(SpeechWire.seconds)
    } else {
        stopMic()
        liveNonce=nonce
    }
    dashboard.route = isDirect(interfaceName(c)) ? "Wi-Fi 直连":"局域网"
    active=c;rtt=0
    c.stateUpdateHandler={state in
        switch state {case .failed,.cancelled:
            if active === c {dropLink(keep:true)}
        default:break}
    }
    heartbeat=Date()
    if let s=speech {
        s.history.expire(at:now())
        if let message=RecoveryCheck.manifest(s.history),let box=SpeechWire.seal(message,"manifest",nonce,key) {
            let header=withUnsafeBytes(of:UInt32(box.count).bigEndian){Data($0)}
            send(c,header+box)
        }
        receiveAck(c,nonce,key)
        s.pump(c,key)
    }
    else {ping(c,nonce)}
    if recorder == nil {capture(key)}
    refresh()
 }
 acceptStream(c,key,resume:{nonce in
    read(c,SpeechWire.helloLength){box in
        guard let d=SpeechWire.open(box,"hello",nonce,key),d.count==24,
              let through=SpeechWire.sequence(value(d,2)) else {c.cancel();return}
        attach(nonce,Data(d.prefix(16)),through)
    }
 }){nonce in attach(nonce,nil,0)}
 }
 AVCaptureDevice.requestAccess(for:.audio){ok in q.async {
   guard listener === stream else {return}
   if ok {stream.start(queue:q)} else {dashboard.error="请在系统设置中允许 VoxLink 使用麦克风，然后重新启动。";actions.showConsole()}
 }}
}
