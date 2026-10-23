import Foundation

/// Best effort removal of credentials before text leaves the machine. Not a guarantee.
public enum Redactor {
    private static let rules: [(NSRegularExpression, String)] = [
        (#"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(-----END [A-Z ]*PRIVATE KEY-----|$)"#, "[REDACTED PRIVATE KEY]"),
        (#"\bsk-[A-Za-z0-9_\-]{12,}"#, "[REDACTED]"),
        (#"\b(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}|\bgithub_pat_[A-Za-z0-9_]{20,}"#, "[REDACTED]"),
        (#"\bAKIA[0-9A-Z]{16}\b"#, "[REDACTED]"),
        (#"\bAIza[0-9A-Za-z_\-]{30,}"#, "[REDACTED]"),
        (#"\bxox[abprs]-[A-Za-z0-9\-]{10,}"#, "[REDACTED]"),
        (#"(?<![A-Za-z0-9_\-])eyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}"#, "[REDACTED JWT]"),
        (#"(?i)\b(bearer|basic)\s+[A-Za-z0-9._~+/=\-]{12,}"#, "$1 [REDACTED]"),
        (#"(?<![a-zA-Z0-9+.\-])([a-zA-Z][a-zA-Z0-9+.\-]{0,30}://[^\s/:@]{1,200}):[^\s/@]{1,500}@"#, "$1:[REDACTED]@"),
        (#"(?i)((password|passwd|secret|token|api[_\-]?key|private[_\-]?key|access[_\-]?key|credential)[A-Z0-9_\-]{0,40}["']?\s{0,8}[:=]\s{0,8})("[^"]*"|'[^']*'|[^\s,;]+)"#, "$1[REDACTED]"),
        (#"(?i)(--(password|token|secret|api-key)[= ])\S+"#, "$1[REDACTED]"),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    public static func redact(_ s: String) -> String {
        var out = s
        for (re, template) in rules {
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: template)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return out.replacingOccurrences(of: home, with: "~")
    }
}
