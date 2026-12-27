import SwiftUI
import Network
import Darwin

struct DNSInput: View {
    @Binding var address: String
    @State private var draft = ""
    @Environment(\.dismiss) private var dismiss
    var value: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    var valid: Bool { IPv4Address(value) != nil || IPv6Address(value) != nil }

    var body: some View {
        Form {
            Section {
                TextField("IP-адрес DNS", text: $draft)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
            } footer: { Text("Введите IPv4 или IPv6. Для DoH откройте профиль маршрутизации.") }
            Button("Сохранить") {
                address = value
                dismiss()
            }.disabled(!valid)
        }.navigationTitle("DNS").onAppear { draft = address }
    }
}

struct LANAddresses: View {
    @State private var addresses = [String]()
    var body: some View {
        Group {
            if addresses.isEmpty { Text("Подключитесь к Wi-Fi или включите точку доступа.") }
            ForEach(addresses, id: \.self) { ip in
                LabeledContent("HTTP", value: ip + ":10809")
                LabeledContent("SOCKS5", value: ip + ":10808")
            }
        }.textSelection(.enabled).task {
            while !Task.isCancelled {
                addresses = Self.localAddresses()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    static func localAddresses() -> [String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let head = list else { return [] }
        defer { freeifaddrs(head) }
        var result = [String]()
        var item: UnsafeMutablePointer<ifaddrs>? = head
        while let current = item {
            let entry = current.pointee
            item = entry.ifa_next
            let name = String(cString: entry.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("bridge"),
                  entry.ifa_flags & UInt32(IFF_UP) != 0,
                  let addr = entry.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &buffer, socklen_t(NI_MAXHOST), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: buffer)
                if !result.contains(ip) { result.append(ip) }
            }
        }
        return result
    }
}
