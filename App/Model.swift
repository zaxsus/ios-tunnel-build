import SwiftUI
import NetworkExtension

struct Batch: Decodable, Sendable {
    struct Item: Decodable, Sendable { let Name, Kind, Config: String }
    let Items: [Item]
    let Skipped: Int
    var plan: Subscription? = nil

    static func load(_ input: String) async throws -> Batch {
        var plan: Subscription?
        var source = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if source.lowercased().hasPrefix("https://"), !source.contains("\n") {
            guard let url = URL(string: source), url.host != nil else { throw Issue.download }
            let session = URLSession(configuration: .ephemeral)
            defer { session.invalidateAndCancel() }
            let (bytes, response) = try await session.bytes(for: URLRequest(url: url, timeoutInterval: 20))
            guard response.url?.scheme == "https", let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else { throw Issue.download }
            plan = Subscription(http, source: source)
            var data = Data()
            for try await byte in bytes {
                guard data.count < 2_000_000 else { throw Issue.download }
                data.append(byte)
            }
            source = String(decoding: data, as: UTF8.self)
        }
        guard source.utf8.count <= 2_000_000, !source.utf8.contains(0),
              let result = source.withCString({ HelloBPNParse($0) }) else { throw Issue.input }
        defer { free(result) }
        var batch = try JSONDecoder().decode(Batch.self, from: Data(String(cString: result).utf8))
        guard !batch.Items.isEmpty else { throw Issue.input }
        batch.plan = plan
        return batch
    }
}

@MainActor @Observable final class Model {
    var servers = [Server]()
    var selected = UserDefaults.standard.string(forKey: "selected") ?? ""
    var current: Server? { servers.first { $0.id.uuidString == selected } ?? servers.first }
    var status = NEVPNStatus.disconnected
    var since: Date?
    var busy = true
    var error: String?
    var manager: NETunnelProviderManager?
    var active: Bool { status == .connected }
    var locked: Bool { busy || (status != .disconnected && status != .invalid) }
    var extensionID: String { (Bundle.main.bundleIdentifier ?? "") + ".Tunnel" }
    var title: String {
        if busy { return "Подождите…" }
        switch status {
        case .connected: return "Подключено"
        case .connecting: return "Подключение…"
        case .reasserting: return "Переподключение…"
        case .disconnecting: return "Отключение…"
        default: return "Отключено"
        }
    }

    func restore() async {
        defer { busy = false }
        do {
            servers = try Vault.read()
            manager = try await NETunnelProviderManager.loadAllFromPreferences().first {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == extensionID
            }
            refresh()
        } catch { self.error = error.localizedDescription }
    }

    func refresh() {
        let previous = status
        status = manager?.connection.status ?? .disconnected
        since = manager?.connection.connectedDate
        if status == .disconnected && previous == .connecting { error = Issue.connection.rawValue }
        if locked, let proto = manager?.protocolConfiguration as? NETunnelProviderProtocol,
           let id = proto.providerConfiguration?["id"] as? String { selected = id }
    }

    func select(_ server: Server?) {
        selected = server?.id.uuidString ?? ""
        UserDefaults.standard.set(selected, forKey: "selected")
    }

    func save(_ values: [Server]) throws {
        guard !locked else { throw Issue.busy }
        try Vault.write(values)
        servers = values
        select(current)
    }

    func replace(_ batch: Batch) throws {
        guard let plan = batch.plan else { throw Issue.input }
        let old = servers.filter { $0.plan?.source == plan.source }
        let chosen = current
        var seen = Set<String>()
        let fresh = batch.Items.filter { seen.insert($0.Config).inserted }.map { item in
            Server(id: old.first { $0.config == item.Config }?.id ?? UUID(), name: item.Name, kind: item.Kind, config: item.Config, plan: plan)
        }
        try save(servers.filter { $0.plan?.source != plan.source } + fresh)
        select(fresh.first { $0.id == chosen?.id } ?? fresh.first { $0.name == chosen?.name } ?? fresh.first)
    }

    func toggle(dns: String, keep: Bool) async {
        guard !busy else { return }
        if locked { manager?.connection.stopVPNTunnel(); return }
        guard let server = current else { return }
        busy = true
        defer { busy = false }
        do {
            let item = manager ?? NETunnelProviderManager()
            let proto = NETunnelProviderProtocol()
            proto.providerBundleIdentifier = extensionID
            proto.serverAddress = "HELLO BPN"
            proto.disconnectOnSleep = !keep
            proto.providerConfiguration = ["id": server.id.uuidString, "dns": dns, "lan": UserDefaults.standard.bool(forKey: "lan")]
            item.protocolConfiguration = proto
            item.localizedDescription = "HELLO BPN"
            item.isEnabled = true
            try await item.saveToPreferences()
            try await item.loadFromPreferences()
            manager = item
            try item.connection.startVPNTunnel()
            refresh()
        } catch { self.error = Issue.connection.rawValue }
    }
}
