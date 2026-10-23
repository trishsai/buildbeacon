import Foundation

public enum BeaconHome {
    /// `BUILDBEACON_HOME` overrides (tests, demos).
    public static func url(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let h = environment["BUILDBEACON_HOME"], !h.isEmpty {
            return URL(fileURLWithPath: (h as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/BuildBeacon", isDirectory: true)
    }
}

enum FileIO {
    static func makePrivateDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        chmod(url.path, 0o700)
    }

    /// Temp file + rename, so readers never see a partial file.
    static func writeAtomically(_ data: Data, to url: URL, mode: mode_t = 0o600) throws {
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".tmp-\(getpid())-\(UUID().uuidString.prefix(8))")
        let fd = open(tmp.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, mode)
        guard fd >= 0 else { throw posix("create \(tmp.path)") }
        fchmod(fd, mode)
        let ok = writeAll(fd, data)
        close(fd)
        guard ok, rename(tmp.path, url.path) == 0 else {
            let e = posix("write \(url.path)")
            unlink(tmp.path)
            throw e
        }
    }

    @discardableResult
    static func writeAll(_ fd: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) -> Bool in
            var off = 0
            while off < buf.count {
                let n = write(fd, buf.baseAddress! + off, buf.count - off)
                if n < 0 {
                    if errno == EINTR { continue }
                    if errno == EAGAIN { usleep(2000); continue }
                    return false
                }
                off += n
            }
            return true
        }
    }

    static func posix(_ what: String) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSLocalizedDescriptionKey: "\(what): \(String(cString: strerror(errno)))"])
    }

    /// Cross-process advisory lock around a read-modify-write.
    static func withLock<T>(_ lockURL: URL, _ body: () throws -> T) rethrows -> T {
        let fd = open(lockURL.path, O_WRONLY | O_CREAT | O_CLOEXEC, 0o600)
        if fd >= 0 {
            while flock(fd, LOCK_EX) != 0 && errno == EINTR {}
        }
        defer { if fd >= 0 { flock(fd, LOCK_UN); close(fd) } }
        return try body()
    }
}

public enum BeaconJSON {
    public static func encoder(pretty: Bool = false) -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .millisecondsSince1970
        return e
    }
    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .millisecondsSince1970
        return d
    }
}
