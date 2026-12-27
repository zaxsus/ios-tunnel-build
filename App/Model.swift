import SwiftUI
import NetworkExtension
import UIKit

struct Batch: Decodable, Sendable {
    struct Item: Decodable, Sendable { let Name, Kind, Config: String }
    let Items: [Item]
    let Skipped: Int
    var plan: Subscription? = nil

    @MainActor static func load(_ input: String) async throws -> Batch {
        var plan: Subscription?
        var source = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if source.lowercased().hasPrefix("https://"), !source.contains("\n") {
            guard let url = URL(string: source), url.host != nil else { throw Issue.download }
            let session = URLSession(configuration: .ephemeral)
            defer { session.invalidateAndCancel() }
            let (bytes, response) = try await session.bytes(for: Device.request(url), delegate: RedirectGuard())
            if let http = response as? HTTPURLResponse {
                if !(200...299).contains(http.statusCode) { throw ImportFailure(text: "Сервер ответил HTTP \(http.statusCode). Проверьте адрес и срок подписки.") }
            }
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
        guard !batch.Items.isEmpty else {
            if source.lowercased().contains("<html") { throw Issue.html }
            if source.isEmpty { throw Issue.empty }
            if source.hasPrefix("{") || source.hasPrefix("[") { throw Issue.json }
            throw Issue.input
        }
        batch.plan = plan
        return batch
    }
}

@MainActor @Observable final class Model {
    var routes = (try? JSONDecoder().decode([RouteProfile].self, from: UserDefaults.standard.data(forKey: "routes") ?? Data())) ?? []
    var route: RouteProfile? { routes.first { $0.id.uuidString == UserDefaults.standard.string(forKey: "route") } }
    var events = [String]()
    func record(_ event: String) {
        events.append(Date.now.formatted(date: .omitted, time: .standard) + "  " + event)
        if events.count > 80 { events.removeFirst() }
    }
    func choose(_ profile: RouteProfile?) {
        UserDefaults.standard.set(profile?.id.uuidString, forKey: "route")
        routes = Array(routes)
    }
    func saveRoute(_ profile: RouteProfile) {
        routes.removeAll { $0.id == profile.id }
        routes.append(profile)
        UserDefaults.standard.set(try? JSONEncoder().encode(routes), forKey: "routes")
        choose(profile)
    }
    func deleteRoutes(_ indexes: IndexSet) {
        for i in indexes { if let path = routes[i].path { try? FileManager.default.removeItem(at: path) } }
        routes.remove(atOffsets: indexes)
        UserDefaults.standard.set(try? JSONEncoder().encode(routes), forKey: "routes")
    }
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
            do { servers = try Vault.read() } catch { record("Не удалось открыть сохранённые серверы") }
            manager = try await NETunnelProviderManager.loadAllFromPreferences().first {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == extensionID
            }
            refresh()
        } catch { record("Не удалось загрузить конфигурацию VPN") }
    }

    func refresh() {
        let previous = status
        status = manager?.connection.status ?? .disconnected
        since = manager?.connection.connectedDate
        if previous != status { record(title) }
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
        do { try Vault.write(values) } catch { throw Issue.storage }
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

    var importing = false
    func add(_ text: String) async {
        guard !importing else { return }
        importing = true
        defer { importing = false }
        do {
            let batch = try await Batch.load(text)
            if batch.plan != nil { try replace(batch); return }
            guard !locked else { throw Issue.busy }
            var known = Set(servers.map(\.config))
            let items = batch.Items.filter { known.insert($0.Config).inserted }.map {
                Server(name: $0.Name, kind: $0.Kind, config: $0.Config)
            }
            if !items.isEmpty {
                try save(servers + items)
                select(items.first)
            } else if let existing = servers.first(where: { $0.config == batch.Items.first?.Config }) {
                select(existing)
            }
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? Issue.download.rawValue
        }
    }

    func toggle(dns: String, keep: Bool) async {
        guard !busy else { return }
        if locked {
            do {
                if let manager, manager.isOnDemandEnabled {
                    manager.isOnDemandEnabled = false
                    try await manager.saveToPreferences()
                }
                manager?.connection.stopVPNTunnel()
            } catch { self.error = Issue.connection.rawValue }
            return
        }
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
            let defaults = UserDefaults.standard
            var options: [String: Any] = [
                "Memory": defaults.object(forKey: "memory") as? Int ?? 28,
                "Idle": defaults.object(forKey: "idle") as? Int ?? 300,
                "TCP": defaults.integer(forKey: "tcp"),
                "Sniff": defaults.object(forKey: "sniff") as? Bool ?? true,
                "Stats": defaults.bool(forKey: "stats"),
                "LAN": defaults.bool(forKey: "share"),
                "Password": defaults.string(forKey: "password") ?? ""
            ]
            if let route {
                options["Route"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(route))
                if route.needsFiles { options["Assets"] = route.path?.path }
            }
            if options["LAN"] as? Bool == true && (options["Password"] as? String ?? "").isEmpty { throw Issue.input }
            proto.providerConfiguration?["options"] = try JSONSerialization.data(withJSONObject: options)
            let demand = defaults.bool(forKey: "demand")
            if demand {
                try Vault.storeForDemand(server)
                let rule = NEOnDemandRuleConnect()
                switch defaults.string(forKey: "network") {
                case "wifi": rule.interfaceTypeMatch = .wiFi
                case "cellular": rule.interfaceTypeMatch = .cellular
                default: rule.interfaceTypeMatch = .any
                }
                item.onDemandRules = [rule]
            } else {
                item.onDemandRules = nil
                Vault.clearShared()
            }
            item.isOnDemandEnabled = demand
            item.protocolConfiguration = proto
            item.localizedDescription = "HELLO BPN"
            item.isEnabled = true
            try await item.saveToPreferences()
            try await item.loadFromPreferences()
            manager = item
            if item.connection.status == .disconnected || item.connection.status == .invalid {
                try item.connection.startVPNTunnel(options: ["config": server.config as NSString])
            }
            refresh()
        } catch { self.error = (error as? Issue ?? .connection).rawValue; record(Issue.connection.rawValue) }
    }

    func reset(_ operation: String) async {
        guard !locked else { error = Issue.busy.rawValue; return }
        busy = true
        defer { busy = false }
        let all = operation == "Полный сброс приложения"
        let defaults = UserDefaults.standard
        do {
            if all || operation == "Удалить конфигурацию туннеля" || operation == "Сбросить настройки туннеля" {
                if let manager {
                    try await manager.removeFromPreferences()
                    self.manager = nil
                    Vault.clearShared()
                }
            }
            if all || operation == "Сбросить настройки туннеля" {
                for key in ["memory","idle","tcp","sniff","stats","lan","share","password","sleep","demand","network","dns","route"] { defaults.removeObject(forKey: key) }
                routes = Array(routes)
            }
            if all || operation == "Сбросить пользовательские настройки" {
                for key in ["style","text","button","showIP","motion","haptics","agent","sendHWID"] { defaults.removeObject(forKey: key) }
            }
            if all {
                try Vault.write([])
                servers = []
                select(nil)
                deleteRoutes(IndexSet(routes.indices))
                events = []
                defaults.removeObject(forKey: "hwid")
            }
        } catch { self.error = error.localizedDescription }
    }
}

struct ImportFailure: LocalizedError {
    let text: String
    var errorDescription: String? { text }
}
