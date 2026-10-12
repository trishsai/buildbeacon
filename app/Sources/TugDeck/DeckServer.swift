import Foundation
import Network
import TugCore

/// A small HTTP/1.1 + Server-Sent Events server for the deck.
/// Loopback only unless the local network is switched on. Plain HTTP: no TLS.
public final class DeckServer: @unchecked Sendable {
    public typealias StateProvider = (DeckAudience) -> DeckState
    public typealias Performer = (DeckAction, DeckAudience) -> DeckReply

    static let maxHeader = 8192, maxBody = 4096, maxConnections = 32, maxStreams = 8, badTokenLimit = 10

    private let home: URL, assets: URL
    private let callbackQueue: DispatchQueue
    private let stateProvider: StateProvider, performer: Performer
    private let queue = DispatchQueue(label: "sleevetug.deck")

    // Everything below belongs to `queue`.
    private var listener: NWListener?
    private var lan = false
    private var port: UInt16 = 0
    private var localToken = ""
    private var pairToken = ""
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private struct Stream { let connection: NWConnection; let audience: DeckAudience; var last: DeckState?; var unsent = 0 }
    private var streams: [ObjectIdentifier: Stream] = [:]
    private var heartbeat: DispatchSourceTimer?
    private var badTokens: [String: (tokens: Set<String>, since: Date)] = [:]
    private var blocked: [String: Date] = [:]

    /// Called on the callback queue when a browser or plugin connects or leaves.
    public var onClientsChange: ((Int) -> Void)?

    public init(home: URL, assets: URL, callbackQueue: DispatchQueue = .main, state: @escaping StateProvider, perform: @escaping Performer) {
        self.home = home; self.assets = assets; self.callbackQueue = callbackQueue
        self.stateProvider = state; self.performer = perform
    }

