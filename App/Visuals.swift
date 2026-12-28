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

struct Badge: View {
    let name: String
    var body: some View {
        let countries = ["Нидерланды","Германия","Финляндия","Франция","Швеция","Япония"]
        ZStack {
            if let i = countries.firstIndex(where: { name.contains($0) }) {
                switch i {
                case 0, 1:
                    VStack(spacing: 0) {
                        (i == 0 ? Color.red : Color.black)
                        (i == 0 ? Color.white : Color.red)
                        (i == 0 ? Color.blue : Color.yellow)
                    }
                case 2, 4:
                    let cross = i == 2 ? Color.blue : Color.yellow
                    (i == 2 ? Color.white : Color.blue)
                    cross.frame(height: 7)
                    cross.frame(width: 7).offset(x: -4)
                case 3: HStack(spacing: 0) { Color.blue; Color.white; Color.red }
                default: Color.white; Circle().fill(.red).padding(7)
                }
            } else {
                iris.opacity(0.16)
                Image(systemName: "globe").foregroundStyle(iris)
            }
        }.frame(width: 34, height: 34).clipShape(Circle()).accessibilityHidden(true)
    }
}

struct ServerLabel: View {
    let server: Server
    var body: some View {
        HStack(spacing: 14) {
            Badge(name: server.name)
            VStack(alignment: .leading, spacing: 4) {
                Text(server.name).font(.headline).lineLimit(1)
                Text([server.plan?.hidden == true ? nil : server.kind, server.plan?.title].compactMap { $0 }.joined(separator: " · ")).lineLimit(1).font(.caption).foregroundStyle(.secondary)
            }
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
