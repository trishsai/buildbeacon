import XCTest
@testable import BeaconCore

final class StoreTests: BeaconTestCase {
    func record(_ id: String, ended: Date, state: RunState = .succeeded) throws {
        var r = RunRecord(id: id, kind: .command, directory: project.path, projectPath: project.path, projectName: "p",
                          commandLine: "x", startedAt: ended, state: state)
        r.endedAt = ended
        try store.create(r)
    }

    func testCorruptAndPartialFilesAreSkipped() throws {
        try record("good", ended: Date())
        for (id, body) in [("garbage", "not json"), ("partial", "{\"id\":\"partial\""), ("empty", "")] {
            try FileManager.default.createDirectory(at: store.runURL(id), withIntermediateDirectories: true)
            try body.write(to: store.recordURL(id), atomically: false, encoding: .utf8)
        }
        XCTAssertEqual(store.loadAll().map(\.id), ["good"])
        store.append(RunEvent(kind: .note, message: "one"), to: "good")
        let h = try FileHandle(forWritingTo: store.eventsURL("good"))
        try h.seekToEnd(); try h.write(contentsOf: Data("{\"id\":\"half".utf8)); try h.close()
        store.append(RunEvent(kind: .note, message: "two"), to: "good")
        XCTAssertEqual(store.events("good").map(\.message), ["one", "two"])
        XCTAssertNil(store.load("../../etc"))
    }

    func testRetentionByAgeAndCountKeepsActiveRuns() throws {
        let day = 86400.0
        try record("old", ended: Date().addingTimeInterval(-30 * day))
        for i in 0..<5 { try record("new\(i)", ended: Date().addingTimeInterval(Double(-i) * 60)) }
        try record("active", ended: Date().addingTimeInterval(-40 * day), state: .running)
        var s = BeaconSettings(); s.retentionDays = 7; s.maxRuns = 3
        XCTAssertEqual(store.prune(s), 3)
        XCTAssertEqual(Set(store.ids()), ["new0", "new1", "new2", "active"])
    }

    func testLogIsCapped() throws {
        var s = BeaconSettings(); s.maxLogBytes = 8192
        try store.saveSettings(s)
        _ = try beaconRun(["run", "--", "sh", "-c", "i=0; while [ $i -lt 2000 ]; do echo line$i padding padding; i=$((i+1)); done"])
        let id = try XCTUnwrap(onlyRun?.id)
        let data = try Data(contentsOf: store.outputURL(id))
        XCTAssertLessThanOrEqual(data.count, 8192)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("line1999"))
    }

    func testPartialSettingsKeepDefaultsAndBadKeysAreIgnored() throws {
        try #"{"retentionDays": 3, "maxRuns": "lots", "notifications": {"onSuccess": false}}"#
            .write(to: store.settingsURL, atomically: true, encoding: .utf8)
        let s = store.loadSettings()
        XCTAssertEqual(s.retentionDays, 3)
        XCTAssertEqual(s.maxRuns, 500)
        XCTAssertFalse(s.notifications.onSuccess)
        XCTAssertTrue(s.notifications.onFailure)
    }

    func testQuietHoursWrapMidnight() {
        var p = NotificationPrefs(); p.quietHoursEnabled = true; p.quietStartMinute = 22 * 60; p.quietEndMinute = 8 * 60
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        func at(_ h: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: h))! }
        XCTAssertTrue(p.isQuiet(at: at(23), calendar: cal))
        XCTAssertTrue(p.isQuiet(at: at(3), calendar: cal))
        XCTAssertFalse(p.isQuiet(at: at(12), calendar: cal))
    }

    func testErrorLineSelection() {
        for yes in ["error: boom", "src/a.ts(3,1): error TS2304: nope", "FAILED tests/test_a.py::t", "Traceback (most recent call last):",
                    "ValueError: bad", "npm ERR! code E1", "thread 'main' panicked at src/x.rs:1", "Sources/A.swift:3:5: error: x"] {
            XCTAssertTrue(OutputAnalyzer.isErrorLine(yes), yes)
        }
        for no in ["0 errors, 0 warnings", "errors: 0", "All tests passed", "error_handling.py ok", "Compiling error.rs"] {
            XCTAssertFalse(OutputAnalyzer.isErrorLine(no), no)
        }
    }

    func testProgressRedrawKeepsOnlyFinalText() {
        XCTAssertEqual(ANSI.stripLine("10%\r55%\r\u{1B}[32m100%\u{1B}[0m\r"), "100%")
        XCTAssertEqual(ANSI.stripLine("\u{1B}]0;title\u{7}hi"), "hi")
    }

    func testLongUnbrokenTextStaysFast() {
        let start = Date()
        for blob in [String(repeating: "x", count: 60_000), String(repeating: "token.", count: 10_000), String(repeating: "a:", count: 30_000),
                     String(repeating: "eyJ", count: 20_000)] {
            _ = Redactor.redact(blob)
            var a = OutputAnalyzer()
            a.consume(Data((blob + "\n").utf8))
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    func testRedaction() {
        let s = Redactor.redact("""
        export API_KEY=abc123def456 sk-ant-api03-abcdefghijklmnop
        Authorization: Bearer abcdefghijklmnop123
        postgres://bob:hunter22@db/x password: "s3cret value"
        """)
        for secret in ["abc123def456", "sk-ant-api03", "abcdefghijklmnop123", "hunter22", "s3cret"] { XCTAssertFalse(s.contains(secret), s) }
    }
}
