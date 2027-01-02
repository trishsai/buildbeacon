import XCTest
@testable import TugCore

/// Where the app draws. The figures are what NSScreen reports on real Macs.
final class ScreenShapeTests: XCTestCase {
    private func shape(_ frame: CGRect, safeTop: CGFloat, aux: CGFloat, menuBar: CGFloat) -> ScreenShape {
        let left = CGRect(x: frame.minX, y: frame.maxY - safeTop, width: aux, height: safeTop)
        let right = CGRect(x: frame.maxX - aux, y: frame.maxY - safeTop, width: aux, height: safeTop)
        return ScreenShape.of(frame: frame, safeTop: safeTop, left: left, right: right, menuBar: menuBar)
    }
    /// MacBook Pro with a Dynamic Island, macOS 27.3.
    private var island: ScreenShape { shape(CGRect(x: 0, y: 0, width: 1736, height: 1133), safeTop: 40, aux: 838.5, menuBar: 45) }
    /// 14-inch MacBook Pro with a notch.
    private var notch: ScreenShape { shape(CGRect(x: 0, y: 0, width: 1512, height: 982), safeTop: 32, aux: 663.5, menuBar: 33) }

    func testTellsAnIslandFromANotch() {
        XCTAssertEqual(island.cutout, .island)
        XCTAssertEqual(island.width, 59)
        XCTAssertEqual(island.height, 40)
        XCTAssertEqual(island.midX, 868)
        XCTAssertEqual(notch.cutout, .notch)
        XCTAssertEqual(notch.width, 185)
        XCTAssertEqual(notch.midX, 756)
        // "More Space" scaling makes everything smaller in proportion, not a different kind.
        XCTAssertEqual(shape(CGRect(x: 0, y: 0, width: 1800, height: 1169), safeTop: 38, aux: 793, menuBar: 39).cutout, .notch)
    }

    func testDisplaysWithoutACutout() {
        let frame = CGRect(x: 1736, y: -200, width: 2560, height: 1440)
        let s = ScreenShape.of(frame: frame, safeTop: 0, left: nil, right: nil, menuBar: 25)
        XCTAssertEqual(s.cutout, .none)
        XCTAssertEqual(s.midX, frame.midX)
        XCTAssertEqual(s.top, 1240)
        XCTAssertEqual(s.drop, 0)
        // A hidden menu bar still leaves somewhere to draw.
        XCTAssertEqual(ScreenShape.of(frame: frame, safeTop: 0, left: nil, right: nil, menuBar: 0).height, 24)
    }

    func testOnlyTheIslandFloats() {
        XCTAssertEqual(notch.drop, 0)
        XCTAssertEqual(notch.band, 32)
        XCTAssertEqual(island.drop, 8)
        XCTAssertEqual(island.band, 32)
        // The island's own height, which a shape beside it must not exceed.
        XCTAssertEqual(island.pill, 31)
        XCTAssertLessThan(island.drop + island.pill, island.height)
    }

    func testWindowIsCentredOnTheCameraAndHangsFromTheTop() {
        let w = island.window(for: CGSize(width: 400, height: 200), flare: 1, halo: 36)
        XCTAssertEqual(w.midX, 868, accuracy: 0.5)
        XCTAssertEqual(w.maxY, 1133)
        XCTAssertEqual(w.width, 474)
        XCTAssertEqual(w.height, 244)
        let n = notch.window(for: CGSize(width: 185, height: 32), flare: 0, halo: 0)
        XCTAssertEqual(n.origin.y, 950)
        XCTAssertEqual(n.width, 185)
        // A second display to the left has negative coordinates.
        let far = shape(CGRect(x: -1512, y: 0, width: 1512, height: 982), safeTop: 32, aux: 663.5, menuBar: 33)
        XCTAssertEqual(far.midX, -756)
        XCTAssertEqual(far.window(for: CGSize(width: 200, height: 40), flare: 0, halo: 0).midX, -756, accuracy: 0.5)
    }

    func testPointerTargetIncludesTheGapAboveTheIsland() {
        let size = CGSize(width: 227, height: 31), window: CGFloat = 229
        XCTAssertTrue(island.contains(CGPoint(x: 114, y: 0), size: size, windowWidth: window))
        XCTAssertTrue(island.contains(CGPoint(x: 114, y: 39), size: size, windowWidth: window))
        XCTAssertFalse(island.contains(CGPoint(x: 114, y: 40), size: size, windowWidth: window))
        XCTAssertFalse(island.contains(CGPoint(x: 0, y: 20), size: size, windowWidth: 260))
    }
}

