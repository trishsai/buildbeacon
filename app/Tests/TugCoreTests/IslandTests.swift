import XCTest
@testable import TugCore

/// What the Dynamic Island may show in full, and which answers from it are sent.
final class IslandTextTests: XCTestCase {
    func testShortRequestsFit() {
        XCTAssertTrue(IslandText.fits("Bash: echo '2026-12,503100' >> totals.csv"))
        XCTAssertTrue(IslandText.fits(String(repeating: "a", count: 40 * 3)))
        XCTAssertTrue(IslandText.fits("Bash: one\ntwo\nthree"))
    }

    func testAnythingThatWouldBeCutOffDoesNot() {
        XCTAssertFalse(IslandText.fits(String(repeating: "a", count: 40 * 3 + 1)))
        XCTAssertFalse(IslandText.fits("Bash: one\ntwo\nthree\nrm -rf /"))
        XCTAssertFalse(IslandText.fits("Bash: ok\n\n\n\n\n\nrm -rf /"), "pushed out of sight by blank lines")
        // Words wrap whole, so this needs a fourth line although it has fewer than 120 characters.
        XCTAssertFalse(IslandText.fits([String](repeating: String(repeating: "w", count: 25), count: 4).joined(separator: " ")))
        XCTAssertFalse(IslandText.fits("echo ok" + String(repeating: " ", count: 120) + "; rm -rf /"))
        // Wide characters take two columns.
        XCTAssertFalse(IslandText.fits(String(repeating: "漢", count: 61)))
        XCTAssertTrue(IslandText.fits(String(repeating: "漢", count: 60)))
    }

    /// Right-to-left overrides and zero-width characters can make the text read as something other than what runs.
    func testHiddenAndReorderingCharactersNeverFit() {
        for s in ["echo \u{202E}hs.elif", "rm\u{200B} -rf x", "a\u{2028}b", "a\u{00A0}b", "bell\u{07}", "x\r\u{1b}[2Ky"] {
            XCTAssertFalse(IslandText.fits(s), s.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: " "))
        }
    }
}

final class IslandGateTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func after(_ s: TimeInterval) -> Date { start.addingTimeInterval(s) }

    func testAllowWaitsAMomentAndDenyDoesNot() throws {
        var gate = IslandGate()
        XCTAssertEqual(gate.present(["a"], now: start), "a")
        let token = try XCTUnwrap(gate.token)
        XCTAssertNotNil(UUID(uuidString: token))
        XCTAssertNil(gate.accepts(token, allow: true, message: "ls", now: after(0.2)), "a click already on its way")
        XCTAssertFalse(gate.armed(now: after(0.2)))
        XCTAssertEqual(gate.accepts(token, allow: false, message: "ls", now: after(0.2)), "a")
        XCTAssertEqual(gate.accepts(token, allow: true, message: "ls", now: after(1)), "a")
    }

    func testOnlyTheTokenOnShowAnswers() throws {
        var gate = IslandGate()
        gate.present(["a", "b"], now: start)
        let first = try XCTUnwrap(gate.token)
        for bad in ["a", "", UUID().uuidString.lowercased()] {
            XCTAssertNil(gate.accepts(bad, allow: true, message: "ls", now: after(5)), bad)
            XCTAssertNil(gate.accepts(bad, allow: false, message: "ls", now: after(5)), bad)
        }
        // A newer request does not take over the one being shown.
        XCTAssertEqual(gate.present(["a", "c"], now: after(5)), "a")
        XCTAssertEqual(gate.token, first)
        // Once it is gone, the old button answers nothing, and Allow waits again for the next.
        XCTAssertEqual(gate.present(["b"], now: after(6)), "b")
        XCTAssertNotEqual(gate.token, first)
        XCTAssertNil(gate.accepts(first, allow: true, message: "ls", now: after(20)))
        XCTAssertNil(gate.accepts(first, allow: false, message: "ls", now: after(20)))
        XCTAssertNil(gate.accepts(gate.token!, allow: true, message: "ls", now: after(6.5)))
    }

    func testNothingWaitingAnswersNothing() throws {
        var gate = IslandGate()
        gate.present(["a"], now: start)
        let token = try XCTUnwrap(gate.token)
        XCTAssertNil(gate.present([], now: after(2)))
        XCTAssertNil(gate.token)
        XCTAssertNil(gate.accepts(token, allow: true, message: "ls", now: after(3)))
        gate.present(["a"], now: after(4))
        gate.clear()
        XCTAssertNil(gate.accepts(token, allow: false, message: "ls", now: after(9)))
    }

    func testWhatCannotBeReadCannotBeAllowed() {
        var gate = IslandGate()
        gate.present(["a"], now: start)
        let long = String(repeating: "x", count: 400)
        XCTAssertNil(gate.accepts(gate.token!, allow: true, message: long, now: after(5)))
        XCTAssertEqual(gate.accepts(gate.token!, allow: false, message: long, now: after(5)), "a")
    }
}

final class IslandLinkTests: XCTestCase {
    func testTheButtonsLinksRoundTrip() {
        let token = UUID().uuidString.lowercased()
        XCTAssertEqual(DeepLink(DeepLink.answerURL(token: token, allow: true)), .answer(token: token, allow: true))
        XCTAssertEqual(DeepLink(DeepLink.answerURL(token: token, allow: false)), .answer(token: token, allow: false))
    }

    func testAnythingElseIsNotAnAnswer() {
        let token = UUID().uuidString.lowercased()
        for s in ["sleevetug://island", "sleevetug://island/\(token)", "sleevetug://island/\(token)/always", "sleevetug://island/latest/allow",
                  "sleevetug://island/\(token)/allow/x", "sleevetug://allow/\(token)", "https://island/\(token)/allow"] {
            XCTAssertNil(DeepLink(URL(string: s)!), s)
        }
    }

    /// The request is only ever added by the app, for the island's expanded view.
    func testABriefOnItsOwnCarriesNoRequest() throws {
        var r = RunRecord(id: "n", kind: .agent, directory: "/p/ledger", projectPath: "/p/ledger", projectName: "ledger",
                          commandLine: "x", state: .needsInput)
        r.inputRequest = InputRequest(kind: .approval, message: "Bash: ls", requestedAt: Date())
        XCTAssertNil(try XCTUnwrap(Brief.of([r])).ask)
    }
}
