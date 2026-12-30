import Foundation
import CryptoKit

// v17 uses independent per-connection authenticated messages and an ephemeral
// session identity. Sequence zero denotes the position before the first frame.
enum SpeechWire {
    static let seconds=60.0
    static let capacity=3000
    static let window=96
    static let helloLength=16+8+28
    static let ackLength=5*8+28
    static let headerLength=5*8
    static func identifier()->Data {SymmetricKey(size:.bits128).withUnsafeBytes{Data($0)}}
    static func seal(_ payload:Data,_ context:String,_ nonce:Data,_ key:SymmetricKey)->Data? {
        try? AES.GCM.seal(payload,using:key,authenticating:nonce+Data(context.utf8)).combined
    }
    static func open(_ box:Data,_ context:String,_ nonce:Data,_ key:SymmetricKey)->Data? {
        try? AES.GCM.open(AES.GCM.SealedBox(combined:box),using:key,authenticating:nonce+Data(context.utf8))
    }
    static func sequence(_ n:Double)->Int? {
        guard n.isFinite,n>=0,n<1e13,n.rounded()==n else{return nil}
        return Int(n)
    }
}
struct CapturedFrame {
    let seq:Int
    let time:Double
    let pcm:Data
}
struct History {
    private var slots=[CapturedFrame?](repeating:nil,count:SpeechWire.capacity)
    private(set) var last=0
    private(set) var first=1
    init(base:Int=0){last=base;first=base+1}
    mutating func append(_ pcm:Data,at clock:Double){
        last+=1
        first=max(first,last-SpeechWire.capacity+1)
        slots[last % SpeechWire.capacity]=CapturedFrame(seq:last,time:clock,pcm:pcm)
        expire(at:clock)
    }
    mutating func expire(at clock:Double){
        while first<=last,let oldest=self[first],clock-oldest.time>=SpeechWire.seconds {
            slots[first % SpeechWire.capacity]=nil
            first+=1
        }
    }
    mutating func acknowledge(_ through:Int){
        while first<=min(through,last) {
            slots[first % SpeechWire.capacity]=nil
            first+=1
        }
    }
    subscript(_ index:Int)->CapturedFrame? {
        guard index>=first,index<=last else{return nil}
        let frame=slots[index % SpeechWire.capacity]
        return frame?.seq==index ? frame:nil
    }
}

struct Receipt {
    private(set) var through=0
    private(set) var duplicates=0
    private(set) var missing=0
    mutating func accept(_ seq:Int)->Bool {
        if seq<=through {duplicates+=1;return false}
        missing+=seq-through-1
        through=seq
        return true
    }
}

// Compare the entire backlog before resampling. Only pass/fail is logged.
struct RecoveryCheck {
    private var digest=SHA256()
    private var next:Int
    private let last:Int
    private let expected:Data
    private var valid=true
    static func manifest(_ history:History)->Data? {
        guard history.first<=history.last else{return nil}
        var sha=SHA256()
        for n in history.first...history.last {
            guard let frame=history[n] else{return nil}
            sha.update(data:frame.pcm)
        }
        return numbers(Double(history.first),Double(history.last))+Data(sha.finalize())
    }
    init?(_ message:Data) {
        guard message.count==48,let a=SpeechWire.sequence(value(message,0)),
              let b=SpeechWire.sequence(value(message,1)), a>0,b>=a,b-a<SpeechWire.capacity else{return nil}
        next=a;last=b;expected=Data(message.suffix(32))
    }
    mutating func consume(_ seq:Int,pcm:Data)->Bool? {
        if seq != next {valid=false}
        next=seq+1
        digest.update(data:pcm)
        guard seq>=last else{return nil}
        return valid && Data(digest.finalize())==expected
    }
}
