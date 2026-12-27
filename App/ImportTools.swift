import SwiftUI
import VisionKit
import PhotosUI
import Vision

enum Agent: String, CaseIterable {
    case hello = "HELLO BPN"
    case mac = "Safari Mac"
    case win = "Chrome Win"
    case ios = "Safari iOS"
    case firefox = "Firefox Win"
    case android = "Chrome Android"

    var header: String {
        switch self {
        case .hello: return "HelloBPN/0.2 (iOS)"
        case .mac: return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        case .ios: return "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        case .firefox: return "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0"
        case .win, .android:
            let platform = self == .win ? "Windows NT 10.0; Win64; x64" : "Linux; Android 15; Mobile"
            return "Mozilla/5.0 (\(platform)) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36"
        }
    }
}

struct AgentPicker: View {
    @AppStorage("agent") private var agent = Agent.hello
    var body: some View {
        Picker("User-Agent", selection: $agent) {
            ForEach(Agent.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
    }
}

enum Device {
    static var model: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
    static var hwid: String {
        if let value = UserDefaults.standard.string(forKey: "hwid") { return value }
        let value = UUID().uuidString
        UserDefaults.standard.set(value, forKey: "hwid")
        return value
    }
    @MainActor static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 25)
        let agent = Agent(rawValue: UserDefaults.standard.string(forKey: "agent") ?? "") ?? .hello
        request.setValue(agent.header, forHTTPHeaderField: "User-Agent")
        if UserDefaults.standard.bool(forKey: "sendHWID") {
            request.setValue(hwid, forHTTPHeaderField: "x-hwid")
            request.setValue("iOS", forHTTPHeaderField: "x-device-os")
            request.setValue(UIDevice.current.systemVersion, forHTTPHeaderField: "x-ver-os")
            request.setValue(model, forHTTPHeaderField: "x-device-model")
        }
        request.setValue("text/plain, application/json, */*", forHTTPHeaderField: "Accept")
        return request
    }
}

struct Scanner: UIViewControllerRepresentable {
    let receive: (String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(receive) }
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let receive: (String) -> Void
        init(_ receive: @escaping (String) -> Void) { self.receive = receive }
        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            if case .barcode(let code)? = addedItems.first, let text = code.payloadStringValue {
                scanner.stopScanning()
                receive(text)
            }
        }
    }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }
    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) { controller.stopScanning() }
}

func readCode(_ item: PhotosPickerItem) async throws -> String {
    guard let data = try await item.loadTransferable(type: Data.self) else { throw Issue.input }
    var request = DetectBarcodesRequest()
    request.symbologies = [.qr]
    let results = try await request.perform(on: data)
    guard let text = results.first?.payloadString else { throw Issue.input }
    return text
}

final class RedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, url.scheme == "https" else { completionHandler(nil); return }
        var safe = request
        if url.host != response.url?.host {
            for field in ["x-hwid","x-device-os","x-ver-os","x-device-model"] { safe.setValue(nil, forHTTPHeaderField: field) }
        }
        completionHandler(safe)
    }
}
