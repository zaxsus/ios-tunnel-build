import SwiftUI
import NetworkExtension
import UniformTypeIdentifiers

@main struct HelloBPNApp: App {
    var body: some Scene {
        WindowGroup { Root().preferredColorScheme(.dark).tint(iris) }
    }
}

struct Root: View {
    @State private var model = Model()
    @AppStorage("lan") private var lan = false
    @AppStorage("showIP") private var showIP = false
    @State private var tab = 0
    @State private var preview = false
    @State private var importing = false
    @State private var search = ""
    @State private var editing: Server?
    @State private var rename = ""
    @State private var deleting: Server?
    @State private var info = ""
    @AppStorage("dns") private var dns = "1.1.1.1"
    @AppStorage("sleep") private var keep = true
    @AppStorage("haptics") private var haptics = true
    @AppStorage("motion") private var motion = true
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TabView(selection: $tab) {
            Tab("Главная", systemImage: "house", value: 0) { page { home } }
            Tab("Серверы", systemImage: "square.3.layers.3d", value: 1) { page { servers } }
            Tab("Настройки", systemImage: "gearshape", value: 2) { page { settings } }
        }
        .task {
            #if targetEnvironment(simulator) && DEBUG
            if let value = ProcessInfo.processInfo.environment["HELLOBPN_PREVIEW"], let index = Int(value) {
                let names = ["Нидерланды","Германия","Финляндия","Франция","Швеция","Япония"]
                let types = ["VLESS · REALITY","VLESS · TLS","Hysteria 2","VMess · TLS","Trojan · TLS","Shadowsocks"]
                model.servers = zip(names, types).map { Server(name: $0.0, kind: $0.1, config: "") }
                let response = HTTPURLResponse(url: URL(string: "https://example.org")!, statusCode: 200, httpVersion: nil, headerFields: ["profile-title":"HELLO BPN Plus","announce":"Спасибо, что вы с нами!","subscription-userinfo":"upload=2400000000; download=30000000000; total=100000000000; expire=\(Int(Date.now.timeIntervalSince1970)+1814400)"])!
                model.servers[0].plan = Subscription(response, source: "https://example.org")
                model.status = .connected
                model.since = Date().addingTimeInterval(-1458)
                model.busy = false
                preview = true
                tab = index
                return
            }
            #endif
            await model.restore()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NEVPNStatusDidChange)) { _ in model.refresh() }
        .onChange(of: phase) { _, p in if p == .active && model.manager != nil { model.refresh() } }
        .sheet(isPresented: $importing) { ImportSheet(model: model) }
        .alert("HELLO BPN", isPresented: Binding(get: { model.error != nil || !info.isEmpty }, set: { if !$0 { model.error = nil; info = "" } })) {
            Button("Закрыть") {}
        } message: { Text(model.error ?? info) }
        .alert("Название сервера", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("Название", text: $rename)
            Button("Сохранить") {
                if var item = editing {
                    item.name = rename.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !item.name.isEmpty { update(model.servers.map { $0.id == item.id ? item : $0 }) }
                }
            }
            Button("Отмена", role: .cancel) {}
        }
        .confirmationDialog("Удалить сервер?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { item in
            Button("Удалить", role: .destructive) { update(model.servers.filter { $0.id != item.id }) }
        }
    }

    private func update(_ items: [Server]) {
        do { try model.save(items) } catch { model.error = error.localizedDescription }
    }

    private func page<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ZStack {
            Backdrop()
            ScrollView {
                VStack(spacing: 10) {
                    HStack {
                        if tab == 0 {
                            Image("Smile").renderingMode(.template).resizable().frame(width: 35, height: 22).foregroundStyle(iris)
                            Text("HELLO BPN").font(.title3.weight(.black))
                        } else {
                            Text(tab == 1 ? "Серверы" : "Настройки").font(.largeTitle.bold())
                        }
                        Spacer()
                        if tab != 2 {
                            Button { importing = true } label: { Image(systemName: "plus").frame(width: 44, height: 44) }
                                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle())
                                .accessibilityLabel("Добавить сервер")
                        }
                    }.frame(minHeight: 70)
                    content()
                }.padding(.horizontal, 22).padding(.bottom, 25)
            }.scrollIndicators(.hidden)
        }
    }

    private var home: some View {
        VStack(spacing: 6) {
            ZStack {
                Wave(active: model.active, moving: motion && tab == 0)
                Button {
                    if model.current == nil { importing = true }
                    else { Task { await model.toggle(dns: dns, keep: keep) } }
                } label: {
                    Image(systemName: "power").font(.system(size: 41, weight: .light))
                        .foregroundStyle(model.active ? ocean : .white)
                        .shadow(color: model.active ? ocean : iris, radius: 10)
                        .frame(width: 111, height: 111)
                }
                .buttonStyle(.plain).glassEffect(.regular.tint(iris.opacity(0.09)).interactive(), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.14)).padding(-8))
                .disabled(model.busy || model.status == .disconnecting)
                .accessibilityLabel(model.locked ? "Отключить VPN" : "Подключить VPN")
                .sensoryFeedback(.selection, trigger: model.active) { _, _ in haptics }
            }.aspectRatio(1, contentMode: .fit).frame(maxWidth: 253)
            HStack {
                Circle().fill(model.active ? ocean : iris).frame(width: 8, height: 8)
                Text(model.title).font(.title2.bold())
            }
            if model.active, let date = model.since {
                Text(timerInterval: date...Date.distantFuture, countsDown: false, showsHours: true)
                    .monospacedDigit().multilineTextAlignment(.center).foregroundStyle(.secondary)
            } else { Text("00:00:00").monospacedDigit().foregroundStyle(.secondary) }
            if preview {
                Text("🇳🇱  203.0.113.42").font(.subheadline.monospacedDigit())
                Text("До VPN  198.51.100.18").font(.caption2).foregroundStyle(.secondary)
            } else if showIP {
                AddressView(active: model.active, ready: !model.busy && (model.active || model.status == .disconnected || model.status == .invalid))
            }
            Spacer().frame(height: 5)
            Button {
                if model.current == nil { importing = true } else { tab = 1 }
            } label: {
                HStack {
                    if let server = model.current { ServerLabel(server: server) }
                    else { Label("Добавить сервер", systemImage: "plus.circle"); Spacer() }
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }.panel(true)
            }.buttonStyle(.plain)
            if let plan = model.current?.plan { PlanCard(plan: plan, model: model).padding(.top, 4) }
        }
    }

    private var servers: some View {
        LazyVStack(spacing: 10) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Поиск по серверам", text: $search)
                if !search.isEmpty { Button("Очистить", systemImage: "xmark.circle.fill") { search = "" }.labelStyle(.iconOnly) }
            }.padding(.horizontal).frame(height: 46).background(.white.opacity(0.05), in: Capsule()).padding(.bottom, 10)
            let results = model.servers.filter { search.isEmpty || ($0.name + " " + $0.kind).localizedCaseInsensitiveContains(search) }
            if results.isEmpty {
                ContentUnavailableView(model.servers.isEmpty ? "Серверов пока нет" : "Ничего не найдено", systemImage: "network")
                if model.servers.isEmpty { Button("Добавить сервер") { importing = true }.buttonStyle(.glass) }
            }
            ForEach(results) { item in
                let selected = item.id == model.current?.id
                HStack {
                    Button {
                        if model.locked && !selected { model.error = Issue.busy.rawValue; return }
                        model.select(item)
                        tab = 0
                    } label: { ServerLabel(server: item) }.buttonStyle(.plain)
                    Menu {
                        Button("Переименовать") { rename = item.name; editing = item }
                        Button("Удалить", role: .destructive) { deleting = item }
                    } label: {
                        Image(systemName: selected ? "checkmark.circle.fill" : "ellipsis")
                            .font(.title3).frame(width: 44, height: 44).foregroundStyle(selected ? iris : .gray)
                    }.accessibilityLabel("Действия с сервером")
                }.panel(selected)
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 5)
    }
    private func line<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack { content() }.padding(.horizontal).frame(minHeight: 49)
            .background(.white.opacity(0.05), in: .rect(cornerRadius: 21))
    }
    @ViewBuilder private var settings: some View {
        heading("Маршрутизация")
        line { Toggle(isOn: $lan) { Label("Локальная сеть напрямую", systemImage: "network") } }
        line { Toggle(isOn: $showIP) { Label("Показывать IP", systemImage: "globe") } }
        Text("Для проверки IP используется Cloudflare.").font(.caption).foregroundStyle(.secondary)
        heading("Подключение")
        line {
            Label("DNS", systemImage: "globe")
            Spacer()
            Picker("DNS", selection: $dns) {
                ForEach(["1.1.1.1","9.9.9.9","8.8.8.8"], id: \.self) { Text($0) }
            }.labelsHidden()
        }
        line { Toggle(isOn: $keep) { Label("Не отключать во сне", systemImage: "moon") } }
        if model.locked && model.manager != nil { Text("Изменения вступят в силу при следующем подключении.").font(.footnote) }
        heading("Приложение")
        line { Toggle(isOn: $haptics) { Label("Тактильный отклик", systemImage: "iphone.radiowaves.left.and.right") } }
        line { Toggle(isOn: $motion) { Label("Анимация кольца", systemImage: "sparkles") } }
        heading("Информация")
        Button { info = "Xray-core 26.12.22 · MPL 2.0\nhttps://github.com/XTLS/Xray-core" } label: {
            line { Label("Ядро", systemImage: "cpu"); Spacer(); Text("Xray 26.12.22").font(.subheadline); Image(systemName: "chevron.right") }
        }.buttonStyle(.plain)
        Button { info = "Профили хранятся в связке ключей на этом устройстве. При импорте по ссылке приложение обращается к поставщику подписки. При подключении трафик и DNS зависят от выбранного профиля. Используйте доверенные серверы." } label: {
            line { Label("Конфиденциальность", systemImage: "checkmark.shield"); Spacer(); Image(systemName: "chevron.right") }
        }.buttonStyle(.plain)
    }
}
