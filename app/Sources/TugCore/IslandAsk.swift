import Foundation

/// Whether the island can show the whole of a request. Anything it can't is reviewed in the app instead,
/// so nothing is ever allowed on the strength of its first few words.
public enum IslandText {
    /// The request box in the island's expanded view, in monospaced characters. A little under what it holds.
    public static let columns = 40, lines = 3

    public static func fits(_ text: String) -> Bool {
        var used = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var column = 0
            used += 1
            for (i, word) in line.split(separator: " ", omittingEmptySubsequences: false).enumerated() {
                guard var width = width(of: word) else { return false }
                if i > 0 {
                    if column + 1 + width <= columns { column += 1 + width; continue }
                    used += 1
                }
                while width > columns { width -= columns; used += 1 }
                column = width
            }
        }
        return used <= lines
    }

    /// nil for characters that are invisible or reorder what's around them: what is shown must be what would run.
    private static func width(of word: Substring) -> Int? {
        var n = 0
        for s in word.unicodeScalars {
            if s == "\t" { n += 4; continue }
            switch s.properties.generalCategory {
            case .control, .format, .privateUse, .surrogate, .unassigned, .lineSeparator, .paragraphSeparator: return nil
            case .spaceSeparator: return nil   // only the ordinary space, which was split on
            default: n += s.isASCII ? 1 : 2
            }
        }
        return n
    }
}

/// Which request the island is showing, and whether an answer from it may be sent.
///
/// The island's Allow once and Deny are links, which anything on the Mac could try to open. Each request shown
/// therefore gets a random token that only the island's content holds, and only that token answers it.
public struct IslandGate: Sendable {
    /// Allow once does nothing this long after a request appears, because it can open under a pointer
    /// that was about to click something else.
    public static let armDelay: TimeInterval = 1

    public private(set) var request: String?
    public private(set) var token: String?
    private var shownAt = Date.distantFuture

    public init() {}

    /// `waiting` is every request that can be answered, oldest first. The one already shown stays for as long
    /// as it waits, so the buttons never change hands under a pointer.
    @discardableResult
    public mutating func present(_ waiting: [String], now: Date = Date()) -> String? {
        if let request, waiting.contains(request) { return request }
        request = waiting.first
        token = request.map { _ in UUID().uuidString.lowercased() }
        shownAt = request == nil ? .distantFuture : now
        return request
    }

    public mutating func clear() { self = IslandGate() }

    public func armed(now: Date = Date()) -> Bool { request != nil && now.timeIntervalSince(shownAt) >= Self.armDelay }

    /// The request this answer is for, if it may be sent: the token has to be the one on show. Allowing also
    /// needs the delay to have passed and all of the request to have been readable.
    public func accepts(_ token: String, allow: Bool, message: String, now: Date = Date()) -> String? {
        guard let request, token == self.token else { return nil }
        return !allow || (armed(now: now) && IslandText.fits(message)) ? request : nil
    }
}
