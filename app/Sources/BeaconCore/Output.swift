import Foundation

public enum ANSI {
    /// Removes escape sequences and control characters; `\r` progress redraws keep only the final text.
    public static func plainText(_ s: String) -> String {
        s.split(separator: "\n", omittingEmptySubsequences: false).map { stripLine(String($0.unicodeScalars)) }.joined(separator: "\n")
    }

    public static func stripLine(_ line: String) -> String {
        var out = String.UnicodeScalarView()
        var pendingCR = false
        var it = line.unicodeScalars.makeIterator()
        while let c = it.next() {
            switch c.value {
            case 0x1B:
                guard let n = it.next() else { break }
                if n == "[" {
                    while let p = it.next(), !(0x40...0x7E).contains(p.value) {}
                } else if n == "]" || n == "P" || n == "_" || n == "^" {
                    while let p = it.next() {
                        if p.value == 7 { break }
                        if p.value == 0x1B { _ = it.next(); break }
                    }
                } else if (0x20...0x2F).contains(n.value) {
                    while let p = it.next(), (0x20...0x2F).contains(p.value) {}
                }
            case 0x0D: pendingCR = true
            case 0x0A: out.append(c); pendingCR = false
            case 0x08: if !out.isEmpty { out.removeLast() }
            case 0x09: out.append(c)
            default:
                if c.value < 0x20 || c.value == 0x7F { continue }
                if pendingCR { out.removeAll(); pendingCR = false }
                out.append(c)
            }
        }
        return String(out)
    }
}

/// Picks real error lines and `path:line` references out of a byte stream. Lines are kept verbatim
/// (minus ANSI); nothing is summarised or invented.
public struct OutputAnalyzer {
    private var partial: [UInt8] = []
    private var lineNumber = 0
    private var inAlternateScreen = false
    private var head: [OutputLine] = []
    private var tail: [OutputLine] = []
    private var errorRefs: [FileRef] = []
    private var otherRefs: [FileRef] = []
    public private(set) var lastLine: String?
    /// Error lines found since the last `drainNewErrors()`.
    private var fresh: [OutputLine] = []

    public init() {}

    public var errorLines: [OutputLine] { head + tail }

    public mutating func drainNewErrors() -> [OutputLine] { defer { fresh = [] }; return fresh }

    private var wantsReason = false
    private var seenErrors = Set<String>()

    public mutating func consume(_ data: Data) {
        for b in data {
            if b == 0x0A { flushLine() }
            else {
                if partial.count >= 4000 { flushLine() }
                partial.append(b)
            }
        }
    }

    public mutating func finish() { if !partial.isEmpty { flushLine() } }

