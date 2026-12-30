import Foundation
import CryptoKit

let input=try Data(contentsOf:URL(fileURLWithPath:"build/fixture.pcm"))
let key=SymmetricKey(size:.bits256)
var nonce=SpeechWire.identifier()
var history=History()
var receipt=Receipt()
var delivered=Data()
var replay=Data()
var expected=Data()
var check:RecoveryCheck?
var verified=false
let frames=(input.count+959)/960
for i in 0..<frames {
    let pcm=Data(input[i*960..<min((i+1)*960,input.count)])
    let t=Double(i)/50
    if i==650 {
        // A fresh connection starts at the first unconfirmed frame.
        nonce=SpeechWire.identifier()
        let summary=RecoveryCheck.manifest(history)!
        check=RecoveryCheck(SpeechWire.open(SpeechWire.seal(summary,"manifest",nonce,key)!,"manifest",nonce,key)!)
        precondition(history.first==151 && history.last==650)
    }
    history.append(pcm,at:t)
    if (150..<650).contains(i) {expected+=pcm;continue}
    for seq in history.first...history.last {
        let f=history[seq]!
        let clear=numbers(t,8,Double(seq),Double(i==650 ? 650:0),0)+f.pcm
        let box=SpeechWire.seal(clear,"pcm",nonce,key)!
        let data=SpeechWire.open(box,"pcm",nonce,key)!
        let id=SpeechWire.sequence(value(data,2))!
        precondition(receipt.accept(id))
        let out=Data(data.dropFirst(SpeechWire.headerLength))
        if (151...650).contains(id) {
            replay+=out
            if let ok=check?.consume(id,pcm:out) {verified=ok}
        }
        delivered+=out
        history.acknowledge(id)
    }
}
precondition(verified && delivered==input && expected==replay && replay.count==480000)
precondition(receipt.missing==0 && receipt.duplicates==0)
print("PASS Synthetic PCM bytes=\(input.count) frames=\(frames) gap=10s recovered=500 gapBytes=\(replay.count) identical=true missing=0 duplicate=0")
try delivered.write(to:URL(fileURLWithPath:"build/recovered.pcm"))
precondition(!receipt.accept(frames) && receipt.duplicates==1)
var long=History()
for i in 0..<3050 {long.append(Data([42]),at:Double(i)/50)}
precondition(long.first==51 && long.last==3050 && long[50]==nil && long[51] != nil)
long.expire(at:130)
precondition(long[3050]==nil)
var short=History()
short.append(Data([1]),at:0)
short.expire(at:60)
precondition(short[1]==nil)
var missing=Receipt()
precondition(missing.accept(55) && missing.missing==54)
print("PASS duplicate suppression, gap counting, capacity and expiry")
