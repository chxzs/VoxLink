import Foundation
import Network
import CryptoKit

let streamType = "_promic._tcp"
let pairingType = "_promic-pair._tcp"
func network(_ peer: Bool = true) -> NWParameters {
    let p = parameters()
    p.includePeerToPeer = peer
    return p
}
func tag(_ context: String, _ data: Data, _ key: SymmetricKey) -> Data {
    Data(HMAC<SHA256>.authenticationCode(for: Data(context.utf8) + data, using: key))
}
func streamID(_ key: SymmetricKey) -> String {
    "PM-" + tag("ProMic discovery v1", Data(), key).prefix(12).map { String(format:"%02x", $0) }.joined()
}
func isDirect(_ name: String) -> Bool { name.hasPrefix("awdl") }
func interfaceName(_ c: NWConnection) -> String {
    guard let path = c.currentPath else { return "" }
    if let i = path.localEndpoint?.interface ?? path.remoteEndpoint?.interface { return i.name }
    return path.availableInterfaces.count == 1 ? path.availableInterfaces[0].name : ""
}
enum Route: String, CaseIterable {
    // Display order for the menu and console. Stored values and wire commands are explicit.
    case direct, auto, lan
    var title: String { switch self {
    case .auto: return "自动选择"
    case .direct: return "优先 Wi-Fi 直连"
    case .lan: return "仅局域网"
    }}
    func score(direct: Bool, times: [Double]) -> Double {
        let t = times.sorted()
        guard !t.isEmpty, self != .lan || !direct else { return .infinity }
        // Penalize spikes, prefer the lower median on networks of similar stability.
        return t[t.count/2] + 0.65 * (t.last! - t.first!) + (self == .direct && !direct ? 10000 : 0)
    }
}

// Each route must answer an authenticated probe before it is eligible.
// Probes cannot start microphone capture. Only the selected socket sends the stream proof.
func acceptStream(_ c: NWConnection, _ key: SymmetricKey, resume: ((Data) -> Void)? = nil, onAuth: @escaping (Data) -> Void) {
    let nonce = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    send(c, nonce)
    func step(_ n: Int) {
        read(c, 32) { request in
            if HMAC<SHA256>.isValidAuthenticationCode(request, authenticating: nonce, using: key) {
                onAuth(nonce)
            } else if let resume, request == tag("speech-v17",nonce,key) {
                resume(nonce)
            } else if n < 5 && request == tag("route \(n)", nonce, key) {
                send(c, tag("reply \(n)", nonce, key))
                step(n+1)
            } else { c.cancel() }
        }
    }
    step(0)
}

final class RoutePicker {
    let key: SymmetricKey
    let mode: Route
    private var browser: NWBrowser?
    private var sockets = [NWConnection]()
    private var attempted = Set<NWEndpoint>()
    private var options: [(NWConnection, Data, Bool, Double)] = []
    private var finished = false
    private var grace = false
    private var ready: ((NWConnection, Data, Bool) -> Void)?
    private var failed: (() -> Void)?
    init(_ key: SymmetricKey, _ mode: Route) { self.key = key; self.mode = mode }
    func begin(_ ready: @escaping (NWConnection, Data, Bool) -> Void, failed: @escaping () -> Void) {
        self.ready = ready
        self.failed = failed
        let browser = NWBrowser(for: .bonjour(type: streamType, domain: "local."),
                                using: network(mode != .lan))
        self.browser = browser
        let wanted = streamID(key)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self, !self.finished else { return }
            for result in results {
                guard case .service(let name, let type, let domain, _) = result.endpoint,
                    name == wanted || name.hasPrefix(wanted + " (") else { continue }
                for i in result.interfaces {
                    if self.mode == .lan && isDirect(i.name) { continue }
                    self.test(.service(name: name, type: type, domain: domain, interface: i))
                }
                if result.interfaces.isEmpty { self.test(result.endpoint) }
            }
        }
        browser.start(queue: q)
        q.asyncAfter(deadline: .now() + (mode == .direct ? 3.0 : 1.65)) { [weak self] in
            self?.grace = true
            self?.pick()
        }
        q.asyncAfter(deadline: .now() + 5) { [weak self] in self?.pick(final: true) }
    }
    private func test(_ endpoint: NWEndpoint) {
        guard attempted.count < 12, attempted.insert(endpoint).inserted else { return }
        let socket = NWConnection(to: endpoint, using: network(mode != .lan))
        sockets.append(socket)
        socket.stateUpdateHandler = { [weak self, weak socket] state in
            guard let self, let socket else { return }
            switch state {
            case .failed, .cancelled:
                self.options.removeAll { $0.0 === socket }
            default: break
            }
        }
        socket.start(queue: q)
        read(socket, 32) { [weak self] nonce in self?.sample(socket, nonce, []) }
    }
    private func sample(_ c: NWConnection, _ nonce: Data, _ times: [Double]) {
        guard !finished else { return }
        let n = times.count
        if n == 5 {
            let path = interfaceName(c)
            let direct = isDirect(path)
            if direct && mode == .lan { c.cancel(); return }
            let cost = mode.score(direct: direct, times: times)
            NSLog("VoxLink probe interface=%@ median=%.1f peak=%.1f", path, times.sorted()[2], times.max()!)
            options.append((c, nonce, direct, cost))
            pick()
            return
        }
        let t = now()
        send(c, tag("route \(n)", nonce, key))
        read(c, 32) { [weak self] response in
            guard let self, response == tag("reply \(n)", nonce, self.key) else { c.cancel(); return }
            let sample = (now()-t)*1000
            q.asyncAfter(deadline: .now()+0.025) { [weak self] in
                self?.sample(c, nonce, times + [sample])
            }
        }
    }
    func abort() {
        finished=true
        browser?.cancel();browser=nil
        for socket in sockets {socket.cancel()}
        sockets.removeAll();options.removeAll()
        ready=nil;failed=nil
    }
    private func pick(final: Bool = false) {
        guard !finished else { return }
        let direct = options.contains { $0.2 }
        guard final || grace || mode == .lan || (direct && (mode == .direct || options.contains { !$0.2 })) else { return }
        let best = options.min { $0.3 < $1.3 }
        guard final || best != nil else { return }
        finished = true
        browser?.cancel()
        browser = nil
        for c in sockets where c !== best?.0 { c.cancel() }
        sockets.removeAll()
        options.removeAll()
        if let (c, nonce, direct, _) = best {
            ready?(c, nonce, direct)
        } else { failed?() }
        ready = nil
        failed = nil
    }
}

extension Route {
    var command:UInt8 {
        switch self {case .auto:return 21;case .direct:return 22;case .lan:return 23}
    }
    init?(command:UInt8){
        guard let match=Self.allCases.first(where:{$0.command==command}) else{return nil}
        self=match
    }
}