    private mutating func flushLine() {
        defer { partial.removeAll(keepingCapacity: true) }
        lineNumber += 1
        let raw = String(decoding: partial, as: UTF8.self)
        // Full-screen programs redraw cells; their bytes are not log lines.
        if raw.contains("\u{1B}[?1049h") { inAlternateScreen = true }
        if raw.contains("\u{1B}[?1049l") { inAlternateScreen = false; return }
        if inAlternateScreen { return }
        var text = ANSI.stripLine(raw).trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return }
        if text.count > 500 { text = String(text.prefix(500)) + "…" }
        lastLine = text
        // A line ending in a colon introduces its reason ("Expected values to be strictly equal:"), so keep the next line too.
        let isError = Self.isErrorLine(text) || wantsReason
        wantsReason = false
        // Test runners print the same failure inline and again in the summary.
        if isError, seenErrors.count < 2000, seenErrors.insert(text).inserted {
            wantsReason = text.hasSuffix(":") && Self.isErrorLine(text)
            let l = OutputLine(number: lineNumber, text: text)
            if head.count < 10 { head.append(l) } else { tail.append(l); if tail.count > 10 { tail.removeFirst() } }
            if fresh.count < 20 { fresh.append(l) }
        }
        for ref in Self.fileReferences(in: text) {
            if isError { if errorRefs.count < 50 { errorRefs.append(ref) } }
            else if otherRefs.count < 200 { otherRefs.append(ref) }
        }
    }

    private static let errorPatterns: [NSRegularExpression] = [
        #"(?i)(^|[\s\]:])(fatal error|fatal|error)(\[[A-Za-z0-9_-]+\])?:\s"#,
        #"\berror TS\d+"#,
        #"(?i)^error\b"#,
        #"\bFAILED\b|^FAIL\b|--- FAIL:|\bBUILD FAILED\b"#,
        #"^Traceback \(most recent call last\)"#,
        #"^[A-Za-z_][\w.]*(Error|Exception)(:| \[)"#,
        #"^npm (ERR!|error)"#,
        #"panicked at|^panic:"#,
        #"^\s*[✗✘✖]\s"#,
        #"^make(\[\d+\])?: \*\*\*"#,
        #"(?i)segmentation fault|: command not found$|^Uncaught "#,
        #"Test Case .* failed|XCTAssert\w* failed"#,
    ].map { try! NSRegularExpression(pattern: $0) }

    public static func isErrorLine(_ s: String) -> Bool {
        let r = NSRange(s.startIndex..., in: s)
        return errorPatterns.contains { $0.firstMatch(in: s, range: r) != nil }
    }

    private static let refPatterns: [NSRegularExpression] = [
        #"File "([^"]+)", line (\d+)"#,
        #"(?<![^\s()'"\[\]<>:])([^\s()'"\[\]<>:]{1,300}\.[A-Za-z0-9]{1,8})\((\d+),(\d+)\)"#,
        #"(?<![^\s()'"\[\]<>:=])([^\s()'"\[\]<>:=]{1,300}\.[A-Za-z0-9]{1,8}):(\d+)(?::(\d+))?"#,
    ].map { try! NSRegularExpression(pattern: $0) }

    static func fileReferences(in s: String) -> [FileRef] {
        guard s.contains(":") || s.contains("(") || s.contains("File \"") else { return [] }
        let ns = s as NSString
        for re in refPatterns {
            let matches = re.matches(in: s, range: NSRange(location: 0, length: ns.length))
            if matches.isEmpty { continue }
            return matches.prefix(5).map { m in
                func group(_ i: Int) -> String? {
                    guard i < m.numberOfRanges, m.range(at: i).location != NSNotFound else { return nil }
                    return ns.substring(with: m.range(at: i))
                }
                return FileRef(path: group(1) ?? "", line: group(2).flatMap { Int($0) }, column: group(3).flatMap { Int($0) })
            }
        }
        return []
    }

    /// Only references that exist on disk, errors first, third-party code last.
    public func relatedFiles(directory: String, projectPath: String, limit: Int = 8) -> [FileRef] {
        var seen = Set<String>(), mine: [FileRef] = [], vendor: [FileRef] = []
        for var ref in errorRefs + otherRefs {
            var p = (ref.path as NSString).expandingTildeInPath
            if p.hasPrefix("file://") { p = String(p.dropFirst(7)) }
            let candidates = p.hasPrefix("/") ? [p] : [directory + "/" + p, projectPath + "/" + p]
            var isDir: ObjCBool = false
            guard let found = candidates.first(where: { FileManager.default.fileExists(atPath: $0, isDirectory: &isDir) && !isDir.boolValue }) else { continue }
            ref.path = URL(fileURLWithPath: found).standardizedFileURL.path
            if !seen.insert("\(ref.path):\(ref.line ?? 0)").inserted { continue }
            if ref.path.contains("/node_modules/") || ref.path.contains("/site-packages/") || ref.path.hasPrefix("/usr/") || ref.path.hasPrefix("/Library/") {
                vendor.append(ref)
            } else {
                mine.append(ref)
            }
        }
        return Array((mine + vendor).prefix(limit))
    }
}

/// `output.log` capped at `maxBytes`: when full, the newest half is kept.
public final class CappedLog {
    private let url: URL
    private let maxBytes: Int
    private var fd: Int32
    private var size = 0

    public init(url: URL, maxBytes: Int) {
        self.url = url
        self.maxBytes = max(4096, maxBytes)
        fd = open(url.path, O_RDWR | O_CREAT | O_TRUNC | O_CLOEXEC, 0o600)
    }

    deinit { if fd >= 0 { close(fd) } }

    public func append(_ data: Data) {
        guard fd >= 0 else { return }
        var data = data
        if data.count > maxBytes / 2 { data = data.suffix(maxBytes / 2) }
        if size + data.count > maxBytes { trim() }
        lseek(fd, 0, SEEK_END)
        if FileIO.writeAll(fd, data) { size += data.count }
    }

    private func trim() {
        let keep = maxBytes / 2 - 64
        var buf = [UInt8](repeating: 0, count: min(keep, size))
        let n = pread(fd, &buf, buf.count, off_t(size - buf.count))
        var kept = Data(buf.prefix(max(0, n)))
        if let nl = kept.firstIndex(of: 0x0A) { kept = kept[kept.index(after: nl)...] }
        var out = Data("[BuildBeacon: earlier output trimmed]\n".utf8)
        out.append(kept)
        ftruncate(fd, 0)
        lseek(fd, 0, SEEK_SET)
        FileIO.writeAll(fd, out)
        size = out.count
    }
}
