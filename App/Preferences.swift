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
    @AppStorage("sendHWID") private var sendHWID = false
    @State private var reset: String?
    @State private var feedback = false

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
                    NavigationLink("Логи") {
                        List(model.events.reversed(), id: \.self) { Text($0).font(.footnote.monospaced()) }
                            .navigationTitle("События VPN")
                    }
                }
                Section {
                    NavigationLink("Устройство и HWID") {
                        Form {
                            LabeledContent("Система", value: "iOS " + UIDevice.current.systemVersion)
                            LabeledContent("Модель", value: Device.model)
                            Text(Device.hwid).textSelection(.enabled).font(.footnote.monospaced())
                            Toggle("Передавать HWID при загрузке подписки", isOn: $sendHWID)
                            Text("Провайдер получит идентификатор установки, модель и версию iOS.").font(.footnote)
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
                            Text("Как добавить подписку?\nНажмите + и вставьте URL или JSON. Для QR выберите камеру или фото.")
                            Text("Почему пришла веб-страница?\nВыберите HELLO BPN в настройках User-Agent. Проверьте правила ответа панели.")
                            Text("Как обновить подписку?\nОтключите VPN и нажмите стрелку на карточке подписки.")
                            Text("Как направить сервис через VPN?\nСоздайте профиль маршрутизации и добавьте домен в раздел «Через прокси».")
                        }.navigationTitle("FAQ")
                    }
                    NavigationLink("О приложении") {
                        List {
                            LabeledContent("HELLO BPN", value: "0.2.0")
                            LabeledContent("Xray-core", value: "26.12.22")
                            Text("Приложение предоставляет только инструмент для прокси. Мы не собираем личные данные. При проверке IP адрес виден Cloudflare. Подписки и выбранные данные устройства передаются вашему провайдеру.")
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
                NavigationLink("DNS по умолчанию") {
                    Picker("DNS", selection: $dns) {
                        ForEach(["1.1.1.1","9.9.9.9","8.8.8.8"], id: \.self) { Text($0) }
                    }.pickerStyle(.inline)
                }
                Toggle("On Demand · первое правило", isOn: $demand)
                Toggle("Не отключать во сне", isOn: $keep)
                Toggle("Анализ HTTP, TLS и QUIC", isOn: $sniff)
            } footer: { Text("On Demand подключает VPN при появлении сети. Настройки применяются при следующем запуске.") }
            Section {
                Stepper("Память · \(memory) МБ", value: $memory, in: 16...48, step: 4)
                Stepper("Простой · \(idle) с", value: $idle, in: 30...1800, step: 30)
                Stepper(tcp == 0 ? "TCP · без лимита" : "TCP · \(tcp)", value: $tcp, in: 0...4096, step: 64)
            } header: { Text("Xray") } footer: { Text("Память — ориентир для Go. TCP ограничивает число соединений TUN.") }
        }.navigationTitle("Туннель")
    }

    var appearance: some View {
        Form {
            Picker("Тема", selection: $style) { Text("Системная").tag(0); Text("Тёмная").tag(1); Text("Светлая").tag(2) }
            Picker("Текст", selection: $text) { Text("Мелкий").tag(0); Text("Системный").tag(1); Text("Крупный").tag(2) }
            Stepper("Кнопка · \(button) пт", value: $button, in: 81...151, step: 10)
            Toggle("Анимация кольца", isOn: $motion)
            Toggle("Тактильный отклик", isOn: $haptics)
            Button("Проверить вибрацию") { feedback.toggle() }.disabled(!haptics)
                .sensoryFeedback(.selection, trigger: feedback)
        }.navigationTitle("Оформление")
    }

    var sharing: some View {
        Form {
            Toggle("SOCKS5 по локальной сети", isOn: $share).onChange(of: share) { _, enabled in
                if enabled && password.isEmpty { password = UUID().uuidString }
            }
            if share {
                LabeledContent("Порт", value: "10808")
                LabeledContent("Имя", value: "hello")
                Text(password).textSelection(.enabled)
                Button("Сменить пароль") { password = UUID().uuidString }
            }
            Text("Укажите IP iPhone в настройках SOCKS5 второго устройства. Для точки доступа обычно это 172.20.10.1. Используйте доверенную сеть. Доступ зависит от iOS и сети. Изменения применятся при следующем подключении.")
        }.navigationTitle("Доступ по LAN")
    }
}
