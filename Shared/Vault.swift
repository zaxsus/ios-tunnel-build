import Foundation
import Security

struct Server: Identifiable, Codable {
    var id = UUID()
    var name: String
    var kind: String
    let config: String
    var plan: Subscription? = nil
}

enum Issue: String, LocalizedError {
    case storage = "Нет доступа к связке ключей HelloBPN."
    case missing = "Выберите сервер заново."
    case html = "Сервер вернул веб-страницу. Выберите HELLO BPN в User-Agent и проверьте правила Remnawave."
    case limit = "Достигнут лимит устройств. Удалите старое устройство в панели."
    case hwid = "Провайдер требует HWID. Включите передачу в настройках устройства."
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
    static func query() throws -> [String: Any] {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "VaultGroup") as? String else { throw Issue.storage }
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrAccessGroup as String: group,
                kSecAttrService as String: "HelloBPN.profiles.v1",
                kSecAttrAccount as String: "local"]
    }
    static func read() throws -> [Server] {
        var q = try query()
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let data = item as? Data else { throw Issue.storage }
        return try JSONDecoder().decode([Server].self, from: data)
    }
    static func write(_ servers: [Server]) throws {
        let q = try query()
        let data = try JSONEncoder().encode(servers)
        guard data.count <= 3_000_000 else { throw Issue.storage }
        let fields: [String: Any] = [kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(q as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(q.merging(fields) { _, value in value } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Issue.storage }
    }
}
