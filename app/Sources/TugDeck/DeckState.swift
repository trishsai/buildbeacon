import Foundation
import TugCore

/// Who is asking. A paired device on the network sees less than this Mac does.
public enum DeckAudience: Sendable, Hashable { case local, lan }

public struct DeckState: Codable, Sendable, Equatable {
    public struct Head: Codable, Sendable, Equatable {
        public var kind: String
        public var text: String
        public var detail: String?
        public var runID: String?
        public var count: Int
    }
    public struct Run: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var project: String
        public var title: String
        public var state: String
        public var stateLabel: String
        /// Seconds since 1970, so clients can count up between updates.
        public var since: Double
        public var elapsed: Double
        public var active: Bool
        public var needsAttention: Bool
        public var typicalSeconds: Double?
        /// This Mac only.
        public var lastEvent: String?
        public var request: String?
        /// Send this as `id` with `allow` / `deny`.
        public var answerID: String?
        public var canAllow: Bool
        public var canStop: Bool
        public var tool: String?
    }
    public struct Saved: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var name: String
        public var project: String
        /// The latest run of this command, if any.
        public var runID: String?
        public var state: String?
        public var since: Double?
        public var elapsed: Double?
        public var typicalSeconds: Double?
        public var running: Bool
    }
    public struct Counts: Codable, Sendable, Equatable {
        public var finished: Int
        public var failed: Int
        public var needsYou: Int
        public var running: Int
    }
    public var version: String
    public var headline: Head
    public var attention: Int
    public var runs: [Run]
    public var saved: [Saved]
    public var catchUp: Counts?

    /// Everything but the clocks, to tell whether anything actually changed.
    var withoutClocks: DeckState {
        var s = self
        s.runs = s.runs.map { var r = $0; r.elapsed = 0; return r }
        s.saved = s.saved.map { var c = $0; c.elapsed = nil; return c }
        return s
    }
}

public enum DeckText {
    private static let quoted = try! NSRegularExpression(pattern: #"(['"])~?/(?:[^'"\n]*/)?([^'"/\n]*)\1"#)
    private static let bare = try! NSRegularExpression(pattern: #"(?<![\w.\-/])~?/(?:[^\s/'"]+/)*(?=[^\s/'"])"#)

    /// Redacts secrets and reduces absolute paths to their last part.
    public static func scrub(_ text: String, folders: [String] = []) -> String {
        var s = Redactor.redact(text)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        // Known folders first: they may contain spaces.
        let known = folders.flatMap { f in [f, f.hasPrefix(home) ? "~" + f.dropFirst(home.count) : f] }
        for f in Set(known).sorted(by: { $0.count > $1.count }) where f.count > 1 && f != "~" {
            s = s.replacingOccurrences(of: f + "/", with: "").replacingOccurrences(of: f, with: (f as NSString).lastPathComponent)
        }
        s = quoted.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "$1$2$1")
        return bare.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
    }
}
