import SwiftUI

let iris = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.49, green: 1, blue: 0.54, alpha: 1) : UIColor(red: 0, green: 0.43, blue: 0.23, alpha: 1) })
let ocean = Color(red: 0.05, green: 0.82, blue: 0.52)

struct Backdrop: View {
    var body: some View {
        ZStack {
            Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.021, green: 0.044, blue: 0.035, alpha: 1) : UIColor(red: 0.951, green: 0.975, blue: 0.96, alpha: 1) })
            RadialGradient(colors: [iris.opacity(0.09), .clear], center: .topLeading, startRadius: 0, endRadius: 470)
            RadialGradient(colors: [ocean.opacity(0.05), .clear], center: .trailing, startRadius: 0, endRadius: 340)
        }.ignoresSafeArea()
    }
}

struct Wave: View {
    let active: Bool
    let moving: Bool
    @Environment(\.accessibilityReduceMotion) var reduce
    @State private var spin = false
    private static let paths: [Path] = (0...81).map { j in
        let a = Double(j) / 81
        var path = Path()
        for k in 0...360 {
            let t = Double(k) * .pi / 180
            var r = 125 + 16 * sin(3*t + a*4.6)
            r += 8 * cos(2*t - a*6) + 5 * sin(5*t + a*3) + 9*a
            let p = CGPoint(x: 180 + r*cos(t), y: 180 + r*sin(t))
            if k == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }
    var body: some View {
        let animate = active && moving && !reduce
        ZStack {
            RadialGradient(colors: [iris.opacity(0.23), .clear], center: .center, startRadius: 32, endRadius: 120)
            Canvas { context, size in
                context.scaleBy(x: size.width / 360, y: size.height / 360)
                let colors: [Color] = [iris, ocean, iris, active ? ocean : iris]
                context.opacity = active ? 0.39 : 0.20
                for path in Self.paths {
                    context.stroke(path, with: .linearGradient(Gradient(colors: colors),
                        startPoint: .zero, endPoint: CGPoint(x: 342, y: 234)), lineWidth: 0.76)
                }
            }
            .drawingGroup()
            .shadow(color: iris.opacity(0.65), radius: 8)
            .rotationEffect(.degrees(spin ? 360 : 0))
            .onChange(of: animate, initial: true) { _, enabled in
                spin = false
                if enabled {
                    withAnimation(.linear(duration: 42).repeatForever(autoreverses: false)) { spin = true }
                }
            }
        }.accessibilityHidden(true)
    }
}

private struct HostTitle {
    let flag: String?
    let title: String

    init(_ raw: String) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = name.first, first.unicodeScalars.count == 2,
           first.unicodeScalars.allSatisfy({ (0x1F1E6...0x1F1FF).contains($0.value) }) {
            flag = String(first)
            let rest = String(name.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
            if rest.isEmpty {
                let code = first.unicodeScalars.compactMap { UnicodeScalar($0.value - 0x1F1E6 + 65) }.map { String($0) }.joined()
                title = Locale.current.localizedString(forRegionCode: code) ?? code
            } else {
                title = rest
            }
        } else {
            let fallback = [("Нидерланды","🇳🇱"), ("Германия","🇩🇪"), ("Финляндия","🇫🇮"),
                            ("Франция","🇫🇷"), ("Швеция","🇸🇪"), ("Япония","🇯🇵")]
            flag = fallback.first { name.contains($0.0) }?.1
            title = name
        }
    }
}

struct ServerLabel: View {
    let server: Server
    var body: some View {
        let host = HostTitle(server.name)
        HStack(spacing: 14) {
            Group {
                if let flag = host.flag {
                    Text(verbatim: flag).font(.system(size: 30))
                } else {
                    Image(systemName: "globe").foregroundStyle(iris)
                        .frame(width: 34, height: 34).background(iris.opacity(0.16), in: Circle())
                }
            }.frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: host.title).font(.headline).lineLimit(1)
                if let description = server.serverDescription, !description.isEmpty {
                    Text(verbatim: description).font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                Text([server.plan?.hidden == true ? nil : server.kind, server.plan?.title].compactMap { $0 }.joined(separator: " · ")).lineLimit(1).font(.caption).foregroundStyle(.secondary)
            }.padding(.vertical, 10)
            Spacer()
        }.contentShape(Rectangle())
    }
}

extension View {
    func panel(_ selected: Bool = false) -> some View {
        padding(.horizontal, 17).frame(minHeight: 76)
            .background(selected ? iris.opacity(0.11) : Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .white.withAlphaComponent(0.05) : .white.withAlphaComponent(0.86) }), in: .rect(cornerRadius: 23))
            .overlay(RoundedRectangle(cornerRadius: 23).stroke(selected ? iris.opacity(0.43) : .primary.opacity(0.07)))
    }
}
