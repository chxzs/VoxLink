import AVFoundation
import CoreAudio

enum InputDevices {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static func address(_ selector:AudioObjectPropertySelector, input:Bool=false) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector:selector,mScope:input ? kAudioDevicePropertyScopeInput : kAudioObjectPropertyScopeGlobal,mElement:0)
    }
    static func number(_ device:AudioObjectID,_ selector:AudioObjectPropertySelector) -> UInt32 {
        var p=address(selector), n:UInt32=4, value:UInt32=0
        return AudioObjectGetPropertyData(device,&p,0,nil,&n,&value)==noErr ? value : 0
    }
    static func string(_ device:AudioObjectID,_ selector:AudioObjectPropertySelector) -> String? {
        var p=address(selector), n=UInt32(MemoryLayout<CFString>.size)
        var value:Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(device,&p,0,nil,&n,&value)==noErr else{return nil}
        return value?.takeRetainedValue() as String?
    }
    static func list(selection:String) -> MicList {
        var p=address(kAudioHardwarePropertyDevices), size:UInt32=0
        var result=MicList(selection:selection)
        guard AudioObjectGetPropertyDataSize(system,&p,0,nil,&size)==noErr,size>=4 else{return result}
        var devices=[AudioDeviceID](repeating:0,count:Int(size)/4)
        guard AudioObjectGetPropertyData(system,&p,0,nil,&size,&devices)==noErr else{return result}
        let defaultID=number(system,kAudioHardwarePropertyDefaultInputDevice)
        for d in devices where d != 0 {
            var streams=address(kAudioDevicePropertyStreams,input:true), n:UInt32=0
            guard AudioObjectGetPropertyDataSize(d,&streams,0,nil,&n)==noErr,n>=4,
                  number(d,kAudioDevicePropertyDeviceIsAlive) != 0,
                  let uid=string(d,kAudioDevicePropertyDeviceUID),!uid.isEmpty,
                  let name=string(d,kAudioObjectPropertyName), !name.isEmpty else {continue}
            // No loopback devices in the menu. Follow system default even if it is virtual.
            if d==defaultID { result.systemID=uid }
            let transport=number(d,kAudioDevicePropertyTransportType)
            if transport==kAudioDeviceTransportTypeVirtual && d != defaultID {continue}
            if uid=="BlackHole2ch_UID" {continue}
            if !result.choices.contains(where:{$0.id==uid}) {
                result.choices.append(MicChoice(id:uid,name:name))
            }
        }
        return result
    }
    static func observe(_ changed:@escaping ()->Void) {
        for selector in [kAudioHardwarePropertyDefaultInputDevice,kAudioHardwarePropertyDevices] {
            var p=address(selector)
            AudioObjectAddPropertyListenerBlock(system,&p,DispatchQueue.main){_,_ in changed()}
        }
    }
}

// Queue lifecycle, Core Audio callbacks, and UI must never wait on one another.
final class InputCapture: @unchecked Sendable {
    private static let lifecycle = DispatchQueue(label:"VoxLink.capture.lifecycle",qos:.userInitiated)
    private let callbacks = DispatchQueue(label:"VoxLink.capture.buffers",qos:.userInitiated)
    private var queue: AudioQueueRef? // lifecycle queue only
    private let lock=NSLock()
    private var cancelled=false
    private var stopped:Bool { lock.withLock { cancelled } }
    private(set) var running=false // main queue only
    let device:String
    init(device:String) {self.device=device}

    func stop() {
        lock.withLock { cancelled=true }
        running=false
        Self.lifecycle.async { [self] in dispose() }
    }
    private func dispose() {
        if let queue {
            self.queue=nil
            AudioQueueDispose(queue,true)
        }
    }
    func start(deliver:@escaping(Data)->Void, completion:@escaping(Bool)->Void) {
        Self.lifecycle.async { [self] in
            guard !stopped else{return}
            let ok=open(deliver)
            if !ok || stopped {dispose()}
            DispatchQueue.main.async { [self] in
                guard !stopped else{return}
                running=ok
                completion(ok)
            }
        }
    }
    private func open(_ deliver:@escaping(Data)->Void)->Bool {
        var format=audioFormat(1)
        var ref:AudioQueueRef?
        let result=AudioQueueNewInputWithDispatchQueue(&ref,&format,0,callbacks) { [weak self] source,buf,_,_,_ in
            guard let self,!self.stopped else{return}
            let pcm=Data(bytes:buf.pointee.mAudioData,count:Int(buf.pointee.mAudioDataByteSize))
            AudioQueueEnqueueBuffer(source,buf,0,nil)
            guard !pcm.isEmpty else{return}
            DispatchQueue.main.async { [weak self] in
                guard let self,!self.stopped else{return}
                deliver(pcm)
            }
        }
        guard result==noErr,let ref else{return false}
        queue=ref
        if !device.isEmpty {
            let uid=device as CFString
            var pointer=Unmanaged.passUnretained(uid)
            let status=withExtendedLifetime(uid) {
                AudioQueueSetProperty(ref,kAudioQueueProperty_CurrentDevice,&pointer,UInt32(MemoryLayout<CFString>.size))
            }
            guard status==noErr else{return false}
        }
        for _ in 0..<8 {
            var buf:AudioQueueBufferRef?
            guard AudioQueueAllocateBuffer(ref,960,&buf)==noErr,let b=buf,
                  AudioQueueEnqueueBuffer(ref,b,0,nil)==noErr else{return false}
        }
        return !stopped && AudioQueueStart(ref,nil)==noErr
    }
}
