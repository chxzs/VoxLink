import AppKit
import AVFoundation
import Network
import CryptoKit
guard let material=try? Data(contentsOf:FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/ProMic/pair")),material.count==32 else {exit(1)}
let key=SymmetricKey(data:material)
func proof(_ d:Data)->Data{Data(HMAC<SHA256>.authenticationCode(for:d,using:key))}

func device(_ args:String...)->String{
 let p=Process(),pipe=Pipe()
 p.executableURL=URL(fileURLWithPath:"/opt/homebrew/bin/SwitchAudioSource")
 p.arguments=["-t","input"]+args;p.standardOutput=pipe
 do {try p.run()} catch {return ""};p.waitUntilExit()
 return String(data:pipe.fileHandleForReading.readDataToEndOfFile(),encoding:.utf8)!.trimmingCharacters(in:.whitespacesAndNewlines)
}
let name="BlackHole 2ch"
func id()->AudioDeviceID? {
 for line in device("-a","-f","json").split(separator:"\n"){
 if let obj=try? JSONSerialization.jsonObject(with:Data(line.utf8)) as? [String:Any],obj["uid"] as? String=="BlackHole2ch_UID" {return UInt32(String(describing:obj["id"]!))}
 }
 return nil
}
guard var out=id() else {exit(1)}
let compatiblePeer = (try? String(contentsOf:FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/ProMic/legacyPeer"),encoding:.utf8))?.trimmingCharacters(in:.whitespacesAndNewlines)
var mode = Route(rawValue:CommandLine.arguments.last ?? "") ?? .auto
let complete=CommandLine.arguments.contains("--speech")
var allowRetry=CommandLine.arguments.contains("--resume")
var sessionNonce=Data()
var closing=false
var generation=0
var connectedOnce=false
var disconnectedAt:Date?
var nextAttempt=Date.distantPast
var joinStarted:Date?
var tryLAN=false
var heldUntil=Date.distantPast
var receipt=Receipt()
var verification:RecoveryCheck?
var endedSegments=0
var recoveryEnd=0
var recoveryStart=0
var catchingUp=false
var reportedEnd=0
var replayed=0
var ackSent=0
let identity=SpeechWire.identifier()
var picker:RoutePicker?
var handover:RoutePicker?
var applied=mode
var c:NWConnection!
var direct=false
var previous="",last=Date(),started=false
func finish()->Never{
 stopQueue()
 if !previous.isEmpty && previous != name && device("-c")==name {_=device("-s",previous)}
 exit(0)
}
func manualStop(){
    guard !closing else{return}
    closing=true
    guard let connection=c,complete,!sessionNonce.isEmpty,
          let box=SpeechWire.seal(numbers(0,0,0,0,-1),"ack",sessionNonce,key) else {finish()}
    connection.send(content:box,completion:.contentProcessed{_ in finish()})
    q.asyncAfter(deadline:.now()+0.3,execute:DispatchWorkItem {finish()})
}
func leave(_ epoch:Int){
    guard !closing,epoch==generation else{return}
    generation+=1
    handover?.abort();handover=nil
    picker?.abort();picker=nil;joinStarted=nil
    c?.cancel();c=nil
    sessionNonce=Data()
    guard complete,connectedOnce,allowRetry else{finish()}
    if disconnectedAt==nil {
        disconnectedAt=Date()
        NSLog("VoxLink gap begin accepted=%ld",receipt.through)
        tryLAN=direct && mode != .lan
    }
    nextAttempt=Date().addingTimeInterval(0.45)
}
func check(){
    if closing {return}
    if getppid()==1 {manualStop();return}
    if let began=disconnectedAt,Date().timeIntervalSince(began)>65 {finish()}
    if let start=joinStarted,Date().timeIntervalSince(start)>7 {
        leave(generation)
    } else if c != nil && Date().timeIntervalSince(last)>(direct ? 2.6 : 5) {
        leave(generation)
    }
    if c==nil && joinStarted==nil && !closing && Date()>=nextAttempt && Date()>=heldUntil {join()}
    reportPlayback()
    q.asyncAfter(deadline:.now()+0.2,execute:check)
}
var aq:AudioQueueRef?
let lock=NSLock()
var playing=false,draining=false
struct QueuedPCM {let seq:Int;let bytes:Data}
var packets=[QueuedPCM]()
var rendered=0,outputGaps=0
var starved=0
// Protected by lock. Keep extra reserve after a late burst; decay it slowly
// instead of draining the reserve before the next burst arrives.
var floorTarget=BufferMode.from(CommandLine.arguments).minimum
var target=8
var reserveUntil=now()+8
var playSince=0.0
var lastReturn=now(),lastPacket=now()
var switched=false,minOffset=Double.infinity,feedback=0.0,peak = -90.0,jitter=0.0,prevOffset=Double.infinity
var drops=0
func changeBuffer(_ mode:BufferMode){
 lock.lock()
 defer {lock.unlock()}
 guard floorTarget != mode.minimum else{return}
 floorTarget=mode.minimum
 // Let resampling converge without flushing speech, stopping Core Audio or reconnecting.
 target=max(target,floorTarget)
 reserveUntil=now()+1
}
func stopQueue(preserve:Bool=false){
 lock.lock();draining=true;lock.unlock()
 if let queue=aq{AudioQueueDispose(queue,true)}
 aq=nil
 lock.lock();if !preserve {packets.removeAll(keepingCapacity:true)};lastReturn=now();draining=false;playSince=0;lock.unlock()
 playing=false
}
func resetOutput(){
 stopQueue(preserve:complete)
 minOffset = .infinity;prevOffset = .infinity;jitter=0
 start()
}
// Keep the hardware queue fed even when TCP delivers a burst after a gap.
// Two 20 ms buffers stay in Core Audio, with a bounded jitter buffer upstream.
func fill(_ queue:AudioQueueRef,_ b:AudioQueueBufferRef){
 lock.lock()
 guard !draining else{lock.unlock();return}
 lastReturn=now()
 if playSince==0 {playSince=lastReturn}
 if lastReturn>reserveUntil && target>floorTarget {
  target-=1;reserveUntil=lastReturn+3
 }
 // Keep normal speech near real time. After a long network stall, use
 // a bounded speed change rather than truncating the delayed words.
 let n=packets.count
 let delta=n-target
 var frames=delta>=5 ? 922 : delta>=1 ? 947 : delta <= -4 ? 989 : delta <= -1 ? 974 : 960
 let pcm:Data?
 if packets.isEmpty {
  target=min(14,max(11,target+2));reserveUntil=lastReturn+25
  starved+=1;pcm=nil
 } else {
  let block=packets.removeFirst()
  if block.seq>0 {
   if block.seq != rendered+1 {outputGaps+=1}
   rendered=block.seq
  }
  pcm=block.bytes
 }
 lock.unlock()
 let p=b.pointee.mAudioData.assumingMemoryBound(to:Int16.self)
 if let pcm=pcm {
  // Catch up most rapidly on quiet frames, retaining every input block.
  if delta>=9 {
   let quiet=level(pcm) < -40
   frames=quiet ? 720 : (delta>=16 ? 876 : 902)
  }
  pcm.withUnsafeBytes{d in
   for i in 0..<frames {
    let phase=i*480
    let idx=phase/frames, frac=phase%frames
    let a=Int(d.loadUnaligned(fromByteOffset:idx*2,as:Int16.self))
    let z=Int(d.loadUnaligned(fromByteOffset:min(idx+1,479)*2,as:Int16.self))
    let v=Int16(a+(z-a)*frac/frames)
    p[i*2]=v;p[i*2+1]=v
   }
  }
 } else {memset(p,0,frames*4)}
 b.pointee.mAudioDataByteSize=UInt32(frames*4)
 if AudioQueueEnqueueBuffer(queue,b,0,nil) != noErr {
    lock.lock();outputGaps+=1;lock.unlock()
 }
}
func start(){
 var fmt=audioFormat(2);fmt.mSampleRate=48000
 guard AudioQueueNewOutput(&fmt,{_,queue,buf in fill(queue,buf)},nil,nil,nil,0,&aq)==0,let queue=aq else {finish()}
 var uid:CFString="BlackHole2ch_UID" as CFString
 let err=withUnsafePointer(to:&uid){AudioQueueSetProperty(queue,kAudioQueueProperty_CurrentDevice,$0,8)}
 guard err==0 else {finish()}
 started=true
 if !switched && !CommandLine.arguments.contains("--no-switch"){previous=device("-c");_=device("-s",name);switched=true}
 signal(SIGPIPE,SIG_IGN)
}
func play(_ raw:Data,_ nonce:Data,_ seq:Int,_ length:Int){
 let stamp=value(raw,0),rtt=value(raw,1),clock=now()
 lock.lock();let stalled=playing && clock-lastReturn>0.65;lock.unlock()
 if stalled {resetOutput()}
 // An interruption is not a reason to destroy an otherwise healthy
 // hardware queue. Reset the clock baseline after a long sleep only.
 if clock-lastPacket>2.4 {minOffset = .infinity;prevOffset = .infinity;jitter=0}
 lastPacket=clock
 let offset=(clock-stamp)*1000
 minOffset=min(minOffset+0.005,offset)
 if prevOffset.isFinite {jitter=0.92*jitter+0.08*abs(offset-prevOffset)}
 prevOffset=offset
 let late=offset-minOffset
 if !complete && late>2400 {drops+=1;return}
 var pcm=Data(raw.dropFirst(length))
 if pcm.count<960 {pcm.append(Data(count:960-pcm.count))}
 let db=level(pcm)
 peak=max(peak,db)
 // Digital zeroes can be normal. Only loss of authenticated frames
 // or a stalled output device should trigger recovery.
 lock.lock()
 if late>22 && clock-playSince>0.5 && playing {
  let needed=min(14,Int(ceil(late/20))+2)
  if needed>=target { target=needed; reserveUntil=clock+25 }
 }
 if packets.count >= (complete ? SpeechWire.capacity+150 : 120){packets.removeFirst();drops+=1}
 packets.append(QueuedPCM(seq:seq,bytes:pcm))
 let depth=packets.count,miss=starved,threshold=target+2,submitted=rendered,reserve=target
 lock.unlock()
 if !playing && depth>=threshold {
  guard let queue=aq else{finish()}
  for _ in 0..<2 {
   var buf:AudioQueueBufferRef?
   guard AudioQueueAllocateBuffer(queue,4096,&buf)==0,let b=buf else{finish()}
   fill(queue,b)
  }
  guard AudioQueueStart(queue,nil)==0 else{finish()};playing=true
 }
 let latency=20+Double(depth-1+(playing ? 2:0))*20+max(rtt/2,late)
 let announce=clock-feedback>=0.18
 if complete && (announce || seq-ackSent>=24) {
  guard let box=SpeechWire.seal(numbers(stamp,peak,latency,jitter,Double(seq)),"ack",nonce,key) else{finish()}
  send(c,box);ackSent=seq
 }
 if announce {
  if !complete {
   let msg=numbers(stamp,peak,latency,jitter)
   guard let box=try? AES.GCM.seal(msg,using:key,authenticating:nonce).combined else{finish()}
   send(c,box)
  }
  if catchingUp && submitted>=recoveryEnd && depth<=reserve+3 {catchingUp=false}
  let remaining=catchingUp ? max(0,depth-reserve) : 0
  print(24000,Int(peak),Int(latency),Int(rtt),Int(jitter),depth,drops+receipt.missing,miss,direct ? 1 : 0,remaining,endedSegments,Int(applied.command));fflush(stdout)
  feedback=clock;peak = -90
 }
}
func reportPlayback(){
    guard complete,recoveryEnd>reportedEnd else{return}
    lock.lock()
    let seq=rendered, skips=outputGaps
    lock.unlock()
    if seq>=recoveryEnd {
        NSLog("VoxLink recovery output through=%ld expected=%ld replayed=%ld duplicate=%ld missing=%ld outputGaps=%ld resets=%ld",seq,recoveryEnd,replayed,receipt.duplicates,receipt.missing,skips,endedSegments)
        reportedEnd=recoveryEnd
    }
}
func next(_ connection:NWConnection,_ nonce:Data,_ epoch:Int){
 read(connection,4){header in
 guard generation==epoch,!closing else{return}
 let n=Int(header.withUnsafeBytes{$0.loadUnaligned(as:UInt32.self)}.bigEndian)
 let length=complete ? SpeechWire.headerLength : 16
 guard (n>length+28 || (complete && n==28)),n<=length+960+28 else{leave(epoch);return}
 read(connection,n){data in
 guard generation==epoch,!closing else{return}
 if complete && n==28 {
    if SpeechWire.open(data,"stop",nonce,key) != nil {finish()}
    leave(epoch);return
 }
 if complete && n==76,let summary=SpeechWire.open(data,"manifest",nonce,key) {
    guard let check=RecoveryCheck(summary) else{leave(epoch);return}
    verification=check
    next(connection,nonce,epoch)
    return
 }
 let clear=complete ? SpeechWire.open(data,"pcm",nonce,key) : (try? AES.GCM.open(AES.GCM.SealedBox(combined:data),using:key,authenticating:nonce))
 guard let raw=clear,raw.count>length,raw.count<=length+960,raw.count%2==0,
       value(raw,0).isFinite,value(raw,1).isFinite else {leave(epoch);return}
 var seq=0
 if complete {
    guard let number=SpeechWire.sequence(value(raw,2)),number>0,
          let end=SpeechWire.sequence(value(raw,3)) else{leave(epoch);return}
    guard receipt.accept(number) else{next(connection,nonce,epoch);return}
    seq=number
    if let ok=verification?.consume(number,pcm:Data(raw.dropFirst(length))) {
        NSLog("VoxLink recovery PCM SHA256 match=%ld through=%ld",ok ? 1 : 0,number)
        if !ok {endedSegments+=1}
        verification=nil
    }
    if value(raw,4)==1 {
        endedSegments+=1
        NSLog("VoxLink history expired or sender restarted, new segment")
    }
    if end>recoveryEnd && end>=number {
        recoveryStart=number;recoveryEnd=end;catchingUp=true
        NSLog("VoxLink recovery begin first=%ld through=%ld expected=%ld",number,end,end-number+1)
    }
    if number<=end {
        replayed+=1
        if number==end {NSLog("VoxLink recovery received through=%ld count=%ld missing=%ld duplicate=%ld",number,number-recoveryStart+1,receipt.missing,receipt.duplicates)}
    }
 }
 if !started {start()}
 connectedOnce=true;disconnectedAt=nil
 play(raw,nonce,seq,length)
 last=Date();next(connection,nonce,epoch)
 }
 }
}
func watchEnd(_ connection:NWConnection,_ failed:@escaping ()->Void){
    connection.stateUpdateHandler={state in
        switch state {case .failed,.cancelled:failed()
        default:break}
    }
}
func beginStream(_ epoch:Int,_ connection:NWConnection,_ nonce:Data,_ peer:Bool){
        guard generation==epoch,!closing else{connection.cancel();return}
        applied=mode
        joinStarted=nil
        c=connection;direct=peer;last=Date()
        sessionNonce=nonce;verification=nil
        feedback=0;minOffset = .infinity;prevOffset = .infinity;jitter=0
        watchEnd(connection){leave(epoch)}
        if complete {
            let resumeBase=receipt.through
            ackSent=resumeBase
            guard let box=SpeechWire.seal(identity+numbers(Double(resumeBase)),"hello",nonce,key) else{finish()}
            send(connection,tag("speech-v17",nonce,key)+box)
        } else {send(connection,proof(nonce))}
        next(connection,nonce,epoch)
    }

// Probe while the old link is carrying audio. Only the authenticated winner
// may take over the session, with a cursor captured at the point of handoff.
func choosePath(_ preferred:Route) {
    guard !closing else{return}
    mode=preferred
    handover?.abort();handover=nil
    guard complete,allowRetry,connectedOnce,c != nil,disconnectedAt==nil else {
        if !connectedOnce {finish()}
        leave(generation);tryLAN=false;nextAttempt=Date()
        return
    }
    let search=RoutePicker(key,mode)
    handover=search
    let epoch=generation
    search.begin({[weak search] candidate,nonce,peer in
        guard let search,handover===search,epoch==generation,!closing else {candidate.cancel();return}
        handover=nil
        if peer==direct {
            applied=mode;candidate.cancel()
            return
        }
        generation+=1
        c?.cancel()
        beginStream(generation,candidate,nonce,peer)
    },failed:{[weak search] in
        guard let search,handover===search,epoch==generation,!closing else{return}
        handover=nil
        if preferred == .lan && direct {leave(epoch);tryLAN=false}
        else {applied=mode}
    })
}
func join(){
    generation+=1
    let epoch=generation
    joinStarted=Date()
    let route:Route=tryLAN ? .lan : mode
    tryLAN=false
    let search=RoutePicker(key,route)
    picker=search
    func connect(_ connection:NWConnection,_ nonce:Data,_ peer:Bool){
        beginStream(epoch,connection,nonce,peer)
    }
    search.begin(connect,failed:{
        guard generation==epoch,!closing else{return}
        guard let host=compatiblePeer,host.hasSuffix(".local") else{leave(epoch);return}
        let old=NWConnection(host:NWEndpoint.Host(host),port:port,using:network(false))
        old.start(queue:q)
        read(old,32){nonce in connect(old,nonce,false)}
        q.asyncAfter(deadline:.now()+2){if c !== old {old.cancel()}}
    })
}
if CommandLine.arguments.contains("--live-buffer"){
 FileHandle.standardInput.readabilityHandler={handle in
  let data=handle.availableData
  guard !data.isEmpty else {handle.readabilityHandler=nil;return}
  q.async(execute:DispatchWorkItem {
   for command in data {
    if let desired=BufferMode.decode(Data([command])) {changeBuffer(desired)}
    if let selected=Route(command:command) {choosePath(selected)}
    if command==31 {allowRetry=true}
    if command==30 {allowRetry=false;if disconnectedAt != nil {manualStop()}}
   }
  })
 }
}
signal(SIGTERM,SIG_IGN)
let sig=DispatchSource.makeSignalSource(signal:SIGTERM,queue:q)
sig.setEventHandler{manualStop()};sig.resume()
signal(SIGPIPE,SIG_IGN)
// Local diagnostic: interrupt only this receiver, never the machine's network.
signal(SIGUSR1,SIG_IGN)
let simulate=DispatchSource.makeSignalSource(signal:SIGUSR1,queue:q)
simulate.setEventHandler{
 guard complete,allowRetry,connectedOnce,c != nil,disconnectedAt==nil,!closing else{return}
 heldUntil=Date().addingTimeInterval(10)
 NSLog("VoxLink simulated network down for 10 seconds, accepted=%ld",receipt.through)
 leave(generation)
 tryLAN=false
 q.asyncAfter(deadline:.now()+10){
    NSLog("VoxLink simulated network restored")
 }
}
simulate.resume()
check()
dispatchMain()
