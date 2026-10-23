import XCTest
@testable import BeaconCore

final class AITests: XCTestCase {
    private var record: RunRecord {
        var r = RunRecord(kind: .command, directory: "/tmp/p", projectPath: "/tmp/p", projectName: "p",
                          commandLine: "deploy --token abcdef123456", state: .failed)
        r.exitCode = 1
        return r
    }

    func testExcerptIsRedactedAndBounded() {
        let tail = "API_KEY=supersecret123\n" + String(repeating: "x", count: 50_000)
        let e = AIExplainer.excerpt(record, tail: tail)
        XCTAssertFalse(e.contains("abcdef123456"))
        XCTAssertFalse(e.contains("supersecret123"))
        XCTAssertLessThan(e.count, 8100)
    }

    func testRequestShapesAndEndpointRules() throws {
        var s = AISettings()
        let a = try AIExplainer.request(s, key: "k", excerpt: "log")
        XCTAssertEqual(a.url?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(a.value(forHTTPHeaderField: "x-api-key"), "k")
        XCTAssertNotNil(a.value(forHTTPHeaderField: "anthropic-version"))
        s.provider = .openAICompatible
        XCTAssertThrowsError(try AIExplainer.request(s, key: "k", excerpt: "log"), "model is required")
        s.model = "m"; s.baseURL = "http://localhost:11434/v1/"
        let o = try AIExplainer.request(s, key: "", excerpt: "log")
        XCTAssertEqual(o.url?.absoluteString, "http://localhost:11434/v1/chat/completions")
        XCTAssertNil(o.value(forHTTPHeaderField: "authorization"))
        s.baseURL = "http://example.com/v1"
        XCTAssertThrowsError(try AIExplainer.request(s, key: "k", excerpt: "log"))
    }

    func testResponseParsing() throws {
        let a = Data(#"{"content":[{"type":"thinking","thinking":""},{"type":"text","text":"because"}]}"#.utf8)
        XCTAssertEqual(try AIExplainer.parse(.anthropic, data: a, status: 200), "because")
        let o = Data(#"{"choices":[{"message":{"content":"since"}}]}"#.utf8)
        XCTAssertEqual(try AIExplainer.parse(.openAICompatible, data: o, status: 200), "since")
        XCTAssertThrowsError(try AIExplainer.parse(.anthropic, data: Data(#"{"error":{"message":"bad key"}}"#.utf8), status: 401))
    }
}
