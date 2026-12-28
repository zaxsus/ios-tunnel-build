import SwiftUI
import CryptoKit

struct RouteProfile: Codable, Identifiable {
    var id = UUID()
    var title = ""
    var global = true
    var proxy = ""
    var direct = "10.0.0.0/8\n172.16.0.0/12\n192.168.0.0/16\n127.0.0.0/8\n169.254.0.0/16\nfc00::/7\nfe80::/10\n::1/128"
    var block = ""
    var separate = false
    var strategy = "AsIs"
    var remote = "1.1.1.1"
    var local = "https://dns.google/dns-query"
    var trim = true
    var site = "https://raw.githubusercontent.com/runetfreedom/russia-v2ray-rules-dat/release/geosite.dat"
    var ip = "https://raw.githubusercontent.com/runetfreedom/russia-v2ray-rules-dat/release/geoip.dat"

    static var folder: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "GeoGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }
    var path: URL? { Self.folder?.appendingPathComponent(id.uuidString) }
    var needsFiles: Bool { [proxy, direct, block].contains { $0.contains("geosite:") || $0.contains("geoip:") } }

    func download() async throws {
        guard let path else { throw Issue.storage }
        let fm = FileManager.default
        let staging = path.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        for (name, address) in [("geosite", site), ("geoip", ip)] {
            guard let url = URL(string: address), url.scheme == "https" else { throw Issue.download }
            let (temp, response) = try await URLSession.shared.download(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  response.url?.scheme == "https",
                  let count = try temp.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  count > 0, count < 100_000_000 else { throw Issue.download }
            try fm.moveItem(at: temp, to: staging.appendingPathComponent(name + ".dat"))
        }
        try prepare(at: staging)
        if fm.fileExists(atPath: path.path) { _ = try fm.replaceItemAt(path, withItemAt: staging) }
        else { try fm.moveItem(at: staging, to: path) }
    }

    func prepare(at directory: URL) throws {
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("active"), withIntermediateDirectories: true)
        let json = String(decoding: try JSONEncoder().encode(self), as: UTF8.self)
        let result = directory.path.withCString { path in json.withCString { HelloBPNPrepare(path, $0) } }
        if result != 0 { throw Issue.input }
    }
}

struct Routes: View {
    let model: Model
    @State private var draft: RouteProfile?
    var body: some View {
        List {
            Section {
                Button { model.choose(nil) } label: { choice("Правила сервера", selected: model.route == nil) }
                ForEach(model.routes) { profile in
                    HStack {
                        Button { model.choose(profile) } label: { choice(profile.title, selected: model.route?.id == profile.id) }
                        Button("Изменить", systemImage: "slider.horizontal.3") { draft = profile }.labelStyle(.iconOnly)
                    }.buttonStyle(.borderless)
                }.onDelete { indexes in model.deleteRoutes(indexes) }
                Button("Создать профиль", systemImage: "plus") { draft = RouteProfile() }
            } footer: {
                Text("Выбранный профиль заменяет правила сервера. Изменения действуют при следующем подключении.")
            }
            Section("Запросы подписки") { AgentPicker() }
        }
        .navigationTitle("Маршрутизация")
        .sheet(item: $draft) { profile in RouteEditor(model: model, draft: profile) }
    }
    func choice(_ name: String, selected: Bool) -> some View {
        HStack { Text(name); Spacer(); if selected { Image(systemName: "checkmark") } }
    }
}

struct RouteEditor: View {
    let model: Model
    @State var draft: RouteProfile
    @State private var working = false
    @State private var message = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label { TextField("Название профиля", text: $draft.title) } icon: { Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(iris) }
                    Picker("По умолчанию", selection: $draft.global) {
                        Text("Через прокси").tag(true)
                        Text("Напрямую").tag(false)
                    }.pickerStyle(.segmented)
                } header: { Text("Основной маршрут") }
                DisclosureGroup("Геофайлы") {

                    TextField("geosite.dat", text: $draft.site)
                    TextField("geoip.dat", text: $draft.ip)
                    Toggle("Оставить только выбранные категории", isOn: $draft.trim)
                    Button("Загрузить геофайлы") {
                        working = true
                        Task {
                            defer { working = false }
                            do { try await draft.download(); message = "Геофайлы загружены" }
                            catch { message = "Ошибка загрузки. Проверьте URL и группу приложения." }
                        }
                    }
                    if working { ProgressView() }

                }.autocorrectionDisabled().textInputAutocapitalization(.never)
                if !message.isEmpty { Text(message).font(.footnote) }
                Section("Исключения") {

                    NavigationLink("Через прокси") { RuleInput(title: "Через прокси", value: $draft.proxy, example: "geosite:google\ntiktok.com") }
                    NavigationLink("Напрямую") { RuleInput(title: "Напрямую", value: $draft.direct, example: "192.168.0.0/16\ngeoip:ru") }
                    NavigationLink("Блокировать") { RuleInput(title: "Блокировать", value: $draft.block, example: "geosite:category-ads-all") }
                    Picker("Стратегия доменов", selection: $draft.strategy) {
                        ForEach(["AsIs","IPIfNonMatch","IPOnDemand"], id: \.self) { Text($0) }
                    }
                }
                Section("DNS") {
                    Toggle("Раздельный DNS", isOn: $draft.separate)
                    if draft.separate {
                        Resolver(title: "Удалённый DNS", value: $draft.remote, doh: "https://cloudflare-dns.com/dns-query", udp: "1.1.1.1")
                        Resolver(title: "Локальный DNS", value: $draft.local, doh: "https://dns.google/dns-query", udp: "8.8.8.8")
                    }
                }
            }.disabled(working)
            .navigationTitle(model.routes.contains { $0.id == draft.id } ? "Профиль" : "Новый профиль").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        do {
                            if draft.needsFiles {
                                guard let path = draft.path else { throw Issue.storage }
                                try draft.prepare(at: path)
                            }
                            model.saveRoute(draft)
                            dismiss()
                        } catch { message = "Загрузите геофайлы для выбранных категорий." }
                    }.disabled(working || draft.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct RuleInput: View {
    let title: String
    @Binding var value: String
    let example: String
    var body: some View {
        Form {
            Section {
                TextEditor(text: $value).frame(minHeight: 230).font(.body.monospaced())
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
            } footer: {
                Text("По одному правилу на строку. Приоритет у блокировки, затем прямого доступа.\n\n" + example)
            }
        }.navigationTitle(title)
    }
}

struct Resolver: View {
    let title: String
    @Binding var value: String
    let doh, udp: String
    var body: some View {
        Picker(title, selection: Binding(get: { value.hasPrefix("https://") }, set: { value = $0 ? doh : udp })) {
            Text("DoH").tag(true)
            Text("DoU").tag(false)
        }
        TextField(title, text: $value).autocorrectionDisabled().textInputAutocapitalization(.never)
    }
}
