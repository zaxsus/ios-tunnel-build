import SwiftUI
import NetworkExtension

struct Preferences: View {
    let model: Model
    @AppStorage("showIP") private var showIP = false
    @AppStorage("sleep") private var keep = true
    @AppStorage("haptics") private var haptics = true
    @AppStorage("motion") private var motion = true
    @AppStorage("style") private var style = 1
    @AppStorage("text") private var text = 1
    @AppStorage("button") private var button = 111
    @AppStorage("demand") private var demand = false
    @AppStorage("memory") private var memory = 28
    @AppStorage("idle") private var idle = 300
    @AppStorage("tcp") private var tcp = 0
    @AppStorage("sniff") private var sniff = true
    @AppStorage("stats") private var stats = false
    @AppStorage("share") private var share = false
    @AppStorage("password") private var password = ""
    @State private var reset: String?
    @AppStorage("network") private var network = "any"

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { Routes(model: model) } label: {
                        Label("Маршрутизация", systemImage: "point.3.connected.trianglepath.dotted")
                    }
                    NavigationLink { tunnel } label: { Label("Туннель", systemImage: "network") }
                    NavigationLink { appearance } label: { Label("Оформление", systemImage: "paintbrush") }
                    NavigationLink { sharing } label: { Label("Доступ по LAN", systemImage: "personalhotspot") }
                }
                Section {
                    Toggle("Показывать IP", isOn: $showIP)
                    Toggle("Статистика", isOn: $stats)
                    NavigationLink("Журнал Xray") { XrayJournal(model: model) }
                }
                Section {
                    NavigationLink("Устройство и HWID") {
                        Form {
                            LabeledContent("Система", value: "iOS " + UIDevice.current.systemVersion)
                            LabeledContent("Модель", value: Device.model)
                            Text(Device.hwid).textSelection(.enabled).font(.footnote.monospaced())
                            Text("При загрузке подписки провайдер получает HWID, модель и версию iOS.").font(.footnote)
                        }.navigationTitle("Устройство")
                    }
                    NavigationLink("Схемы URL") {
                        List {
                            ForEach(["hello://connect","hello://disconnect","hello://import?url=…"], id: \.self) { Text($0).textSelection(.enabled) }
                            Text("Ссылка открывает приложение. Подтвердите действие на экране.")
                        }.navigationTitle("Схемы URL")
                    }
                    NavigationLink("FAQ") {
                        List {
                            Text("Как добавить подписку?\nНажмите + и вставьте ссылку HELLO BPN. Для QR выберите камеру или фото.")
                            Text("Почему пришла веб-страница?\nВыберите HELLO BPN в настройках User-Agent. Проверьте правила ответа панели.")
                            Text("Как обновить подписку?\nОтключите VPN и нажмите стрелку на карточке подписки.")
                            Text("Как направить сервис через VPN?\nСоздайте профиль маршрутизации и добавьте домен в раздел «Через прокси».")
                        }.navigationTitle("FAQ")
                    }
                    NavigationLink("О приложении") {
                        List {
                            LabeledContent("HELLO BPN", value: "0.3.1")
                            LabeledContent("Xray-core", value: "26.12.22")
                            Text("Приложение предоставляет только инструмент для прокси. Мы не собираем личные данные. При проверке IP адрес виден Cloudflare. При загрузке подписки провайдер получает HWID, модель и версию iOS.")
                        }.navigationTitle("О приложении")
                    }
                    NavigationLink("Сброс") {
                        List {
                            ForEach(["Сбросить настройки туннеля","Удалить конфигурацию туннеля","Сбросить пользовательские настройки","Полный сброс приложения"], id: \.self) { title in
                                Button(title, role: .destructive) { reset = title }
                            }
                        }.navigationTitle("Сброс")
                        .confirmationDialog(reset ?? "", isPresented: Binding(get: { reset != nil }, set: { if !$0 { reset = nil } }), titleVisibility: .visible) {
                            Button("Подтвердить", role: .destructive) {
                                if let operation = reset { Task { await model.reset(operation) } }
                            }
                        } message: { Text("При полном сбросе удалятся также серверы, подписки и маршруты.") }
                    }
                }
            }.navigationTitle("Настройки")
        }
    }

    @AppStorage("dns") private var dns = "1.1.1.1"
    var tunnel: some View {
        Form {
            Section {
                NavigationLink("DNS · " + dns) { DNSInput(address: $dns) }
                Toggle("Автоподключение VPN", isOn: $demand)
                if demand {
                    Picker("Сеть", selection: $network) {
                        Text("Любая").tag("any")
                        Text("Wi-Fi").tag("wifi")
                        Text("Сотовая").tag("cellular")
                    }
                }
                Toggle("Не отключать во сне", isOn: $keep)
                Toggle("Анализ HTTP, TLS и QUIC", isOn: $sniff)
            } footer: { Text("On Demand запускает VPN по запросу сети. Включите и подключитесь один раз. Ручное отключение приостанавливает автоподключение.") }
            Section {
                Stepper("Память · \(memory) МБ", value: $memory, in: 16...48, step: 4)
                Stepper("Простой · \(idle) с", value: $idle, in: 30...1800, step: 30)
                Stepper(tcp == 0 ? "TCP · без лимита" : "TCP · \(tcp)", value: $tcp, in: 0...4096, step: 64)
            } header: { Text("Xray") } footer: { Text("Память — ориентир для Go. TCP ограничивает число соединений TUN.") }
        }.navigationTitle("Туннель")
    }

    var appearance: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    ForEach(0..<3, id: \.self) { i in
                        Button { withAnimation(.smooth) { style = i } } label: {
                            VStack(spacing: 10) {
                                ThemeSample(index: i, diameter: button)
                                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(style == i ? iris : .clear, lineWidth: 2))
                                Text(["Система","Тёмная","Светлая"][i]).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                                    .foregroundStyle(style == i ? iris : .secondary)
                            }
                        }.buttonStyle(.plain)
                    }
                }.padding(.vertical, 6)
            }
            Picker("Текст", selection: $text) { Text("Мелкий").tag(0); Text("Системный").tag(1); Text("Крупный").tag(2) }.pickerStyle(.segmented)
            Stepper("Кнопка · \(button) пт", value: $button, in: 81...151, step: 10)
            Toggle("Анимация кольца", isOn: $motion)
            Toggle("Тактильный отклик", isOn: $haptics)
        }.navigationTitle("Оформление")
    }

    var sharing: some View {
        Form {
            Section {
                Toggle("Открыть доступ", isOn: $share).onChange(of: share) { _, enabled in
                if enabled && password.isEmpty { password = UUID().uuidString }
            }
            } footer: { Text("Переподключите VPN после изменений.") }
            if share {
                Section("Прокси на iPhone") { LANAddresses() }
                Section("На втором устройстве") {
                    LabeledContent("Имя", value: "hello")
                    Button("Скопировать пароль", systemImage: "doc.on.doc") { UIPasteboard.general.setItems([["public.utf8-plain-text": password]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(90)]) }
                    Button("Сменить пароль", systemImage: "arrow.triangle.2.circlepath") { password = UUID().uuidString }
                }
            }
        }.navigationTitle("Доступ по LAN")
    }
}

