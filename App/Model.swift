import SwiftUI
import NetworkExtension
import UIKit
import UserNotifications

struct Batch: Decodable, Sendable {
    struct Item: Decodable, Sendable { let Name, Kind, Config, Description: String }
    let Items: [Item]
    let Skipped: Int
    let Hidden: Int
    var plan: Subscription? = nil

    @MainActor static func load(_ input: String) async throws -> Batch {
        var plan: Subscription?
        var source = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.contains("\n"), let url = URL(string: source), Device.accepts(url) else {
            throw ImportFailure(text: "Ссылка не поддерживается.")
        }
        do {
            let session = URLSession(configuration: .ephemeral)
            defer { session.invalidateAndCancel() }
            let (bytes, response) = try await session.bytes(for: Device.request(url), delegate: RedirectGuard())
            if let http = response as? HTTPURLResponse {
                if !(200...299).contains(http.statusCode) { throw ImportFailure(text: "Сервер ответил HTTP \(http.statusCode). Проверьте адрес и срок подписки.") }
            }
            guard response.url?.scheme == "https", let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else { throw Issue.download }
            guard http.value(forHTTPHeaderField: "X-Hello-BPN") == "1" else {
                throw ImportFailure(text: "Ссылка не поддерживается.")
            }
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
        guard !batch.Items.isEmpty || (batch.Hidden > 0 && batch.Skipped == 0) else {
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
    var journal = ""
    var probing = false
    var delays = [UUID: Int]()
    func measure() async {
        guard !probing else { return }
        probing = true
        delays = [:]
        defer { probing = false }
        let targets = servers.map { ($0.id, $0.config) }
        await withTaskGroup(of: (UUID, Int).self) { group in
            var count = 0
            for (id, config) in targets {
                if count == 6, let (key, ms) = await group.next() {
                    delays[key] = ms
                    count -= 1
                }
                if Task.isCancelled { break }
                group.addTask { (id, config.withCString { Int(HelloBPNProbe($0)) }) }
                count += 1
            }
            for await (key, ms) in group { delays[key] = ms }
        }
    }

    private var reminders: Task<Void, Never>?
    func schedule() {
        reminders?.cancel()
        let plans = servers.compactMap(\.plan)
        reminders = Task {
            let center = UNUserNotificationCenter.current()
            let pending = await center.pendingNotificationRequests()
            guard !Task.isCancelled else { return }
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("expiry.") })
            var seen = Set<String>()
            for plan in plans where seen.insert(plan.source).inserted {
                guard let end = plan.expiry, end > .now else { continue }
                guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
                for hours in [72, 24, 1] {
                    let delay = end.timeIntervalSinceNow - Double(hours * 3600)
                    guard delay > 0 else { continue }
                    guard !Task.isCancelled else { return }
                    let message = UNMutableNotificationContent()
                    message.title = "Подписка скоро закончится"
                    message.body = plan.title + " · до " + end.formatted(date: .abbreviated, time: .shortened)
                    message.sound = .default
                    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
                    try? await center.add(UNNotificationRequest(identifier: "expiry.\(seen.count).\(hours)", content: message, trigger: trigger))
                }
            }
        }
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
            do {
                servers = try Vault.read().filter { item in
                    item.name.withCString { name in
                        item.config.withCString { HelloBPNHidden(name, $0) == 0 }
                    }
                }
                schedule()
            } catch { self.error = Issue.storage.rawValue }
            manager = try await NETunnelProviderManager.loadAllFromPreferences().first {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == extensionID
            }
            refresh()
        } catch { manager = nil }
    }

    func refresh() {
        let previous = status
        status = manager?.connection.status ?? .disconnected
        since = manager?.connection.connectedDate
        if status == .connecting { journal = "" }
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
        schedule()
        select(current)
    }

    func replace(_ batch: Batch) throws {
        guard let plan = batch.plan else { throw Issue.input }
        let old = servers.filter { $0.plan?.source == plan.source }
        let chosen = current
        var seen = Set<String>()
        let fresh = batch.Items.filter { seen.insert($0.Config).inserted }.map { item in
            Server(id: old.first { $0.config == item.Config }?.id ?? UUID(), name: item.Name, kind: item.Kind, config: item.Config, plan: plan, serverDescription: item.Description.isEmpty ? nil : item.Description)
        }
        if fresh.isEmpty {
            if !old.isEmpty { try save(servers.filter { $0.plan?.source != plan.source }) }
            throw ImportFailure(text: "В подписке нет доступных для HELLO BPN серверов.")
        }
        try save(servers.filter { $0.plan?.source != plan.source } + fresh)
        select(fresh.first { $0.id == chosen?.id } ?? fresh.first { $0.name == chosen?.name } ?? fresh.first)
    }

    var importing = false
    func add(_ text: String, name: String = "", hidden: Bool? = nil) async {
        guard !importing else { return }
        importing = true
        defer { importing = false }
        do {
            var batch = try await Batch.load(text)
            let previous = servers.first { $0.plan?.source == batch.plan?.source }?.plan
            let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty || previous?.custom == true {
                batch.plan?.title = title.isEmpty ? (previous?.title ?? "HELLO BPN") : title
                batch.plan?.custom = true
            }
            batch.plan?.hidden = hidden ?? previous?.hidden
            try replace(batch)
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
        } catch { self.error = (error as? Issue ?? .connection).rawValue }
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
                journal = ""; delays = [:]; schedule()
                defaults.removeObject(forKey: "hwid")
            }
        } catch { self.error = error.localizedDescription }
    }
}

struct ImportFailure: LocalizedError {
    let text: String
    var errorDescription: String? { text }
}
