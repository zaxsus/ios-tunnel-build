import SwiftUI
import VisionKit

struct ImportSheet: View {
    let paste: (String) -> Void
    let scan: () -> Void
    let gallery: () -> Void
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PasteButton(payloadType: String.self) { values in
                paste(values.joined(separator: "\n"))
            }.labelStyle(.titleAndIcon)
            DisclosureGroup(isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 15) {
                    if DataScannerViewController.isSupported {
                        Button("Сканировать камерой", systemImage: "camera", action: scan)
                    }
                    Button("Выбрать фото", systemImage: "photo", action: gallery)
                }.padding(.top, 14)
            } label: { Label("QR-код", systemImage: "qrcode") }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .padding(18).glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}
