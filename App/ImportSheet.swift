import SwiftUI
import PhotosUI
import VisionKit
import UniformTypeIdentifiers

struct ImportSheet: View {
    let model: Model
    @Environment(\.dismiss) private var dismiss
    @State var input = ""
    @State private var name = ""
    @State private var photo: PhotosPickerItem?
    @State private var camera = false
    @State private var message = ""
    @State private var working = false
    @State private var files = false
    @State private var batch: Batch?
    init(model: Model, input: String) {
        self.model = model
        _input = State(initialValue: input)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("URL подписки или JSON") {
                    TextField("Название (необязательно)", text: $name)
                    TextEditor(text: $input).frame(minHeight: 125).font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
                        .onChange(of: input) { _, _ in batch = nil; message = "" }
                    PasteButton(payloadType: String.self) { values in
                        input = values.joined(separator: "\n")
                        inspect()
                    }
                    if DataScannerViewController.isSupported {
                        Button("Сканировать QR-код", systemImage: "qrcode.viewfinder") { camera = true }
                    }
                    PhotosPicker(selection: $photo, matching: .images) { Label("QR-код из фото", systemImage: "photo") }
                    Button("Открыть файл", systemImage: "doc") { files = true }
                }.disabled(working)
                if let batch {
                    if let plan = batch.plan {
                        Section(plan.title) {
                            if !plan.announcement.isEmpty { Text(verbatim: plan.announcement) }
                            if model.servers.contains(where: { $0.plan?.source == plan.source }) {
                                Text("Список этой подписки будет заменён.")
                            }
                        }
                    }
                    Section("Распознано \(batch.Items.count) · пропущено \(batch.Skipped)") {
                        ForEach(batch.Items.indices, id: \.self) { i in
                            VStack(alignment: .leading) {
                                Text(batch.Items[i].Name)
                                Text(batch.Items[i].Kind).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if !message.isEmpty { Text(message).foregroundStyle(.orange) }
                Section {
                    Button {
                        if let batch { save(batch) } else { inspect() }
                    } label: {
                        if working { ProgressView() }
                        else { Text(batch == nil ? "Проверить" : "Добавить серверы") }
                    }.disabled(working || input.isEmpty)
                } footer: {
                    Text("Добавляйте только доверенные профили. Правила JSON могут направлять трафик напрямую. Подписка загружается один раз.")
                }
            }
            .navigationTitle("Добавить")
            .sheet(isPresented: $camera) {
                Scanner { text in
                    camera = false
                    input = text
                    inspect()
                }
            }
            .task(id: photo) {
                guard let photo else { return }
                do { input = try await readCode(photo); inspect() }
                catch { message = "На фото не найден QR-код." }
            }
            .task { if !input.isEmpty { inspect() } }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } } }
            .fileImporter(isPresented: $files, allowedContentTypes: [.json, .plainText, .data]) { result in
                do {
                    let url = try result.get()
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 2_000_000 else { throw Issue.input }
                    input = try String(contentsOf: url, encoding: .utf8)
                } catch { message = Issue.input.rawValue }
            }
        }
    }

    private func inspect() {
        working = true
        message = ""
        let source = input
        Task {
            defer { working = false }
            do { batch = try await Batch.load(source) }
            catch { message = (error as? LocalizedError)?.errorDescription ?? Issue.download.rawValue }
        }
    }
    private func save(_ value: Batch) {
        var batch = value
        if !name.isEmpty { batch.plan?.title = name; batch.plan?.custom = true }
        if batch.plan != nil {
            do { try model.replace(batch); dismiss() } catch { message = error.localizedDescription }
            return
        }
        var known = Set(model.servers.map(\.config))
        let items = batch.Items.filter { known.insert($0.Config).inserted }.map {
            Server(name: name.isEmpty || batch.Items.count > 1 ? $0.Name : name, kind: $0.Kind, config: $0.Config)
        }
        guard !items.isEmpty else { message = "Эти серверы уже добавлены."; return }
        do {
            try model.save(model.servers + items)
            model.select(items.first)
            dismiss()
        } catch { message = error.localizedDescription }
    }
}
