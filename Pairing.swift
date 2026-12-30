import SwiftUI
import CryptoKit
import Network

// Public labels identify offers, never credentials. The verification number is
// displayed only on the two endpoints after both public keys have been fixed.
final class Comparison {
    private let privateKey = Curve25519.KeyAgreement.PrivateKey()
    var share: Data { privateKey.publicKey.rawRepresentation }
    var commitment: Data { Data(SHA256.hash(data: share)) }
    func derive(_ theirs: Data, commitment: Data, sender: Bool) throws -> (SymmetricKey, String) {
        guard Data(SHA256.hash(data: theirs)) == commitment, theirs != share else { throw CocoaError(.fileReadCorruptFile) }
        let peer = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: theirs)
        let secret = try privateKey.sharedSecretFromKeyAgreement(with: peer)
        let transcript = sender ? share + theirs : theirs + share
        let result = secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: transcript,
            sharedInfo: Data("ProMic pairing v1".utf8), outputByteCount: 32)
        let value = tag("verify", transcript, result).prefix(4).reduce(UInt64(0)) { $0 * 256 + UInt64($1) }
        return (result, String(format: "%06d", Int(value % 1000000)))
    }
}

final class PairFlow: ObservableObject {
    // Preserve the Bonjour service name for discovery by older builds.
    static func displayOffer(_ service:String)->String {
        "VoxLink-" + service.suffix(6)
    }
    @Published var notice=""
    @Published var offer = ""
    @Published var code = ""
    @Published var choices: [String] = []
    @Published var status = "两台 Mac 分别选择共享和接收。"
    @Published var busy = false
    @Published var approved = false
    private var remoteApproved = false
    private var advertising: NWListener?
    private var browsing: NWBrowser?
    private var connection: NWConnection?
    private var candidate: SymmetricKey?
    private var deadline: DispatchWorkItem?
    private var asSender = false
    private var committing = false
    private var endpoints = [String:NWEndpoint]()
    var onPaired: ((SymmetricKey, Bool) throws -> Void)?
    func stop(_ message: String = "已取消，可重新配对。") {
        deadline?.cancel()
        deadline = nil
        advertising?.cancel()
        advertising = nil
        browsing?.cancel()
        browsing = nil
        connection?.cancel()
        connection = nil
        endpoints.removeAll()
        choices = []
        offer = ""
        code = ""
        approved = false
        remoteApproved = false
        candidate = nil
        committing = false
        busy = false
        status = message
    }
    func begin(sender: Bool) {
        guard !busy else { return }
        stop()
        busy = true
        asSender = sender
        let timer = DispatchWorkItem { [weak self] in self?.stop("配对已超时，请重试。") }
        deadline = timer
        q.asyncAfter(deadline: .now()+120, execute: timer)
        if sender {
            do {
                let listener = try NWListener(using: network())
                advertising = listener
                let service = "ProMic-" + String(UUID().uuidString.prefix(6))
                offer = Self.displayOffer(service)
                status = "在另一台 Mac 上点「接收音频」，选择这里的设备编号。"
                listener.service = NWListener.Service(name: service, type: pairingType)
                listener.stateUpdateHandler = { [weak self, weak listener] state in
                    guard let self, let listener, self.advertising === listener else { return }
                    if case .failed = state { self.stop("无法发布配对请求，请检查本地网络权限。") }
                }
                listener.newConnectionHandler = { [weak self, weak listener] c in
                    guard let self, let listener, self.advertising === listener,
                          self.connection == nil else { c.cancel(); return }
                    self.attach(c)
                }
                listener.start(queue: q)
            } catch { stop("无法开始配对。") }
        } else {
            status = "请在另一台 Mac 上选择「共享麦克风」。"
            let browser = NWBrowser(for: .bonjour(type: pairingType, domain: "local."), using: network())
            browsing = browser
            browser.browseResultsChangedHandler = { [weak self, weak browser] results, _ in
                guard let self, let browser, self.browsing === browser else { return }
                self.endpoints.removeAll()
                for r in results {
                    guard case .service(let label, _, _, _) = r.endpoint,
                          label.range(of: "^ProMic-[0-9A-F]{6}$", options: .regularExpression) != nil else { continue }
                    self.endpoints[Self.displayOffer(label)] = r.endpoint
                }
                self.choices = self.endpoints.keys.sorted()
                if self.connection==nil {self.status=self.choices.isEmpty ? "请在另一台 Mac 上选择「共享麦克风」。" : "选择与共享端显示一致的设备编号。"}
            }
            browser.stateUpdateHandler = { [weak self, weak browser] state in
                guard let self, let browser, self.browsing === browser else { return }
                if case .failed = state { self.stop("搜索失败，请检查本地网络权限。") }
            }
            browser.start(queue: q)
        }
    }
    func select(_ name: String) {
        guard let endpoint = endpoints[name], !asSender, busy, connection == nil else { return }
        attach(NWConnection(to: endpoint, using: network()))
    }
    private func attach(_ c: NWConnection) {
        connection = c
        browsing?.cancel()
        browsing = nil
        choices = []
        offer = ""
        status = "正在建立配对…"
        let comparison = Comparison()
        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self, let c, self.connection === c else { return }
            switch state {
            case .failed, .cancelled: self.stop("对方已取消或连接中断。")
            default: break
            }
        }
        c.start(queue: q)
        send(c, comparison.commitment)
        read(c,32) { [weak self] digest in
            guard let self, self.connection === c else { return }
            send(c, comparison.share)
            read(c,32) { [weak self] publicKey in
                guard let self, self.connection === c else { return }
                do {
                    let (result, digits) = try comparison.derive(publicKey, commitment: digest, sender: self.asSender)
                    self.candidate = result
                    self.code = digits
                    self.status = "核对两台 Mac 的六位数。不同或不认识对方，请取消。"
                    read(c,32) { [weak self] proof in
                        guard let self, self.connection === c else { return }
                        guard proof == tag(self.asSender ? "accept receiver" : "accept sender", Data(), result)
                        else { self.stop("配对未通过。"); return }
                        self.remoteApproved = true
                        self.finishIfReady()
                    }
                } catch { self.stop("无法核对设备，请重试。") }
            }
        }
    }
    func accept() {
        guard let c = connection, let key = candidate, !approved else { return }
        approved = true
        status = "等待另一台 Mac 确认…"
        send(c, tag(asSender ? "accept sender" : "accept receiver", Data(), key))
        finishIfReady()
    }
    private func finishIfReady() {
        guard approved, remoteApproved, !committing, let key = candidate, let c = connection else { return }
        committing = true
        send(c,tag(asSender ? "ready sender" : "ready receiver", Data(), key))
        read(c,32) { [weak self] ack in
            guard let self, self.connection === c else { return }
            guard ack == tag(self.asSender ? "ready receiver" : "ready sender", Data(), key) else {
                self.stop("配对未通过。");return
            }
            do {
                try self.onPaired?(key, self.asSender)
                self.stop("已配对。")
            } catch { self.stop("无法保存配对信息，请重试。") }
        }
    }
}
let pairing = PairFlow()
