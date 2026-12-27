import SwiftUI
import UniformTypeIdentifiers

struct ImportSheet: View {
    let model: Model
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var message = ""
    @State private var working = false
    @State private var files = false
    @State private var batch: Batch?

    var body: some View {
        NavigationStack {
            Form {
                Section("Ссылка, подписка HTTPS или JSON Xray") {
                    TextEditor(text: $input).frame(minHeight: 125).font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
                        .onChange(of: input) { _, _ in batch = nil; message = "" }
                    PasteButton(payloadType: String.self) { values in input = values.joined(separator: "\n") }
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
            .navigationTitle("Импорт")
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
            catch { message = (error as? Issue ?? .download).rawValue }
        }
    }
    private func save(_ batch: Batch) {
        if batch.plan != nil {
            do { try model.replace(batch); dismiss() } catch { message = error.localizedDescription }
            return
        }
        var known = Set(model.servers.map(\.config))
        let items = batch.Items.filter { known.insert($0.Config).inserted }.map {
            Server(name: $0.Name, kind: $0.Kind, config: $0.Config)
        }
        guard !items.isEmpty else { message = "Эти серверы уже добавлены."; return }
        do {
            try model.save(model.servers + items)
            model.select(items.first)
            dismiss()
        } catch { message = error.localizedDescription }
    }
}
