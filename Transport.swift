import Foundation
import Network
import CryptoKit
import AVFoundation
let port:NWEndpoint.Port=49381
let q=DispatchQueue.main
func now()->Double {ProcessInfo.processInfo.systemUptime}
func parameters()->NWParameters{
 let tcp=NWProtocolTCP.Options();tcp.noDelay=true
 let p=NWParameters(tls:nil,tcp:tcp);p.serviceClass = .interactiveVoice
 return p
}
func send(_ c:NWConnection,_ d:Data){
 c.send(content:d,completion:.contentProcessed{if $0 != nil {c.cancel()}})
}
func read(_ c:NWConnection,_ n:Int,_ done:@escaping(Data)->Void){
 c.receive(minimumIncompleteLength:n,maximumLength:n){d,_,_,_ in
 guard let d=d,d.count==n else {c.cancel();return};done(d)
 }
}
func numbers(_ a:Double...)->Data{a.withUnsafeBytes{Data($0)}}
func value(_ d:Data,_ index:Int)->Double{d.withUnsafeBytes{$0.loadUnaligned(fromByteOffset:index*8,as:Double.self)}}
func audioFormat(_ chans:UInt32)->AudioStreamBasicDescription {
 AudioStreamBasicDescription(mSampleRate:24000,mFormatID:kAudioFormatLinearPCM,mFormatFlags:kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,mBytesPerPacket:2*chans,mFramesPerPacket:1,mBytesPerFrame:2*chans,mChannelsPerFrame:chans,mBitsPerChannel:16,mReserved:0)
}
func level(_ raw:Data)->Double {
 raw.withUnsafeBytes{p in
 var peak=0
 for j in stride(from:0,to:p.count,by:2){peak=max(peak,abs(Int(p.loadUnaligned(fromByteOffset:j,as:Int16.self))))}
 return max(-90,20*log10(Double(peak)/32768))
 }
}