struct ThemeSample: View {
    let index: Int
    let diameter: Int
        var body: some View {
        let dark = index == 1 || (index == 0 && UIScreen.main.traitCollection.userInterfaceStyle == .dark)
        let side = CGFloat(diameter) * 0.33
        VStack(spacing: 9) {
            Image("Smile").renderingMode(.template).resizable().scaledToFit().frame(height: 10).foregroundStyle(iris)
            ZStack {
                Wave(active: true, moving: false).frame(width: 72, height: 72)
                Image(systemName: "power").font(.system(size: side * 0.44)).frame(width: side, height: side)
                    .background(iris.opacity(0.17), in: Circle()).animation(.smooth, value: diameter)
            }
            Text("VPN").font(.headline).foregroundStyle(.primary)
        }.frame(maxWidth: .infinity).padding(.vertical, 12)
            .background(dark ? Color(red: 0.03, green: 0.09, blue: 0.07) : Color(red: 0.9, green: 0.97, blue: 0.93), in: .rect(cornerRadius: 16))
            .environment(\.colorScheme, dark ? .dark : .light)
    }
}

struct XrayJournal: View {
    let model: Model
    var body: some View {
        ScrollView {
            if model.journal.isEmpty {
                ContentUnavailableView("Журнал пуст", systemImage: "terminal", description: Text("Откройте журнал при активном VPN."))
            } else {
                Text(verbatim: model.journal).font(.caption.monospaced()).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
            }
        }.navigationTitle("Журнал Xray")
            .task {
                while !Task.isCancelled {
                    if model.active, let session = model.manager?.connection as? NETunnelProviderSession {
                        try? session.sendProviderMessage(Data([2])) { data in
                            if let data { Task { @MainActor in model.journal = String(decoding: data, as: UTF8.self) } }
                        }
                    }
                    try? await Task.sleep(for: .seconds(2))
                }
            }
    }
}
