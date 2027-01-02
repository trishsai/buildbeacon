import XCTest
@testable import TugCore
@testable import TugDeck

final class DeckTests: TugTestCase {
    private var server: DeckServer!
    private let queue = DispatchQueue(label: "test.deck")
    private var opened: [String] = [], started: [String] = []
    private var port: UInt16 = 0

    private var assets: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Sleevetug/Resources/deck")
    }

    private var controller: DeckController {
        let store = store!
        return DeckController(
            store: store,
            source: .init(runs: { store.loadAll() }, settings: { store.loadSettings() }),
            actions: .init(next: { DeckReply(true, "Going") }, open: { [unowned self] in opened.append($0) }, catchUp: {},
                           start: { [unowned self] in started.append($0.name); return "id" }))
    }

    private func startServer(lan: Bool = false, port preferred: UInt16 = 0) throws {
        let c = controller
        server = DeckServer(home: store.root, assets: assets, callbackQueue: queue,
                            state: { c.state(for: $0) }, perform: { c.perform($0, audience: $1) })
        let ready = expectation(description: "listening")
        server.start(port: preferred, lan: lan) { result in
            if case .success(let p) = result { self.port = p } else { XCTFail("\(result)") }
            ready.fulfill()
        }
        wait(for: [ready], timeout: 10)
    }

    override func tearDownWithError() throws {
        server?.stop()
        try super.tearDownWithError()
    }

    // MARK: a raw client, so headers are exactly what the test says

    struct Response { var status: Int; var head: String; var body: String }

    private func connect(_ host: String = "127.0.0.1") throws -> Int32 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian; addr.sin_addr.s_addr = inet_addr(host)
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        let ok = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        guard ok == 0 else { close(fd); throw TugError.message("connect \(host): \(errno)") }
        return fd
    }

    private func readAll(_ fd: Int32, until: String? = nil) -> String {
        var data = Data(), buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let n = read(fd, &buffer, buffer.count)
            if n <= 0 { break }
            data.append(contentsOf: buffer[0..<n])
            if let until, String(decoding: data, as: UTF8.self).contains(until) { break }
        }
        return String(decoding: data, as: UTF8.self)
    }

    private func raw(_ request: String, to host: String = "127.0.0.1") throws -> Response {
        let fd = try connect(host)
        defer { close(fd) }
        _ = request.withCString { write(fd, $0, strlen($0)) }
        let text = readAll(fd)
        let parts = text.components(separatedBy: "\r\n\r\n")
        return Response(status: Int(text.split(separator: " ").dropFirst().first ?? "0") ?? 0, head: parts[0],
                        body: parts.dropFirst().joined(separator: "\r\n\r\n"))
    }

    private func get(_ path: String, token: String? = nil, host: String? = nil, via: String = "127.0.0.1", extra: String = "") throws -> Response {
        let auth = token.map { "Authorization: Bearer \($0)\r\n" } ?? ""
        return try raw("GET \(path) HTTP/1.1\r\nHost: \(host ?? "127.0.0.1:\(port)")\r\n\(auth)\(extra)\r\n", to: via)
    }

    private func post(_ action: DeckAction, token: String, host: String? = nil, via: String = "127.0.0.1", origin: String? = nil,
                      type: String = "application/json") throws -> (Int, DeckReply?) {
        let body = String(decoding: try JSONEncoder().encode(action), as: UTF8.self)
        let h = host ?? "127.0.0.1:\(port)"
        let r = try raw("POST /api/action HTTP/1.1\r\nHost: \(h)\r\nAuthorization: Bearer \(token)\r\nContent-Type: \(type)\r\n"
                        + (origin.map { "Origin: \($0)\r\n" } ?? "") + "Content-Length: \(body.utf8.count)\r\n\r\n\(body)", to: via)
        return (r.status, try? JSONDecoder().decode(DeckReply.self, from: Data(r.body.utf8)))
    }

    private var token: String { server.localAccess.token }

    // MARK: tests

    func testEveryAPIRouteNeedsTheTokenAndThePageDoesNot() throws {
        try startServer()
        for path in ["/api/state", "/api/events"] {
            XCTAssertEqual(try get(path).status, 401, path)
            XCTAssertEqual(try get(path, token: String(repeating: "0", count: 64)).status, 401)
            XCTAssertEqual(try get(path + "?t=\(token)").status, 401, "never from the URL")
        }
        XCTAssertEqual(try post(DeckAction(action: "next"), token: "nope").0, 401)
        XCTAssertEqual(try get("/api/state", token: token).status, 200)
        for path in ["/", "/deck.js", "/deck.css", "/keyface.js"] { XCTAssertEqual(try get(path).status, 200, path) }
        XCTAssertEqual(try get("/../settings.json").status, 404)
        XCTAssertEqual(try get("/deck.json").status, 404)
        let info = store.root.appendingPathComponent("deck.json")
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: info.path)[.posixPermissions] as? Int, 0o600)
        let written = try JSONDecoder().decode(DeckServer.Info.self, from: Data(contentsOf: info))
        XCTAssertEqual(written.port, port); XCTAssertEqual(written.token, token); XCTAssertEqual(token.count, 64)
        server.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: info.path))
    }

    func testForeignHostNamesAreRefused() throws {
        try startServer()
        for host in ["attacker.example:\(port)", "127.0.0.1.nip.io:\(port)", "127.0.0.1", "127.0.0.1:1", "10.9.8.7:\(port)"] {
            XCTAssertEqual(try get("/", host: host).status, 421, host)
            XCTAssertEqual(try get("/api/state", token: token, host: host).status, 421, host)
        }
        XCTAssertEqual(try get("/", host: "localhost:\(port)").status, 200)
        XCTAssertEqual(try raw("GET / HTTP/1.1\r\n\r\n").status, 421)
        XCTAssertEqual(try raw("GET / HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nHost: evil\r\n\r\n").status, 400)
    }

    func testStrictHeadersAndNoCrossOriginAccess() throws {
        try startServer()
        let page = try get("/")
        XCTAssertTrue(page.head.contains("Content-Security-Policy: default-src 'none'; script-src 'self'"), page.head)
        XCTAssertTrue(page.head.contains("X-Content-Type-Options: nosniff"))
        XCTAssertTrue(page.head.contains("frame-ancestors 'none'"))
        XCTAssertFalse(page.body.contains("<style") || page.body.contains("style="), "the policy forbids inline styles")
        for r in [page, try get("/api/state", token: token, extra: "Origin: http://evil.example\r\n"),
                  try raw("OPTIONS /api/action HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nOrigin: http://evil.example\r\n\r\n")] {
            XCTAssertFalse(r.head.contains("Access-Control-Allow"), r.head)
        }
        XCTAssertEqual(try raw("OPTIONS /api/action HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\n\r\n").status, 405)
        XCTAssertEqual(try post(DeckAction(action: "next"), token: token, origin: "http://evil.example").0, 403)
        XCTAssertEqual(try post(DeckAction(action: "next"), token: token, type: "text/plain").0, 415)
        XCTAssertEqual(try post(DeckAction(action: "next"), token: token, origin: "http://127.0.0.1:\(port)").0, 200)
    }

    func testRequestsAreSmall() throws {
        try startServer()
        XCTAssertEqual(try get("/", extra: "X-Big: \(String(repeating: "a", count: 9000))\r\n").status, 431)
        XCTAssertEqual(try raw("POST /api/action HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nContent-Length: 100000\r\n\r\n").status, 413)
        XCTAssertEqual(try raw("POST /api/action HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n").status, 400)
        XCTAssertEqual(try raw("garbage\r\n\r\n").status, 400)
    }

    func testWrongTokensAreRateLimitedButAStaleClientIsNot() throws {
        try startServer()
        for _ in 0..<30 { XCTAssertEqual(try get("/api/state", token: "one-old-token").status, 401) }
        XCTAssertEqual(try get("/api/state", token: token).status, 200)
        for i in 0..<9 { XCTAssertEqual(try get("/api/state", token: "guess-\(i)").status, 401) }
        XCTAssertEqual(try get("/api/state", token: "guess-10").status, 429)
        XCTAssertEqual(try get("/api/state", token: token).status, 429)
        XCTAssertEqual(try get("/").status, 200, "the page itself still loads")
    }

    func testTokenComparison() {
        XCTAssertTrue(DeckServer.same("abc", "abc"))
        for (a, b) in [("abc", "abd"), ("ab", "abc"), ("abcd", "abc"), ("", "abc"), ("abc", ""), ("", "")] { XCTAssertFalse(DeckServer.same(a, b)) }
    }

    func testLoopbackOnlyUnlessTheNetworkIsOn() throws {
        guard let ip = LocalNetwork.addresses().first else { throw XCTSkip("no network") }
        try startServer()
        XCTAssertThrowsError(try get("/", host: "\(ip):\(port)", via: ip), "not listening on the network")
        server.stop()

        try startServer(lan: true)
        let pair = server.pairingToken
        XCTAssertNotEqual(pair, token)
        XCTAssertEqual(try get("/", host: "\(ip):\(port)", via: ip).status, 200)
        XCTAssertEqual(try get("/api/state", token: pair, host: "\(ip):\(port)", via: ip).status, 200)
        XCTAssertEqual(try get("/api/state", token: token, host: "\(ip):\(port)", via: ip).status, 401, "the local token stays local")
        XCTAssertEqual(try get("/api/state", token: pair, host: "evil.example:\(port)", via: ip).status, 421)
        server.revokePairing()
        XCTAssertNotEqual(server.pairingToken, pair)
        XCTAssertEqual(try get("/api/state", token: pair, host: "\(ip):\(port)", via: ip).status, 401)
    }

    func testPairingSurvivesARestartAndATakenPortMovesOn() throws {
        try startServer(lan: true)
        let pair = server.pairingToken, first = port, old = token
        let second = DeckServer(home: tmp.appendingPathComponent("other"), assets: assets, callbackQueue: queue,
                                state: { [c = controller] in c.state(for: $0) }, perform: { _, _ in DeckReply(true, "") })
        let ready = expectation(description: "second")
        second.start(port: first, lan: true) { result in
            if case .success(let p) = result { XCTAssertNotEqual(p, first) } else { XCTFail("\(result)") }
            ready.fulfill()
        }
        wait(for: [ready], timeout: 10)
        second.stop()
        server.stop()
        try startServer(lan: true)
        XCTAssertEqual(server.pairingToken, pair)
        XCTAssertNotEqual(token, old, "the loopback token is new every start")
    }

    private func seed() throws -> String {
        let folder = project.path
        var r = RunRecord(id: "run1", kind: .command, directory: folder, projectPath: folder, projectName: "atlas",
                          commandLine: "python3 \(folder)/ingest.py --token s3cretvalue /Users/someone/My Files/data.csv", state: .failed)
        r.lastEvent = "error: \(folder)/ingest.py:3 boom"
        r.errorLines = [OutputLine(number: 1, text: "SECRET-LOG-LINE")]
        try store.create(r)
        var s = TugSettings()
        s.savedCommands = [SavedCommand(id: "c1", name: "tests", command: "npm test --password hunter22", directory: folder, onDeck: true),
                           SavedCommand(id: "c2", name: "deploy", command: "make deploy", directory: folder)]
        try store.saveSettings(s)
        return folder
    }

    func testTheNetworkViewHidesLogsSecretsAndPaths() throws {
        _ = try seed()
        try startServer()
        let local = try get("/api/state", token: token).body
        XCTAssertTrue(local.contains("boom"))
        XCTAssertFalse(local.contains("SECRET-LOG-LINE"), "output is never served")
        XCTAssertFalse(local.contains("hunter22") || local.contains("make deploy"), "saved command lines and unflagged commands stay home")

        let lan = String(decoding: try JSONEncoder().encode(controller.state(for: .lan)), as: UTF8.self).replacingOccurrences(of: "\\/", with: "/")
        for hidden in [project.path, tmp.path, "/Users/", "s3cretvalue", "boom", "SECRET", "lastEvent"] {
            XCTAssertFalse(lan.contains(hidden), "\(hidden) in \(lan)")
        }
        XCTAssertTrue(lan.contains("python3 ingest.py"), lan)
        XCTAssertEqual(DeckText.scrub("cat '/a b/c d.txt' ~/x/y.txt https://example.com/a/b src/main.c"),
                       "cat 'c d.txt' y.txt https://example.com/a/b src/main.c")
    }

    func testActions() throws {
        let folder = try seed()
        try startServer()
        XCTAssertEqual(try post(DeckAction(action: "open", id: "run1"), token: token).0, 200)
        XCTAssertEqual(try post(DeckAction(action: "start", id: "c1"), token: token).0, 200)
        XCTAssertEqual(try post(DeckAction(action: "start", id: "c2"), token: token).0, 409, "not flagged for the deck")
        XCTAssertEqual(try post(DeckAction(action: "seen", id: "run1"), token: token).0, 200)
        XCTAssertFalse(store.load("run1")!.needsAttention)
        XCTAssertEqual(try post(DeckAction(action: "stop", id: "run1"), token: token).1?.message, "Stopping needs confirm: true")
        XCTAssertEqual(try post(DeckAction(action: "stop", id: "run1", confirm: true), token: token).0, 409, "already finished")
        XCTAssertEqual(try post(DeckAction(action: "allow", id: "nothing"), token: token).0, 409)
        XCTAssertEqual(try post(DeckAction(action: "rm", id: "run1"), token: token).0, 409)
        queue.sync {}
        XCTAssertEqual(opened, ["run1"]); XCTAssertEqual(started, ["tests"])

        // A real run, stopped from the deck.
        let (p, _, _) = try launch(["run", "--", "sleep", "30"])
        waitFor("running") { self.store.loadAll().contains { $0.process != nil && $0.state == .running } }
        let id = try XCTUnwrap(store.loadAll().first { $0.state == .running }?.id)
        XCTAssertEqual(try post(DeckAction(action: "stop", id: id, confirm: true), token: token).0, 200)
        waitFor("stopped") { self.store.load(id)?.state == .cancelled }
        p.waitUntilExit()
        XCTAssertEqual(store.load(id)?.cancelledBy, "the deck")
        _ = folder
    }

    func testAnApprovalNamingAPathCanOnlyBeDeniedFromTheNetwork() throws {
        var s = TugSettings(); s.answerFromApp = true; try store.saveSettings(s)
        AppPresence.announce(store)
        let stdin = Pipe()
        let (p, out, _) = try launch(["hook", "claude"], stdin: stdin)
        stdin.fileHandleForWriting.write(try JSONSerialization.data(withJSONObject:
            ["session_id": "s1", "cwd": project.path, "hook_event_name": "PermissionRequest", "tool_name": "Bash", "tool_input": ["command": "rm -rf /opt/data/cache"]]))
        try stdin.fileHandleForWriting.close()
        waitFor("offer") { self.controller.state(for: .local).runs.first?.answerID != nil }
        let local = try XCTUnwrap(controller.state(for: .local).runs.first)
        let lan = try XCTUnwrap(controller.state(for: .lan).runs.first)
        XCTAssertTrue(local.canAllow)
        XCTAssertEqual(local.request, "Bash: rm -rf /opt/data/cache")
        XCTAssertEqual(lan.request, "Bash: rm -rf cache")
        XCTAssertFalse(lan.canAllow)
        XCTAssertFalse(controller.perform(DeckAction(action: "allow", id: lan.answerID), audience: .lan).ok)
        XCTAssertTrue(controller.perform(DeckAction(action: "deny", id: lan.answerID), audience: .lan).ok)
        p.waitUntilExit()
        XCTAssertTrue(String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).contains(#""behavior":"deny""#))
    }

    func testEventStreamPushesOnlyRealChanges() throws {
        try startServer()
        let fd = try connect()
        defer { close(fd) }
        let request = "GET /api/events HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nAuthorization: Bearer \(token)\r\n\r\n"
        _ = request.withCString { write(fd, $0, strlen($0)) }
        let first = readAll(fd, until: "\n\n")
        XCTAssertTrue(first.contains("text/event-stream"), first)
        var text = first
        if !text.contains("data: ") { text += readAll(fd, until: "}\n\n") }
        XCTAssertTrue(text.contains("Nothing running"), text)
        server.publish()   // nothing changed
        try finished("r", .failed, age: 1)
        server.publish()
        let pushed = readAll(fd, until: "}\n\n")
        XCTAssertEqual(pushed.components(separatedBy: "data: ").count, 2, pushed)
        XCTAssertTrue(pushed.contains("p failed"), pushed)
        XCTAssertEqual(server.streamCount, 1)
    }
}
