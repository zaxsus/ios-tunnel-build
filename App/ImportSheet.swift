import SwiftUI
import VisionKit
import PhotosUI
import AVFoundation

struct ImportSheet: View {
    let save: (String, String, Bool) -> Void
    @State private var address = ""
    @State private var title = ""
    @State private var hidden = false
    @State private var height = PresentationDetent.medium
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    TextField("Название · необязательно", text: $title)
                        .padding().background(.primary.opacity(0.06), in: .rect(cornerRadius: 17))
                    HStack {
                        TextField("https://sub.hellobpn.space/…", text: $address)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        PasteButton(payloadType: String.self) { address = $0.first ?? "" }.labelStyle(.iconOnly)
                    }.padding(.horizontal).frame(minHeight: 58).background(.primary.opacity(0.06), in: .rect(cornerRadius: 17))
                    if height == .large {
                        Toggle("Скрыть протоколы серверов", isOn: $hidden)
                        Label("Только защищённые ссылки HELLO BPN", systemImage: "lock.fill")
                            .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button { save(address, title, hidden) } label: {
                        Text("Добавить").frame(maxWidth: .infinity, minHeight: 36)
                    }.buttonStyle(.glassProminent).disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if height == .medium {
                        Button("Дополнительно", systemImage: "chevron.up") { withAnimation(.smooth) { height = .large } }.font(.subheadline)
                    }
                }.padding(20).animation(.smooth, value: height)
            }.navigationTitle("URL подписки").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть", systemImage: "xmark") { dismiss() } } }
        }.presentationDetents([.medium, .large], selection: $height).presentationDragIndicator(.visible)
    }
}

struct QRSheet: View {
    let receive: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?
    @State private var lit = false
    @State private var ready = false
    @State private var message = ""
    @State private var finished = false
    private var device: AVCaptureDevice? { AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) }

    func torch(_ enabled: Bool) {
        guard let device, device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if enabled { try device.setTorchModeOn(level: 0.6) }
            else { device.torchMode = .off }
            lit = enabled
        } catch { message = "Вспышка недоступна" }
    }
    func finish(_ value: String) {
        guard !finished else { return }
        finished = true
        receive(value)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ZStack {
                    Color.black
                    if ready {
                        Scanner(receive: finish)
                    } else {
                        Image(systemName: "qrcode.viewfinder").font(.system(size: 74)).foregroundStyle(iris)
                    }
                }.clipShape(.rect(cornerRadius: 30))
                if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
                HStack(spacing: 14) {
                    Button { torch(!lit) } label: {
                        Label("Вспышка", systemImage: lit ? "flashlight.on.fill" : "flashlight.off.fill").frame(maxWidth: .infinity, minHeight: 36)
                    }.disabled(!ready || device?.hasTorch != true)
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label("Галерея", systemImage: "photo").frame(maxWidth: .infinity, minHeight: 36)
                    }
                }.buttonStyle(.glass)
            }.padding(18).navigationTitle("QR-код").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть", systemImage: "xmark") { dismiss() } } }
        }.presentationDetents([.fraction(0.72), .large]).presentationDragIndicator(.visible)
            .task {
                if DataScannerViewController.isSupported, await AVCaptureDevice.requestAccess(for: .video) {
                    ready = DataScannerViewController.isAvailable
                }
                if !ready { message = "Камера недоступна. Выберите фото." }
            }
            .task(id: photo) {
                guard let photo else { return }
                do { finish(try await readCode(photo)) }
                catch { message = "На фото не найден QR-код." }
                self.photo = nil
            }
            .onDisappear { if lit { torch(false) } }
    }
}
