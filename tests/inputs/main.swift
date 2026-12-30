import Foundation
import CryptoKit

// Standalone app processes, isolated identities, no user preferences or audio.
let flags=CommandLine.arguments
let peer=flags.contains("peer")
let air=flags.contains("air")
let stall=flags.contains("stall")
let delayed=flags.contains("delay") || stall
let secret:SymmetricKey
if peer || air {
    guard let data=try? FileHandle.standardInput.read(upToCount:32),data.count==32 else{exit(5)}
    secret=SymmetricKey(data:data)
} else { secret=SymmetricKey(size:.bits256) }
var calls=0
var revoked=0
let source=PairControl(key:secret,sender:true,remove:{ revoked+=1;return true })
let sink=PairControl(key:secret,sender:false,remove:{calls+=1;return true})
precondition(ComputerLabel.clean("  凌\n晨\u{202e} Pro ") == "凌晨 Pro")
precondition(ComputerLabel.clean("  \r\n")==nil)
precondition(ComputerLabel.clean(String(repeating:"A",count:140))?.count == 80)
precondition(ComputerLabel.clean(String(repeating:"A",count:513))==nil)
let legacy=try! JSONDecoder().decode(MicList.self,from:Data(#"{"choices":[],"systemID":"","selection":"","error":""}"#.utf8))
precondition(legacy.computerName==nil)
var count=0,airName="",proName=""
source.onPeerName={airName=$0}
sink.onPeerName={proName=$0}
source.localName={count==1 ? nil : count==2 ? "  测试 Pro  " : "改名 Pro"}
var localAir:String?
sink.localName={localAir}
var mock=MicList(choices:[MicChoice(id:"a",name:"EarPods"),MicChoice(id:"b",name:"MacBook")],systemID:"a")
source.onInput={id,done in
    count+=1
    precondition(airName == (count==1 ? "" : count==2 ? "测试 Air" : "改名 Air"))
    if let id {
        if mock.accepts(id) {mock.selection=id}
        else {var failure=mock;failure.error="gone";done(failure);return}
    }
    done(mock)
}
source.onPeerRemoval={
    precondition(revoked==1)
    if peer {q.asyncAfter(deadline:.now()+1){print("PASS peer received revoke");exit(0)}}
}
if !air {
    if stall && peer {source.start();q.asyncAfter(deadline:.now()+0.25){Thread.sleep(forTimeInterval:16)}}
    else if delayed {q.asyncAfter(deadline:.now()+16){source.start()}}
    else {source.start()}
}
func revoke(){
    let start=now()
    sink.forget { result in
        guard result == .both,calls==1,air || revoked==1 else{print("FAIL revoke",result);exit(1)}
        print("PASS revoke, elapsed",now()-start)
        exit(0)
    }
    precondition(calls==1)
}
func check(_ i:Int){
    let requests:[String?]=[nil,"b","missing","",nil]
    guard i<requests.count else{print("PASS optional labels, bidirectional rename, encrypted list, switch, stale device, system default");revoke();return}
    localAir=i==0 ? nil : i==1 ? "测试 Air" : "改名 Air"
    sink.input(requests[i]){reply in
        guard let reply else{print("FAIL list",i);exit(2)}
        precondition(reply.computerName==nil && proName == (i==0 ? "" : i==1 ? "测试 Pro" : "改名 Pro"))
        precondition(reply.effectiveID == ([1,2].contains(i) ? "b" : "a"))
        precondition(reply.error.isEmpty == (i != 2))
        check(i+1)
    }
}
if !peer {
    sink.start()
    q.asyncAfter(deadline:.now()+0.45){if delayed{revoke()}else{check(0)}}
}
q.asyncAfter(deadline:.now()+46){print("timeout");exit(4)}
dispatchMain()
