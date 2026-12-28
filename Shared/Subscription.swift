import Foundation

struct Subscription: Codable, Sendable {
    let source: String
    var title: String
    let announcement: String
    let used: Int64?
    let total: Int64?
    let expiry: Date?
    var custom: Bool? = nil
    var hidden: Bool? = nil
    var fetched = Date.now

    init(_ response: HTTPURLResponse, source: String) {
        self.source = source
        func field(_ key: String) -> String {
            let raw = response.value(forHTTPHeaderField: key)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if raw.lowercased().hasPrefix("base64:") {
                guard let data = Data(base64Encoded: String(raw.dropFirst(7))) else { return "" }
                return String(decoding: data, as: UTF8.self)
            }
            return raw
        }
        let name = field("profile-title")
        title = name.isEmpty ? (URL(string: source)?.host ?? "Подписка") : name
        announcement = field("announce")
        var values = [String:Int64]()
        for part in field("subscription-userinfo").split(separator: ";") {
            let pair = part.split(separator: "=").map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2, let n = Int64(pair[1]), n >= 0 { values[pair[0].lowercased()] = n }
        }
        if let up = values["upload"], let down = values["download"], up <= Int64.max - down { used = up + down }
        else { used = nil }
        total = values["total"]
        expiry = values["expire"].flatMap { $0 > 0 && $0 < 253402300800 ? Date(timeIntervalSince1970: Double($0)) : nil }
    }
}
