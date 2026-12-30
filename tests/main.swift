import Foundation
import Network
import CryptoKit
import SwiftUI

func expect(_ ok:Bool, _ detail:String) {
    if !ok {print("FAIL",detail);exit(1)}
    print("PASS",detail)
}
let a = Comparison(), b = Comparison()
let left = try a.derive(b.share,commitment:b.commitment,sender:true)
let right = try b.derive(a.share,commitment:a.commitment,sender:false)
expect(left.0==right.0 && right.1==left.1 && left.1.count==6,"two matching numbers and keys")
expect(streamID(left.0) != streamID(SymmetricKey(size:.bits256)),"separate paired devices have distinct discovery labels")
expect(Route.auto.score(direct:false,times:[3,4,5]) < Route.auto.score(direct:true,times:[1,2,30]),"auto avoids unstable direct")
expect(Route.auto.score(direct:false,times:[12,14,20]) > Route.auto.score(direct:true,times:[3,4,5]),"auto prefers stable direct")
expect(Route.direct.score(direct:true,times:[9,10,11]) < Route.direct.score(direct:false,times:[2,3,4]),"explicit direct preference")
expect(Route.lan.score(direct:true,times:[1]).isInfinite,"LAN only")
let one=PairFlow(),two=PairFlow()
let service=try NWListener(using:.tcp)
var results=[SymmetricKey](), connections=0
one.onPaired={key,role in precondition(role);results.append(key)}
two.onPaired={key,role in precondition(!role);results.append(key)}
service.newConnectionHandler={ c in
 guard case .hostPort(let host,_) = c.endpoint, host.debugDescription.contains("127.0.0.1") else {c.cancel();return}
 one.testAttach(c,true)
}
func connect(){
 let c=NWConnection(host:"127.0.0.1",port:service.port!,using:.tcp)
 two.testAttach(c,false)
}
service.stateUpdateHandler={ state in if case .ready=state {connect()} }
let key = SymmetricKey(size:.bits256)
let tester = RoutePicker(key,.direct)
let audio = try NWListener(using:network(false))
let unrelated = try NWListener(using:network(false))
unrelated.service = NWListener.Service(name:streamID(SymmetricKey(size:.bits256)),type:streamType)
var unrelatedCount = 0
unrelated.newConnectionHandler = {c in unrelatedCount += 1; c.cancel()}
unrelated.start(queue:q)
audio.service = NWListener.Service(name:streamID(key),type:streamType)
var chosen:NWConnection?
audio.newConnectionHandler={ c in
    c.start(queue:q)
    acceptStream(c,key){_ in connections += 1;send(c,Data([7]))}
}
func routeTest(){
    audio.start(queue:q)
    tester.begin({ c,nonce,direct in
        chosen=c
        expect(!direct && connections==0,"direct unavailable, selects local route, probes left mic off")
        send(c,Data(HMAC<SHA256>.authenticationCode(for:nonce,using:key)))
        read(c,1){d in
            expect(d==Data([7]) && connections==1,"one authenticated connection")
            expect(unrelatedCount==0,"second unpaired service never contacted");c.cancel();audio.cancel();unrelated.cancel();exit(0)
        }
    },failed:{print("FAIL discovery");exit(1)})
}
var stage=0
func poll(){
 switch stage {
 case 0 where !one.code.isEmpty && !two.code.isEmpty:
    expect(one.code==two.code,"loopback comparison")
    one.accept();stage=1
 case 1:
    expect(results.isEmpty,"one approval cannot commit")
    two.stop();stage=2
 case 2 where !one.busy:
    expect(results.isEmpty,"cancellation kept both unpaired")
    connect();stage=3
 case 3 where !one.code.isEmpty && !two.code.isEmpty:
    expect(one.code==two.code,"fresh comparison")
    one.accept();two.accept();stage=4
 case 4 where results.count==2:
    expect(results[0]==results[1],"dual confirmation persisted same key")
    service.cancel();stage=5;routeTest()
 default:break
 }
 q.asyncAfter(deadline:.now()+0.15,execute:poll)
}
q.asyncAfter(deadline:.now()+12){print("TIMEOUT stage",stage,one.status,two.status);exit(1)}
service.start(queue:q);poll()
dispatchMain()