/// What the Live Activity and the notch say.
final class BriefTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func run(_ id: String, _ state: RunState, kind: RunKind = .command, project: String = "atlas-api",
                     command: String = "npm test", ago: TimeInterval = 10) -> RunRecord {
        var r = RunRecord(id: id, kind: kind, directory: "/p/\(project)", projectPath: "/p/\(project)", projectName: project,
                          commandLine: command, startedAt: now.addingTimeInterval(-ago - 60), state: state)
        r.stateChangedAt = now.addingTimeInterval(-ago)
        if state == .failed || state == .succeeded { r.endedAt = r.stateChangedAt }
        return r
    }

    func testNothingToSay() {
        XCTAssertNil(Brief.of([], now: now))
        XCTAssertNil(Brief.of([run("a", .succeeded)], now: now))
    }

    func testOneRunningJobCountsUpFromWhenItStarted() throws {
        let r = run("a", .running, ago: 5)
        let b = try XCTUnwrap(Brief.of([r], now: now))
        XCTAssertEqual(b.state, .running)
        XCTAssertEqual(b.title, "atlas-api is running")
        XCTAssertEqual(b.detail, "npm test")
        XCTAssertEqual(b.since, r.startedAt)
        XCTAssertEqual(b.url.absoluteString, "sleevetug://run/a")
    }

    func testWaitingComesFirstAndTheRestIsMentioned() throws {
        let b = try XCTUnwrap(Brief.of([run("r", .running, project: "field"), run("f", .failed), run("n", .needsInput, kind: .agent, project: "ledger")], now: now))
        XCTAssertEqual(b.state, .needsInput)
        XCTAssertEqual(b.short, "Needs you")
        XCTAssertEqual(b.title, "ledger needs you")
        XCTAssertEqual(b.also, "1 more waiting for you, 1 running")
        XCTAssertNil(b.since)
        XCTAssertEqual(b.runID, "n")
    }

    func testSeveralAreCountedAndOpenThePanel() throws {
        let b = try XCTUnwrap(Brief.of([run("a", .failed), run("b", .failed, project: "storefront")], now: now))
        XCTAssertEqual(b.short, "2 failed")
        XCTAssertEqual(b.title, "2 runs failed")
        XCTAssertEqual(b.detail.split(separator: ",").count, 2)
        XCTAssertNil(b.runID)
        XCTAssertEqual(b.url.absoluteString, "sleevetug://panel")
        XCTAssertNotNil(DeepLink(b.url))
    }

    func testOldFailuresLeaveButAQuestionStays() throws {
        let old = run("f", .failed, ago: 3600)
        XCTAssertNil(Brief.of([old], now: now, attentionFor: 600))
        XCTAssertNotNil(Brief.of([old], now: now))
        let asking = run("n", .needsInput, kind: .agent, ago: 3600)
        XCTAssertEqual(try XCTUnwrap(Brief.of([old, asking], now: now, attentionFor: 600)).state, .needsInput)
    }

    /// The island is visible to whoever is looking, and on a locked screen.
    func testSaysNoPromptRequestOrSecret() throws {
        var agent = run("n", .needsInput, kind: .agent, command: "Please delete the customer table")
        agent.provider = .claude
        agent.label = "Please delete the customer table"
        agent.inputRequest = InputRequest(kind: .approval, message: "Bash: psql -c 'drop table customers'", requestedAt: now)
        let asking = try XCTUnwrap(Brief.of([agent], now: now))
        for secret in ["delete", "drop table", "psql"] { XCTAssertFalse("\(asking.title) \(asking.detail) \(asking.short)".contains(secret), secret) }
        XCTAssertEqual(asking.detail, "Claude Code is waiting for an answer")
        let token = "ghp_" + String(repeating: "a1B2", count: 9)
        let failed = try XCTUnwrap(Brief.of([run("f", .failed, command: "deploy --token \(token)")], now: now))
        XCTAssertFalse(failed.detail.contains(token))
        // ActivityKit limits static and dynamic data to 4 KB together.
        let long = try XCTUnwrap(Brief.of([run("r", .running, command: String(repeating: "x", count: 9000))], now: now))
        XCTAssertLessThan(try JSONEncoder().encode(long).count, 1024)
    }
}
