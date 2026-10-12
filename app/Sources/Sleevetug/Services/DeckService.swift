import Foundation
import TugCore
import TugDeck

struct DeckStatus: Hashable {
    var running = false
    var port: Int?
    var lan = false
    /// Opens the deck in a browser on this Mac. Contains the access token: don't log it.
    var url: URL?
    /// For another device on the network; show as a QR code. Contains the pairing token.
    var pairingURL: URL?
    /// Browsers and plugins currently connected.
    var clients = 0
    var error: String?
}

/// Keeps the deck server in step with the settings.
@MainActor final class DeckService {
    private var server: DeckServer?
    private var applied: DeckSettings?
    private(set) var status = DeckStatus() { didSet { if status != oldValue { onChange(status) } } }
    var onChange: (DeckStatus) -> Void = { _ in }

    /// Next to the executable's resources in the app, or in SwiftPM's resource bundle for a plain build.
    static var assets: URL? {
        let resources = Bundle.main.resourceURL, plain = Bundle.main.bundleURL.appendingPathComponent("Sleevetug_Sleevetug.bundle")
        return [resources?.appendingPathComponent("deck"), plain.appendingPathComponent("deck"), plain.appendingPathComponent("Contents/Resources/deck")]
            .compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("index.html").path) }
    }

    func apply(_ settings: DeckSettings, home: URL, controller: DeckController) {
        guard settings != applied else { return }
        applied = settings
        stop()
        guard settings.enabled else { return }
        guard let assets = Self.assets else { status.error = "The deck page is missing from this build."; return }
        let server = DeckServer(home: home, assets: assets,
                                state: { audience in MainActor.assumeIsolated { controller.state(for: audience) } },
                                perform: { action, audience in MainActor.assumeIsolated { controller.perform(action, audience: audience) } })
        server.onClientsChange = { [weak self] n in MainActor.assumeIsolated { self?.status.clients = n } }
        self.server = server
        let port = UInt16(clamping: max(0, settings.port))
        server.start(port: port, lan: settings.lan) { [weak self, weak server] result in
            MainActor.assumeIsolated {
                guard let self, let server, self.server === server else { return }
                switch result {
                case .success: self.describe(lan: settings.lan)
                case .failure(let error): self.status = DeckStatus(error: "The deck could not start: \(error.localizedDescription)")
                }
            }
        }
    }

    private func describe(lan: Bool) {
        guard let server else { return }
        let (port, token) = server.localAccess
        var s = DeckStatus(running: true, port: Int(port), lan: lan, url: URL(string: "http://127.0.0.1:\(port)/#t=\(token)"))
        if lan {
            if let host = LocalNetwork.addresses().first { s.pairingURL = URL(string: "http://\(host):\(port)/#t=\(server.pairingToken)") }
            else { s.error = "This Mac has no local network address right now." }
        }
        s.clients = status.clients
        status = s
    }

    func publish() { server?.publish() }

    func revokePairing() {
        server?.revokePairing()
        if status.running { describe(lan: status.lan) }
    }

    func stop() {
        server?.stop()
        server = nil
        status = DeckStatus()
    }

    func shutdown() { applied = nil; stop() }
}
