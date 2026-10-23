import Foundation

/// Sends a redacted, bounded excerpt to the user's own provider, only when asked.
public enum AIExplainer {
    static let system = "You explain why a developer's command or agent run ended the way it did. Use only the log excerpt given. "
        + "Say what most likely went wrong, quote the decisive line, and suggest a next step. If the excerpt is not enough, say so. Under 150 words."
    public static let defaultAnthropicModel = "claude-opus-5-5"
    private static let maxTail = 6000

    public static func excerpt(_ r: RunRecord, tail: String) -> String {
        var parts = ["Command: \(r.commandLine)", "Result: \(r.resultDescription)", "Project folder name: \(r.projectName)"]
        if !r.errorLines.isEmpty { parts.append("Error lines:\n" + r.errorLines.map(\.text).joined(separator: "\n")) }
        if !tail.isEmpty { parts.append("End of output:\n" + tail) }
        // Redact before cutting so a secret can't survive as a fragment.
        let text = Redactor.redact(parts.joined(separator: "\n\n"))
        return text.count <= maxTail + 2000 ? text : String(text.prefix(1500)) + "\n…\n" + String(text.suffix(maxTail))
    }

    public static func model(_ s: AISettings) -> String {
        s.model.isEmpty && s.provider == .anthropic ? defaultAnthropicModel : s.model
    }

    public static func request(_ settings: AISettings, key: String, excerpt: String) throws -> URLRequest {
        var base = settings.effectiveBaseURL
        while base.hasSuffix("/") { base.removeLast() }
        let path = settings.provider == .anthropic ? (base.hasSuffix("/v1") ? "/messages" : "/v1/messages") : "/chat/completions"
        guard let url = URL(string: base + path), let host = url.host,
              url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1", "::1"].contains(host)) else {
            throw BeaconError.message("The AI endpoint must be an https URL (http only for localhost).")
        }
        let model = model(settings)
        guard !model.isEmpty else { throw BeaconError.message("Set a model name in the AI settings first.") }
        var req = URLRequest(url: url, timeoutInterval: 90)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        var body: [String: Any] = ["model": model]
        if settings.provider == .anthropic {
            req.setValue(key, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            body["max_tokens"] = 4000
            body["system"] = system
            body["messages"] = [["role": "user", "content": excerpt]]
        } else {
            if !key.isEmpty { req.setValue("Bearer \(key)", forHTTPHeaderField: "authorization") }
            body["messages"] = [["role": "system", "content": system], ["role": "user", "content": excerpt]]
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    public static func parse(_ provider: AIProviderKind, data: Data, status: Int) throws -> String {
        let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200..<300).contains(status) else {
            let detail = ((j?["error"] as? [String: Any])?["message"] as? String) ?? "no details"
            throw BeaconError.message("The provider answered \(status): \(Redactor.redact(String(detail.prefix(300))))")
        }
        let text: String?
        if provider == .anthropic {
            text = (j?["content"] as? [[String: Any]])?.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
        } else {
            text = ((j?["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String
        }
        guard let text, !text.isEmpty else { throw BeaconError.message("The provider returned no explanation.") }
        return text
    }

    /// Redirects are refused so the key is never replayed to another host.
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    public static func send(_ request: URLRequest, provider: AIProviderKind) async throws -> String {
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        return try parse(provider, data: data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
