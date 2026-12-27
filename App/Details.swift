import SwiftUI
import NetworkExtension

struct Traffic: View {
    let model: Model
    @State private var values = [Int64]()
    var body: some View {
        Group {
            if values.count == 2 {
                Text("↑ " + ByteCountFormatter.string(fromByteCount: values[0], countStyle: .decimal) + "   ↓ " + ByteCountFormatter.string(fromByteCount: values[1], countStyle: .decimal))
            } else { Text("Статистика доступна после переподключения") }
        }.font(.caption).task {
            while !Task.isCancelled {
                if let session = model.manager?.connection as? NETunnelProviderSession {
                    try? session.sendProviderMessage(Data([1])) { data in
                        if let data, let counts = try? JSONDecoder().decode([Int64].self, from: data) {
                            Task { @MainActor in values = counts }
                        }
                    }
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

struct PlanCard: View {
    let plan: Subscription
    let model: Model
    @State private var waiting = false
    @State private var expanded = false
    func size(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .decimal)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(plan.title).bold().lineLimit(1)
                Spacer()
                if let end = plan.expiry {
                    TimelineView(.periodic(from: .now, by: 60)) { stamp in
                        let days = Int(ceil(end.timeIntervalSince(stamp.date) / 86400))
                        Text(days > 0 ? "\(days) дн." : "Истекла").foregroundStyle(days > 0 ? iris : Color.orange)
                    }
                }
                Button {
                    waiting = true
                    Task {
                        defer { waiting = false }
                        do {
                            var batch = try await Batch.load(plan.source)
                            if plan.custom == true { batch.plan?.title = plan.title; batch.plan?.custom = true }
                            guard batch.Skipped == 0 else { throw Issue.input }
                            try model.replace(batch)
                        } catch { model.error = (error as? Issue ?? .download).rawValue }
                    }
                } label: {
                    if waiting { ProgressView() } else { Image(systemName: "arrow.clockwise").frame(width: 32, height: 32) }
                }.disabled(waiting || model.locked).accessibilityLabel("Обновить подписку после отключения VPN")
            }
            if let used = plan.used {
                if let total = plan.total, total > 0 {
                    GeometryReader { geo in
                        Capsule().fill(.white.opacity(0.1)).overlay(alignment: .leading) {
                            Capsule().fill(LinearGradient(colors: [iris,ocean], startPoint: .leading, endPoint: .trailing))
                                .frame(width: geo.size.width * min(1, Double(used)/Double(total)))
                        }
                    }.frame(height: 5)
                    HStack { Text("Потрачено " + size(used)); Spacer(); Text("Осталось " + size(max(0,total-used))) }.font(.caption)
                } else { Text("Потрачено " + size(used) + (plan.total == 0 ? " · Без лимита" : "")).font(.caption) }
            }
            if !plan.announcement.isEmpty {
                Button { expanded.toggle() } label: {
                    Text(verbatim: plan.announcement).font(.footnote).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading).lineLimit(expanded ? nil : 2)
                }
            }
            if expanded || plan.announcement.isEmpty {
                Text("Обновлено " + plan.fetched.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 11).panel()
    }
}

struct AddressView: View {
    let active: Bool
    let ready: Bool
    @State private var before = ""
    @State private var current = ""
    @State private var retry = 0
    var body: some View {
        Button { retry += 1 } label: {
            VStack(spacing: 3) {
                Text(current.isEmpty ? "Проверка IP…" : current).font(.subheadline.monospacedDigit())
                if active { Text(before.isEmpty ? "Исходный IP неизвестен" : "До VPN  " + before).font(.caption2).foregroundStyle(.secondary) }
            }
        }.buttonStyle(.plain)
        .task(id: "\(active)-\(ready)-\(retry)") {
            current = ""
            guard ready else { return }
            let session = URLSession(configuration: .ephemeral)
            defer { session.invalidateAndCancel() }
            do {
                let request = URLRequest(url: URL(string: "https://www.cloudflare.com/cdn-cgi/trace")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
                let (data, response) = try await session.data(for: request)
                let lines = String(decoding: data, as: UTF8.self).split(separator: "\n")
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let ip = lines.first(where: { $0.hasPrefix("ip=") })?.dropFirst(3), !ip.isEmpty else { throw Issue.download }
                let code = String(lines.first { $0.hasPrefix("loc=") }?.dropFirst(4) ?? "")
                let flag = code.count == 2 ? code.unicodeScalars.compactMap { (65...90).contains($0.value) ? UnicodeScalar(127397 + $0.value).map { String($0) } : nil }.joined() : ""
                try Task.checkCancellation()
                current = flag + "  " + String(ip)
                if !active { before = current }
            } catch {
                if !Task.isCancelled { current = "IP недоступен · Повторить"; if !active { before = "" } }
            }
        }
    }
}
