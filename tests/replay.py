"""Exercise production Swift buffering and resampling. No audio devices, sockets or real secrets."""
from pathlib import Path
import subprocess,sys,tempfile
def run(root):
 r=(root/'receiver.swift').read_text()
 t=(root/'Transport.swift').read_text()
 # Replace only hardware actions and telemetry. Feed simulated arrival times
 # through the receiver's actual packet handling and PCM buffer fill functions.
 s='''import Foundation
import AudioToolbox
var clock=10.0
func now()->Double{clock}
let complete=false
struct SpeechWire {static let capacity=3000}
var ready=false, tick=0.0, started=true
var playedIDs=[Int](), fillMS=[Double](), resets=0, stopped=false
func finish()->Never{print("DISCONNECTED");exit(0)}
func start(){started=true}
func resetOutput(){resets+=1;playing=false;packets=[];rebuffer=false;lastReturn=now();lastQueued=now();minOffset = .infinity;prevOffset = .infinity}
'''+t[t.index('func numbers'):t.index('func audioFormat')]+t[t.index('func level'):]
 if "var rebuffer" not in r: s=s.replace("rebuffer=false;","playSince=0;")
 if "lastQueued" not in r:s=s.replace("lastQueued=now();","")
 s+=(root/'BufferMode.swift').read_text()
 s+=r[r.index('let lock='):r.index('func stopQueue(')]
 f=r[r.index('func fill('):r.index('func start()')]
 f=f.replace('func fill(_ queue:AudioQueueRef,_ b:AudioQueueBufferRef){','func render(){let b=audio')
 f=f.replace('if AudioQueueEnqueueBuffer(queue,b,0,nil) != noErr {\n    lock.lock();outputGaps+=1;lock.unlock()\n }','''let id=Int(p[0])
 if id != 0 {playedIDs.append(id);fillMS.append((clock-sendTimes[id-1])*1000)}
 let len=Double(b.pointee.mAudioDataByteSize)/4
 tick+=len/48000
 ''')
 s+='''
let ptr=UnsafeMutableRawPointer.allocate(byteCount:4096,alignment:16)
var audio=UnsafeMutablePointer<AudioQueueBuffer>.allocate(capacity:1)
audio.initialize(to:AudioQueueBuffer(mAudioDataBytesCapacity:4096,mAudioData:ptr,mAudioDataByteSize:0,mUserData:nil,mPacketDescriptionCapacity:0,mPacketDescriptions:nil,mPacketDescriptionCount:0))
var sendTimes=[Double]()
'''+f
 f=r[r.index('func play('):r.index('func next(')]
 f=f[:f.index('  guard let queue=aq')] + '''  tick=clock;render();let second=tick;render();tick=second;playing=true
 }
}
'''
 if 'let marker=' in f:
  f=f[:f.index('   let marker=')]+'   finish()\n'+f[f.index('  }\n }\n lock.lock()',f.index('   let marker=')):]
 s+=f+'''
let kind=CommandLine.arguments[1]
let times=try String(contentsOfFile:CommandLine.arguments[2],encoding:.utf8).split(separator:"\\n").compactMap{Double($0)}
let total=kind=="trace" ? times.count : 3000
var arrival=clock
for j in 0..<total {
 if kind=="switch" && j % 400 == 0 {
    let desired=BufferMode.allCases[(j/400)%3]
    let before=packets.count
    changeBuffer(desired)
    precondition(floorTarget==desired.minimum && before==packets.count && target>=floorTarget)
 }
 let stamp=10+Double(j)*0.02
 sendTimes.append(stamp)
 let delay=kind=="stall" && j==900 ? 850.0 : kind=="long" && j==1000 ? 1500.0 : kind=="trace" ? times[j] : kind=="burst" && j%500==200 ? 220.0 : kind=="wide" && j%600==350 ? 340.0 : kind=="jitter" && j%200==100 ? 150.0 : 0
 arrival=max(arrival,stamp+delay/1000)
 while playing && tick<arrival-0.0000001{clock=tick;render()}
 clock=arrival
 let value:Int16=kind=="pause" && j%150>=40 ? 0:Int16(j+1)
 let frame=Array(repeating:value,count:480).withUnsafeBytes{Data($0)}
 play(numbers(stamp,10)+frame,Data(),0,16)
}
for _ in 0..<125 {if packets.isEmpty || !playing {break};clock=tick;render()}
let expected=(0..<total).filter{kind != "pause" || $0%150<40}.map{$0+1}
print(kind,"drops",drops,"blank_frames",starved,"resets",resets,"sequence_ok",expected==playedIDs,"median_ms",Int(fillMS.sorted()[fillMS.count/2]))
'''
 with tempfile.TemporaryDirectory() as tmp:
  tmp=Path(tmp)
  (tmp/'main.swift').write_text(s)
  # A deterministic 60-second trace, independent of local audio and logs.
  delays = (6, 8, 5, 13, 5, 9, 19, 7, 6, 10)
  (tmp/'delta.txt').write_text('\n'.join(str(delays[i%len(delays)]) for i in range(3000)))
  subprocess.run(['swiftc','-suppress-warnings','-O',tmp/'main.swift','-o',tmp/'replay'],check=True)
  levels=[]
  for mode in ('low','balanced','stable'):
   for kind in ('steady','trace','jitter','burst','wide','pause','stall','long','switch'):
    result=subprocess.check_output([tmp/'replay',kind,tmp/'delta.txt','--buffer='+mode],text=True)
    print(mode,result.strip())
    assert "sequence_ok true" in result and "drops 0 " in result
    if kind in ("steady","trace","pause","switch"):assert "blank_frames 0 " in result
    if kind=="steady": levels.append(int(result.split()[-1]))
  assert levels[0]<levels[1]<levels[2], levels
if __name__=='__main__':run(Path(__file__).resolve().parents[1])