    static func newToken() -> String {
        var g = SystemRandomNumberGenerator()
        return (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max, using: &g)) }.joined()
    }

    private var infoURL: URL { home.appendingPathComponent("deck.json") }
    private var pairingURL: URL { home.appendingPathComponent("deck-pairing.json") }

    public struct Info: Codable, Sendable { public var port: UInt16; public var token: String; public var pid: Int32; public var version: String }

    public var localAccess: (port: UInt16, token: String) { queue.sync { (port, localToken) } }
    public var pairingToken: String { queue.sync { pairToken } }
    public var streamCount: Int { queue.sync { streams.count } }

    // MARK: lifecycle

    /// Tries `preferredPort`, then any free port.
    public func start(port preferred: UInt16, lan: Bool, completion: @escaping (Result<UInt16, Error>) -> Void) {
        queue.async {
            self.teardown()
            self.lan = lan
            self.localToken = Self.newToken()
            self.pairToken = lan ? self.loadPairing() : ""
            self.listen(preferred, retry: preferred != 0, completion)
        }
    }

    private func listen(_ wanted: UInt16, retry: Bool, _ completion: @escaping (Result<UInt16, Error>) -> Void) {
        let fail = { (error: Error) in
            if retry { self.listen(0, retry: false, completion) }
            else { self.callbackQueue.async { completion(.failure(error)) } }
        }
        do {
            let params = NWParameters.tcp
            let port = wanted == 0 ? NWEndpoint.Port.any : NWEndpoint.Port(rawValue: wanted)!
            let l: NWListener
            if lan {
                l = try NWListener(using: params, on: port)
            } else {
                params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
                l = try NWListener(using: params)
            }
            listener = l
            var settled = false
            l.stateUpdateHandler = { [weak self, weak l] state in
                guard let self, let l, self.listener === l else { return }
                switch state {
                case .ready where !settled:
                    settled = true
                    self.port = l.port?.rawValue ?? 0
                    do { try self.writeInfo() } catch { self.teardown(); self.callbackQueue.async { completion(.failure(error)) }; return }
                    self.startHeartbeat()
                    let p = self.port
                    self.callbackQueue.async { completion(.success(p)) }
                case .failed(let error) where !settled:
                    settled = true
                    l.cancel(); self.listener = nil
                    fail(error)
                case .waiting(let error) where !settled:
                    settled = true
                    l.cancel(); self.listener = nil
                    fail(error)
                default: break
                }
            }
            l.newConnectionHandler = { [weak self] c in self?.accept(c) }
            l.start(queue: queue)
        } catch {
            fail(error)
        }
    }

    public func stop() { queue.sync { teardown() } }

    private func teardown() {
        heartbeat?.cancel(); heartbeat = nil
        listener?.cancel(); listener = nil
        connections.values.forEach { $0.cancel() }
        connections = [:]; streams = [:]
        if let d = try? Data(contentsOf: infoURL), let i = try? JSONDecoder().decode(Info.self, from: d), i.token == localToken {
            unlink(infoURL.path)
        }
        port = 0
    }

    private func writePrivate(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let tmp = home.appendingPathComponent(".tmp-deck-\(UUID().uuidString.prefix(8))")
        guard FileManager.default.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]),
              rename(tmp.path, url.path) == 0 else {
            unlink(tmp.path)
            throw TugError.message("Could not write \(url.path)")
        }
    }

    private func writeInfo() throws {
        try writePrivate(try JSONEncoder().encode(Info(port: port, token: localToken, pid: getpid(), version: TugVersion.string)), to: infoURL)
    }

    /// Paired devices stay paired across restarts until revoked.
    private func loadPairing() -> String {
        if let d = try? Data(contentsOf: pairingURL), let j = try? JSONDecoder().decode([String: String].self, from: d),
           let t = j["token"], t.count == 64 { return t }
        let t = Self.newToken()
        try? writePrivate((try? JSONEncoder().encode(["token": t])) ?? Data(), to: pairingURL)
        return t
    }

    /// Every paired device has to pair again.
    public func revokePairing() {
        queue.sync {
            unlink(pairingURL.path)
            pairToken = lan ? loadPairing() : ""
            for (key, s) in streams where s.audience == .lan { s.connection.cancel(); streams[key] = nil }
        }
    }

    // MARK: connections

    private func accept(_ c: NWConnection) {
        guard connections.count < Self.maxConnections, let peer = Peer(c.endpoint), peer.isLoopback || (lan && peer.isPrivate) else {
            c.cancel(); return
        }
        let key = ObjectIdentifier(c)
        connections[key] = c
        c.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.drop(key)
            default: break
            }
        }
        c.start(queue: queue)
        let deadline = DispatchWorkItem { [weak self] in
            guard let self, self.streams[key] == nil else { return }
            c.cancel(); self.drop(key)
        }
        queue.asyncAfter(deadline: .now() + 10, execute: deadline)
        read(c, peer, Data())
    }

    private func drop(_ key: ObjectIdentifier) {
        connections[key] = nil
        if streams.removeValue(forKey: key) != nil { clientsChanged() }
    }

    private func clientsChanged() {
        let n = streams.count
        callbackQueue.async { self.onClientsChange?(n) }
    }

    private func read(_ c: NWConnection, _ peer: Peer, _ soFar: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: Self.maxHeader) { [weak self] data, _, done, error in
            guard let self else { return }
            var buffer = soFar
            if let data { buffer.append(data) }
            switch HTTPRequest.parse(buffer, maxHeader: Self.maxHeader, maxBody: Self.maxBody) {
            case .complete(let request): self.route(request, c, peer)
            case .reject(let status): self.reply(c, status)
            case .incomplete:
                if done || error != nil { c.cancel(); self.drop(ObjectIdentifier(c)) } else { self.read(c, peer, buffer) }
            }
        }
    }

    // MARK: routing

    private static let files = ["/": ("index.html", "text/html; charset=utf-8"), "/deck.css": ("deck.css", "text/css; charset=utf-8"),
                                "/deck.js": ("deck.js", "text/javascript; charset=utf-8"), "/keyface.js": ("keyface.js", "text/javascript; charset=utf-8")]

    private func route(_ r: HTTPRequest, _ c: NWConnection, _ peer: Peer) {
        guard allowedHost(r.headers["host"], peer: peer) else { return reply(c, 421) }
        if let (name, type) = Self.files[r.path] {
            guard r.method == "GET" else { return reply(c, 405) }
            guard let data = try? Data(contentsOf: assets.appendingPathComponent(name)) else { return reply(c, 404) }
            return reply(c, 200, type: type, body: data)
        }
        let method = ["/api/state": "GET", "/api/events": "GET", "/api/action": "POST"][r.path]
        guard let method else { return reply(c, 404) }
        guard r.method == method else { return reply(c, 405) }

        let ip = peer.address, now = Date()
        if let until = blocked[ip], until > now { return reply(c, 429) }
        let header = r.headers["authorization"] ?? ""
        let token = header.hasPrefix("Bearer ") ? String(header.dropFirst(7)) : ""
        // Both comparisons always run.
        let isLocal = Self.same(token, localToken) && peer.isLoopback
        let isPaired = Self.same(token, pairToken) && lan
        guard isLocal || isPaired else {
            if !token.isEmpty { noteBadToken(token, from: ip, now: now) }
            return reply(c, 401)
        }
        let audience: DeckAudience = isLocal ? .local : .lan

        switch r.path {
        case "/api/state":
            callbackQueue.async {
                let data = self.encode(self.stateProvider(audience))
                self.queue.async { self.reply(c, 200, type: "application/json", body: data) }
            }
        case "/api/events":
            openStream(c, audience)
        default:
            if let origin = r.headers["origin"], origin != "http://\(r.headers["host"] ?? "")" { return reply(c, 403) }
            guard r.headers["content-type"]?.lowercased().hasPrefix("application/json") == true else { return reply(c, 415) }
            guard let action = try? JSONDecoder().decode(DeckAction.self, from: r.body) else { return reply(c, 400) }
            callbackQueue.async {
                let result = self.performer(action, audience)
                let data = (try? JSONEncoder().encode(result)) ?? Data()
                self.queue.async { self.reply(c, result.ok ? 200 : 409, type: "application/json", body: data) }
            }
        }
    }

    /// Guards against DNS rebinding: the page must have been opened by an address that is really this Mac.
    private func allowedHost(_ host: String?, peer: Peer) -> Bool {
        guard let host = host?.lowercased(), let colon = host.lastIndex(of: ":"), UInt16(host[host.index(after: colon)...]) == port else { return false }
        let name = String(host[..<colon])
        if peer.isLoopback && ["127.0.0.1", "localhost", "[::1]"].contains(name) { return true }
        return lan && LocalNetwork.names().contains(name)
    }

    static func same(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        var difference = x.count ^ y.count
        for i in 0..<y.count { difference |= Int(y[i] ^ (i < x.count ? x[i] : 0)) }
        return difference == 0 && !y.isEmpty
    }

    /// Ten different wrong tokens in a minute blocks the address for a minute. One stale client retrying
    /// its old token counts once, so it cannot lock the others out.
    private func noteBadToken(_ token: String, from ip: String, now: Date) {
        var entry = badTokens[ip] ?? ([], now)
        if now.timeIntervalSince(entry.since) > 60 { entry = ([], now) }
        entry.tokens.insert(String(token.prefix(80)))
        if entry.tokens.count >= Self.badTokenLimit { blocked[ip] = now.addingTimeInterval(60); entry = ([], now) }
        badTokens[ip] = entry
        if badTokens.count > 256 { badTokens = [:] }
    }

    // MARK: responses

    private static let reasons = [200: "OK", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found",
                                  405: "Method Not Allowed", 409: "Conflict", 413: "Content Too Large", 415: "Unsupported Media Type",
                                  421: "Misdirected Request", 429: "Too Many Requests", 431: "Request Header Fields Too Large", 503: "Service Unavailable"]

    private static let security = """
    Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'\r
    X-Content-Type-Options: nosniff\r
    X-Frame-Options: DENY\r
    Referrer-Policy: no-referrer\r
    Cross-Origin-Resource-Policy: same-origin\r
    Cache-Control: no-store\r

    """

    private func reply(_ c: NWConnection, _ status: Int, type: String = "text/plain; charset=utf-8", body: Data? = nil) {
        let body = body ?? Data("\(Self.reasons[status] ?? "Error")\n".utf8)
        var out = Data("HTTP/1.1 \(status) \(Self.reasons[status] ?? "Error")\r\n\(Self.security)Content-Type: \(type)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
        out.append(body)
        c.send(content: out, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
            c.cancel(); self?.drop(ObjectIdentifier(c))
        })
    }

    private func encode(_ state: DeckState) -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(state)) ?? Data("{}".utf8)
    }

    // MARK: event stream

    private func openStream(_ c: NWConnection, _ audience: DeckAudience) {
        guard streams.count < Self.maxStreams else { return reply(c, 503) }
        let key = ObjectIdentifier(c)
        streams[key] = Stream(connection: c, audience: audience)
        clientsChanged()
        let head = "HTTP/1.1 200 OK\r\n\(Self.security)Content-Type: text/event-stream\r\nConnection: keep-alive\r\n\r\n"
        c.send(content: Data(head.utf8), completion: .contentProcessed { _ in })
        watchForClose(c)
        callbackQueue.async {
            let state = self.stateProvider(audience)
            self.queue.async { self.push(state, to: key) }
        }
    }

    private func watchForClose(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 512) { [weak self] _, _, done, error in
            if done || error != nil { c.cancel(); self?.drop(ObjectIdentifier(c)) } else { self?.watchForClose(c) }
        }
    }

    private func push(_ state: DeckState, to key: ObjectIdentifier) {
        guard var s = streams[key], s.last != state.withoutClocks else { return }
        s.last = state.withoutClocks
        streams[key] = s
        var data = Data("data: ".utf8)
        data.append(encode(state))
        data.append(Data("\n\n".utf8))
        send(data, to: key)
    }

    private func send(_ data: Data, to key: ObjectIdentifier) {
        guard let s = streams[key] else { return }
        // A client that stopped reading is dropped rather than buffered for.
        if s.unsent > 16 { s.connection.cancel(); drop(key); return }
        streams[key]?.unsent += 1
        s.connection.send(content: data, completion: .contentProcessed { [weak self] error in
            self?.streams[key]?.unsent -= 1
            if error != nil { s.connection.cancel(); self?.drop(key) }
        })
    }

    /// Call when anything changed. Only real changes are sent.
    public func publish() {
        queue.async {
            for audience in Set(self.streams.values.map(\.audience)) {
                self.callbackQueue.async {
                    let state = self.stateProvider(audience)
                    self.queue.async {
                        for (key, s) in self.streams where s.audience == audience { self.push(state, to: key) }
                    }
                }
            }
        }
    }

    private func startHeartbeat() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 15, repeating: 15, leeway: .seconds(3))
        t.setEventHandler { [weak self] in
            guard let self else { return }
            for key in self.streams.keys { self.send(Data(": ping\n\n".utf8), to: key) }
        }
        t.resume()
        heartbeat = t
    }
}
