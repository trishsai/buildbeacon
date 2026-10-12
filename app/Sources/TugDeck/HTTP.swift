import Foundation
import Network

struct HTTPRequest {
    var method: String
    var path: String
    var headers: [String: String]
    var body: Data

    enum Parsed { case complete(HTTPRequest), incomplete, reject(Int) }

    static func parse(_ data: Data, maxHeader: Int, maxBody: Int) -> Parsed {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return data.count >= maxHeader ? .reject(431) : .incomplete }
        guard end.lowerBound - data.startIndex <= maxHeader else { return .reject(431) }
        guard let head = String(data: data[data.startIndex..<end.lowerBound], encoding: .utf8) else { return .reject(400) }
        var lines = head.components(separatedBy: "\r\n")
        let first = lines.removeFirst().split(separator: " ")
        guard first.count == 3, first[2].hasPrefix("HTTP/1."), first[1].hasPrefix("/") else { return .reject(400) }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { return .reject(400) }
            let name = line[..<colon].lowercased()
            if headers[name] != nil && ["host", "authorization", "content-length", "origin"].contains(name) { return .reject(400) }
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        if headers["transfer-encoding"] != nil { return .reject(400) }
        var length = 0
        if let text = headers["content-length"] {
            guard let n = Int(text), n >= 0 else { return .reject(400) }
            length = n
        }
        guard length <= maxBody else { return .reject(413) }
        let body = data[end.upperBound...]
        guard body.count >= length else { return .incomplete }
        let path = String(first[1].split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)[0])
        return .complete(HTTPRequest(method: String(first[0]), path: path, headers: headers, body: Data(body.prefix(length))))
    }
}

/// Where a connection comes from.
struct Peer {
    let bytes: [UInt8]
    let address: String

    init?(_ endpoint: NWEndpoint) {
        guard case .hostPort(let host, _) = endpoint else { return nil }
        switch host {
        case .ipv4(let a): bytes = [UInt8](a.rawValue)
        case .ipv6(let a):
            let b = [UInt8](a.rawValue)
            bytes = b.prefix(12) == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff] ? Array(b.suffix(4)) : b
        default: return nil
        }
        address = bytes.map(String.init).joined(separator: ".")
    }

    var isLoopback: Bool {
        bytes.count == 4 ? bytes[0] == 127 : bytes == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1]
    }

    /// Home, office, link-local and Tailscale ranges; never the open internet.
    var isPrivate: Bool {
        if bytes.count == 4 {
            return bytes[0] == 10 || (bytes[0] == 172 && (16...31).contains(bytes[1])) || (bytes[0] == 192 && bytes[1] == 168)
                || (bytes[0] == 169 && bytes[1] == 254) || (bytes[0] == 100 && (64...127).contains(bytes[1]))
        }
        return (bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80) || bytes[0] & 0xfe == 0xfc
    }
}

public enum LocalNetwork {
    /// This Mac's IPv4 addresses on the local network, Ethernet and Wi-Fi first.
    public static func addresses() -> [String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var found: [(String, String)] = []
        var p = list
        while let i = p {
            defer { p = i.pointee.ifa_next }
            guard let sa = i.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET),
                  i.pointee.ifa_flags & UInt32(IFF_UP) != 0, i.pointee.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            found.append((String(cString: i.pointee.ifa_name), String(cString: host)))
        }
        return found.sorted { ($0.0.hasPrefix("en") ? 0 : 1, $0.0) < ($1.0.hasPrefix("en") ? 0 : 1, $1.0) }.map(\.1)
    }

    /// `name.local`, as Bonjour advertises this Mac.
    public static var localName: String {
        let host = ProcessInfo.processInfo.hostName.lowercased()
        return host.hasSuffix(".local") ? host : host.split(separator: ".").first.map { "\($0).local" } ?? host
    }

    /// Names a client may use to reach this Mac.
    static func names() -> Set<String> { Set(addresses() + [localName]) }
}
