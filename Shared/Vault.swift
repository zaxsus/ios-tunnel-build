import Foundation
import Security

struct Server: Identifiable, Codable {
    var id = UUID()
    var name: String
    var kind: String
    let config: String
    var plan: Subscription? = nil
    var serverDescription: String? = nil
}

enum Issue: String, LocalizedError {
    case storage = "Не удалось сохранить серверы на этом устройстве."
    case missing = "Выберите сервер заново."
    case html = "Сервер вернул веб-страницу. Выберите HELLO BPN в User-Agent и проверьте правила Remnawave."
    case demand = "Для автоподключения нужна общая группа приложения. Отключите On Demand для ручного запуска."
    case empty = "Подписка пустая. Проверьте доступные серверы в панели."
    case json = "В JSON не найден подходящий outbound Xray. Проверьте формат и параметры транспорта."
    case input = "Не удалось прочитать профиль. Проверьте формат и параметры."
    case download = "Не удалось загрузить подписку по HTTPS."
    case busy = "Сначала отключите VPN."
    case tunnel = "Не удалось открыть интерфейс VPN."
    case core = "Ядро не смогло запустить конфигурацию."
    case connection = "Не удалось запустить VPN. Проверьте разрешение и профиль."
    var errorDescription: String? { rawValue }
}

enum Vault {
    private static func file() throws -> URL {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return directory.appendingPathComponent("servers.json")
    }

    private static func legacy() -> [Server] {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "VaultGroup") as? String else { return [] }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccessGroup as String: group,
            kSecAttrService as String: "HelloBPN.profiles.v1",
            kSecAttrAccount as String: "local",
            kSecReturnData as String: true
        ]
        var value: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess, let bytes = value as? Data else { return [] }
        return (try? JSONDecoder().decode([Server].self, from: bytes)) ?? []
    }

    static var shared: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "GeoGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent("tunnel.json")
    }

    static func clearShared() {
        if let shared { try? FileManager.default.removeItem(at: shared) }
    }

    static func storeForDemand(_ server: Server) throws {
        guard let shared else { throw Issue.demand }
        try JSONEncoder().encode(server).write(to: shared, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func read() throws -> [Server] {
        let url = try file()
        if FileManager.default.fileExists(atPath: url.path) {
            return try JSONDecoder().decode([Server].self, from: Data(contentsOf: url))
        }
        let migrated = legacy()
        if !migrated.isEmpty { try write(migrated) }
        return migrated
    }

    static func write(_ servers: [Server]) throws {
        let url = try file()
        try JSONEncoder().encode(servers).write(to: url, options: [.atomic, .completeFileProtection])
        var local = url
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try? local.setResourceValues(flags)
    }
}
