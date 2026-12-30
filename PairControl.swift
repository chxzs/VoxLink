import Foundation
import Network
import CryptoKit
import SystemConfiguration

enum ComputerLabel {
    static func clean(_ value:String?) -> String? {
        guard let value, value.utf8.count <= 512 else {return nil}
        let visible = value.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) &&
            !CharacterSet.newlines.contains($0) && !$0.properties.isBidiControl
        }
        let text = String(visible).trimmingCharacters(in:.whitespacesAndNewlines)
        return text.isEmpty ? nil : String(text.prefix(80))
    }

    static func local() -> String? {
        clean(SCDynamicStoreCopyComputerName(nil,nil) as String?)
    }
}

/// A paired peer can revoke its own pairing, even with audio paused. The
/// management endpoint cannot start capture, install a key or accept a new peer.
final class PairControl {
    static let type="_promic-ctl._tcp"
    enum Result:Equatable {case both, localOnly, localFailure, remoteFailure}
    let sender:Bool
    private let key:SymmetricKey
    private var listener:NWListener?
    private var browser:NWBrowser?
    private var inbound=[NWConnection]()
    private var clients=[NWConnection]()
    private var seen=Set<NWEndpoint>()
    private var complete:((Result)->Void)?
    private var removeLocal:()->Bool
    private var removed=false
    private var stopped=false
    var onPeerRemoval:()->Void={}
    var onFailure:()->Void={}
    // Keep the old control session alive only for bounded, in-memory retries.
    var timeout:Double=30
    var retryInterval:Double=3
    var onInput:((String?, @escaping (MicList)->Void)->Void)?
    private var inputClient:NWConnection?
    private var inputDone:((MicList?)->Void)?
    // Optional, authenticated metadata. Discovery and pairing never use these names.
    var localName:() -> String? = { nil }
    var onPeerName:((String)->Void)?
    private struct InputRequest:Codable {
        let selection:String?
        let computerName:String?
    }

