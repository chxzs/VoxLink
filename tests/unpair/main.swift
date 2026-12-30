import Foundation
import Network
import CryptoKit

var sessions=[PairControl]()
let stages:[(String,Bool,Bool,Bool,PairControl.Result)] = [
    ("Air initiates",false,true,true,.both),
    ("Pro initiates",true,true,true,.both),
    ("offline",false,false,true,.localOnly),
    ("remote disk failure",true,true,false,.remoteFailure)
]
func run(_ index:Int){
    sessions.forEach{$0.stop()};sessions.removeAll()
    if index == stages.count {
        let link=PairControl(key:SymmetricKey(size:.bits256),sender:false,remove:{false})
        link.forget{ r in precondition(r == .localFailure);print("PASS local disk failure");exit(0)}
        return
    }
    let (title,role,online,canRemove,expected)=stages[index]
    let secret=SymmetricKey(size:.bits256)
    var first=0,second=0,other=0,notified=0
    let a=PairControl(key:secret,sender:role,remove:{first+=1;return true})
    let b=PairControl(key:secret,sender:!role,remove:{second+=1;return canRemove})
    let stranger=PairControl(key:SymmetricKey(size:.bits256),sender:!role,remove:{other+=1;return true})
    b.onPeerRemoval={notified+=1}
    sessions=[a,b,stranger]
    a.start()
    if online {b.start()}
    stranger.start()
    a.timeout=online ? 6 : 1.1
    q.asyncAfter(deadline:.now()+0.45){
        a.forget{r in
            guard r==expected, first==1, other==0, notified==(expected == .both ? 1 : 0),
                  online ? second>0 : second==0, !canRemove || second<2 else {
                print("FAIL",title,r,first,second,other,notified);exit(1)
            }
            print("PASS",title,r,"unrelated unaffected")
            q.asyncAfter(deadline:.now()+0.15){run(index+1)}
        }
    }
}
q.asyncAfter(deadline:.now()+30){print("timeout");exit(1)}
run(0)
dispatchMain()