    init(key:SymmetricKey,sender:Bool,remove:@escaping ()->Bool){
        self.key=key
        self.sender=sender
        self.removeLocal=remove
    }
    private static func challenge()->Data {
        SymmetricKey(size:.bits256).withUnsafeBytes{Data($0)}
    }
    private func stamp(_ verb:String,_ target:Bool,_ payload:Data)->Data {
        tag("ProMic revoke v1 "+verb+(target ? " to source" : " to sink"),payload,key)
    }
    private func name(for role:Bool)->String {
        let label=stamp("discovery",role,Data()).prefix(12).map{String(format:"%02x",$0)}.joined()
        return "PC-"+label
    }
    func start() {
        guard !stopped,listener==nil else{return}
        do {
            let service=try NWListener(using:network())
            listener=service
            service.service=NWListener.Service(name:name(for:sender),type:Self.type)
            service.newConnectionHandler={ [weak self] c in
                guard let self,!self.stopped,self.inbound.count<12 else{c.cancel();return}
                self.serve(c)
            }
            service.stateUpdateHandler={ [weak self] state in
                if case .failed = state {self?.onFailure()}
            }
            service.start(queue:q)
        } catch {onFailure()}
    }
    private func serve(_ c:NWConnection) {
        inbound.append(c)
        c.stateUpdateHandler={ [weak self,weak c] state in
            guard let self,let c else{return}
            switch state {
            case .failed,.cancelled: self.inbound.removeAll{$0===c}
            default: break
            }
        }
        c.start(queue:q)
        q.asyncAfter(deadline:.now()+9){[weak self,weak c] in
            guard let c else{return}
            c.cancel();self?.inbound.removeAll{$0===c}
        }
        let nonce=Self.challenge()
        send(c,nonce+self.stamp("challenge",sender,nonce))
        read(c,64){[weak self] request in
            guard let self,!self.stopped else {c.cancel();return}
            let transcript=nonce+request.prefix(32)
            if self.sender && !self.removed && request.suffix(32)==self.stamp("inputs",true,transcript) {
                self.handleInput(c,transcript)
                return
            }
            guard request.suffix(32)==self.stamp("forget",self.sender,transcript) else {c.cancel();return}
            let wasRemoved=self.removed
            if !wasRemoved {self.removed=self.removeLocal()}
            let reply=self.stamp(self.removed ? "deleted" : "failed",self.sender,transcript)
            c.send(content:reply,completion:.contentProcessed{_ in c.cancel()})
            if self.removed && !wasRemoved {
                self.onPeerRemoval()
                // Leave enough time for an acknowledgement on duplicate paths.
                q.asyncAfter(deadline:.now()+2){[self] in self.stop()}
            }
        }
    }
    func forget(_ completion:@escaping (Result)->Void) {
        guard !stopped,!removed,complete==nil else{return}
        guard removeLocal() else {completion(.localFailure);return}
        removed=true
        self.finishInput(nil)
        complete=completion
        attemptRemoval()
        q.asyncAfter(deadline:.now()+timeout){ [weak self] in self?.finish(.localOnly) }
    }
    private func attemptRemoval() {
        guard !stopped,complete != nil else{return}
        browser?.cancel()
        seen.removeAll()
        for c in clients {c.cancel()}
        clients.removeAll()
        let search=NWBrowser(for:.bonjour(type:Self.type,domain:"local."),using:network())
        browser=search
        search.stateUpdateHandler={ [weak self] state in
            if case .failed = state {self?.finish(.localOnly)}
        }
        search.browseResultsChangedHandler={ [weak self] results,_ in
            guard let self,!self.stopped else{return}
            let expected=self.name(for:!self.sender)
            for result in results {
                guard case .service(let label,let type,let domain,_) = result.endpoint,
                      label==expected || label.hasPrefix(expected+" (") else{continue}
                if result.interfaces.isEmpty {self.connect(result.endpoint)}
                for networkInterface in result.interfaces {
                    self.connect(.service(name:label,type:type,domain:domain,interface:networkInterface))
                }
            }
        }
        search.start(queue:q)
        q.asyncAfter(deadline:.now()+retryInterval) { [weak self] in self?.attemptRemoval() }
    }
    private func connect(_ endpoint:NWEndpoint){
        guard clients.count<10,seen.insert(endpoint).inserted else{return}
        let c=NWConnection(to:endpoint,using:network())
        clients.append(c)
        c.start(queue:q)
        read(c,64){[weak self] greeting in
            guard let self,!self.stopped else{c.cancel();return}
            let nonce=Data(greeting.prefix(32))
            let target = !self.sender
            guard greeting.suffix(32)==self.stamp("challenge",target,nonce) else{c.cancel();return}
            let attempt=Self.challenge()
            let transcript=nonce+attempt
            send(c,attempt+self.stamp("forget",target,transcript))
            read(c,32){ [weak self] ack in
                guard let self,!self.stopped else{return}
                if ack==self.stamp("deleted",target,transcript) {self.finish(.both)}
                else if ack==self.stamp("failed",target,transcript){self.finish(.remoteFailure)}
                else {c.cancel()}
            }
        }
    }
    private func finish(_ result:Result) {
        guard let callback=complete else{return}
        complete=nil
        stop()
        callback(result)
    }
    // Only an already paired receiver can list or choose a sender input. The
    // request and reply are bound to fresh per-connection challenges.
    private func packet<T:Encodable>(_ item:T,_ context:String,_ transcript:Data)->Data? {
        guard let payload=try? JSONEncoder().encode(item),
              let box=SpeechWire.seal(payload,"promic-input-v1-"+context,transcript,key),
              box.count<=32768 else{return nil}
        return withUnsafeBytes(of:UInt32(box.count).bigEndian){Data($0)}+box
    }
    private func unpack<T:Decodable>(_ c:NWConnection,_ context:String,_ transcript:Data,_ done:@escaping(T)->Void){
        read(c,4){[weak self] header in
            let size=Int(header.withUnsafeBytes{$0.loadUnaligned(as:UInt32.self).bigEndian})
            guard let self,(28...32768).contains(size) else{c.cancel();return}
            read(c,size){[weak self] box in
                guard let self,!self.stopped,!self.removed,
                      let raw=SpeechWire.open(box,"promic-input-v1-"+context,transcript,self.key),
                      let value=try? JSONDecoder().decode(T.self,from:raw) else{c.cancel();return}
                done(value)
            }
        }
    }
    private func handleInput(_ c:NWConnection,_ transcript:Data){
        unpack(c,"request",transcript){[weak self] (request:InputRequest) in
            guard let self,let apply=self.onInput, self.inbound.contains(where:{$0===c}) else{c.cancel();return}
            if let name=ComputerLabel.clean(request.computerName) {self.onPeerName?(name)}
            apply(request.selection) { [weak self] result in
                guard let self,!self.removed,!self.stopped else{c.cancel();return}
                var reply=result
                reply.computerName=self.localName()
                guard let response=self.packet(reply,"response",transcript) else{c.cancel();return}
                c.send(content:response,completion:.contentProcessed{_ in c.cancel()})
            }
        }
    }
    func input(_ selection:String?,done:@escaping(MicList?)->Void){
        guard !sender,!stopped,!removed else{done(nil);return}
        finishInput(nil)
        let endpoint=NWEndpoint.service(name:name(for:true),type:Self.type,domain:"local.",interface:nil)
        let c=NWConnection(to:endpoint,using:network())
        inputClient=c
        inputDone=done
        c.stateUpdateHandler={ [weak self,weak c] state in
            guard let self,let c,self.inputClient===c else{return}
            switch state {
            case .failed,.cancelled:self.finishInput(nil)
            default:break
            }
        }
        c.start(queue:q)
        q.asyncAfter(deadline:.now()+8){ [weak self,weak c] in
            guard let self,let c,self.inputClient===c else{return}
            self.finishInput(nil)
        }
        read(c,64){[weak self] greeting in
            guard let self,self.inputClient===c else{c.cancel();return}
            let nonce=Data(greeting.prefix(32)), attempt=Self.challenge()
            let transcript=nonce+attempt
            guard greeting.suffix(32)==self.stamp("challenge",true,nonce),
                  let request=self.packet(InputRequest(selection:selection,computerName:self.localName()),"request",transcript) else{c.cancel();return}
            send(c,attempt+self.stamp("inputs",true,transcript)+request)
            self.unpack(c,"response",transcript){ [weak self] (reply:MicList) in
                guard let self,self.inputClient===c else{return}
                if let name=ComputerLabel.clean(reply.computerName) {self.onPeerName?(name)}
                var list=reply
                list.computerName=nil
                self.finishInput(list)
            }
        }
    }
    private func finishInput(_ value:MicList?){
        let done=inputDone
        inputDone=nil
        inputClient?.cancel()
        inputClient=nil
        done?(value)
    }
    func stop(){
        stopped=true
        finishInput(nil)
        onInput=nil
        listener?.cancel();listener=nil
        browser?.cancel();browser=nil
        for c in clients+inbound {c.cancel()}
        clients.removeAll();inbound.removeAll();seen.removeAll()
        complete=nil
    }
}
