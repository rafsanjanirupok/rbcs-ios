import SwiftUI
import UIKit

extension UIColor {
    convenience init(_ hex: UInt32) { self.init(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1) }
    static func pair(_ light: UInt32, _ dark: UInt32) -> UIColor { UIColor { UIColor($0.userInterfaceStyle == .dark ? dark : light) } }
    static let brand = pair(0x177A4C, 0x3ECF8A)
}

extension Color {
    static func pair(_ light: UInt32, _ dark: UInt32) -> Color { Color(uiColor: .pair(light, dark)) }
    static let ground = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let fill = Color(uiColor: .tertiarySystemFill)
    static let line = Color(uiColor: .separator)
    static let brand = Color(uiColor: .brand)
    static let onBrand = pair(0xFFFFFF, 0x00210F)
    static let bad = pair(0xD70015, 0xFF6961)
    static let warn = pair(0xB25000, 0xFFB340)
    static let good = pair(0x177A4C, 0x3ECF8A)
    static let info = pair(0x0A5BD0, 0x6FA3FF)

    static func tone(_ name: String) -> Color? { ["bad": bad, "warn": warn, "ok": good, "info": info][name] }

    /// Each part of the business has the same colour as in the website's menu.
    static func area(_ name: String) -> Color {
        let all: [String: UInt32] = ["home": 0x1F8A57, "gate": 0xDB6A1F, "delivery": 0x2B6CD4, "stock": 0x0E8E88, "billing": 0x7B4FC9, "finance": 0xB8890F, "people": 0xC4417C,
                                     "energy": 0x6C9E1C, "assets": 0x5A6E92, "quality": 0xD1493D, "purchasing": 0x4F5BD5, "reports": 0xA0488F, "admin": 0x5F6F68]
        return Color(uiColor: UIColor(all[name] ?? 0x1F8A57))
    }

    /// The solid tiles behind white icons, in the order they stand on the screen.
    static func tile(_ place: Int, _ tone: String = "") -> Color {
        if tone == "warn" { return Color(uiColor: UIColor(0xE07A00)) }
        if tone == "bad" { return Color(uiColor: UIColor(0xE5342B)) }
        return Color(uiColor: UIColor([0x1F8A57, 0x0A6CFF, 0xE07A00, 0x0A8F96, 0x6A4FD8][place % 5]))
    }
}

/// The website's own small drawings, sent with the menu.
@MainActor enum Glyphs {
    private static var paths: [String: Path] = [:]
    static func learn(_ icons: J) {
        for (name, svg) in icons.map where paths[name] == nil { paths[name] = Drawing.path(svg.s) }
    }
    static func path(_ name: String) -> Path? { paths[name] ?? (name == "scan" ? scan : nil) }

    /// The scan sign stands in the website's bar only, so it is not among the drawings that are sent.
    private static let scan = Drawing.path(#"<path d="M8 3H3v5M16 3h5v5M3 16v5h5M21 16v5h-5M7 7v10M10 7v10M14 7v10M17 7v10M3 12h18"/>"#)
    private static var images: [String: UIImage] = [:]
    /// As a picture, for Apple's tab bar.
    static func image(_ name: String) -> UIImage? {
        if let ready = images[name] { return ready }
        guard let path = path(name) else { return nil }
        let size: CGFloat = 26, line = UIBezierPath(cgPath: path.applying(CGAffineTransform(scaleX: size / 24, y: size / 24)).cgPath)
        line.lineWidth = 1.9
        line.lineCapStyle = .round
        line.lineJoinStyle = .round
        let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { _ in UIColor.black.setStroke(); line.stroke() }.withRenderingMode(.alwaysTemplate)
        images[name] = image
        return image
    }
}

struct Glyph: View {
    let name: String
    var size: CGFloat = 20
    var body: some View {
        if let path = Glyphs.path(name) {
            path.applying(CGAffineTransform(scaleX: size / 24, y: size / 24))
                .stroke(style: StrokeStyle(lineWidth: 1.8 * size / 24, lineCap: .round, lineJoin: .round))
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else { Image(systemName: "square.grid.2x2").font(.system(size: size * 0.8)).accessibilityHidden(true) }
    }
}

struct Tile: View {
    let icon: String
    let color: Color
    var body: some View { Glyph(name: icon).foregroundStyle(.white).frame(width: 34, height: 34).background(color, in: .rect(cornerRadius: 9, style: .continuous)) }
}

/// Reads the few SVG shapes the website's icons use: path, circle and rect on a 24 × 24 field.
enum Drawing {
    static func path(_ svg: String) -> Path {
        var all = Path()
        for tag in svg.matches(of: #/<(path|circle|rect)\s([^>]*?)/?>/#) {
            var a: [String: String] = [:]
            for m in String(tag.2).matches(of: #/([a-z]+)="([^"]*)"/#) { a[String(m.1)] = String(m.2) }
            func n(_ key: String) -> CGFloat { CGFloat(Double(a[key] ?? "") ?? 0) }
            switch tag.1 {
            case "circle": all.addEllipse(in: CGRect(x: n("cx") - n("r"), y: n("cy") - n("r"), width: 2 * n("r"), height: 2 * n("r")))
            case "rect":
                let r = min(a["rx"] == nil ? n("ry") : n("rx"), n("width") / 2, n("height") / 2)
                all.addRoundedRect(in: CGRect(x: n("x"), y: n("y"), width: n("width"), height: n("height")), cornerSize: CGSize(width: r, height: r))
            default: lines(a["d"] ?? "", into: &all)
            }
        }
        return all
    }

    private static func lines(_ d: String, into path: inout Path) {
        let text = Array(d.utf8)
        var at = 0, now = CGPoint.zero, begin = CGPoint.zero, handle: CGPoint?
        func skip() { while at < text.count, text[at] == 32 || text[at] == 44 || text[at] == 10 || text[at] == 9 { at += 1 } }
        func more() -> Bool { skip(); return at < text.count && (text[at] == 45 || text[at] == 46 || text[at] == 43 || (48...57).contains(text[at])) }
        func number() -> CGFloat {
            skip()
            let from = at
            var dot = false
            if at < text.count, text[at] == 45 || text[at] == 43 { at += 1 }
            while at < text.count {
                if text[at] == 46 { if dot { break }; dot = true } else if !(48...57).contains(text[at]) { break }
                at += 1
            }
            if at == from { at += 1; return 0 }
            return CGFloat(Double(String(decoding: text[from..<at], as: UTF8.self)) ?? 0)
        }
        func flag() -> Bool { skip(); defer { at += 1 }; return at < text.count && text[at] == 49 }
        while true {
            skip()
            guard at < text.count else { return }
            let letter = text[at]
            at += 1
            let near = letter > 96, base = { near ? now : .zero }
            func point() -> CGPoint { let o = base(), x = number(), y = number(); return CGPoint(x: o.x + x, y: o.y + y) }
            var first = true
            repeat {
                var next: CGPoint?
                switch letter & 0xDF {
                case 77: // M
                    now = point()
                    if first { path.move(to: now); begin = now } else { path.addLine(to: now) }
                case 76: now = point(); path.addLine(to: now) // L
                case 72: now.x = (near ? now.x : 0) + number(); path.addLine(to: now) // H
                case 86: now.y = (near ? now.y : 0) + number(); path.addLine(to: now) // V
                case 67, 83: // C, S
                    let one = letter & 0xDF == 67 ? point() : handle.map { CGPoint(x: 2 * now.x - $0.x, y: 2 * now.y - $0.y) } ?? now
                    let two = point(), end = point()
                    path.addCurve(to: end, control1: one, control2: two)
                    now = end
                    next = two
                case 65: // A
                    let rx = abs(number()), ry = abs(number()), turn = number() * .pi / 180, large = flag(), sweep = flag(), end = point()
                    arc(&path, now, end, rx, ry, turn, large, sweep)
                    now = end
                case 90: path.closeSubpath(); now = begin // Z
                default: return
                }
                handle = next
                first = false
            } while letter & 0xDF != 90 && more()
        }
    }

    /// The SVG standard's own way from two end points to a centre (appendix B.2.4).
    private static func arc(_ path: inout Path, _ a: CGPoint, _ b: CGPoint, _ rx0: CGFloat, _ ry0: CGFloat, _ turn: CGFloat, _ large: Bool, _ sweep: Bool) {
        guard rx0 > 0, ry0 > 0, a != b else { return path.addLine(to: b) }
        let dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2
        let x = cos(turn) * dx + sin(turn) * dy, y = -sin(turn) * dx + cos(turn) * dy
        let grow = max(1, sqrt(x * x / (rx0 * rx0) + y * y / (ry0 * ry0))), rx = rx0 * grow, ry = ry0 * grow
        let under = rx * rx * y * y + ry * ry * x * x
        let k = (large == sweep ? -1 : 1) * sqrt(max(0, (rx * rx * ry * ry - under) / under))
        let cx = k * rx * y / ry, cy = -k * ry * x / rx
        let from = atan2((y - cy) / ry, (x - cx) / rx), to = atan2((-y - cy) / ry, (-x - cx) / rx)
        let place = CGAffineTransform(translationX: cos(turn) * cx - sin(turn) * cy + (a.x + b.x) / 2, y: sin(turn) * cx + cos(turn) * cy + (a.y + b.y) / 2).rotated(by: turn).scaledBy(x: rx, y: ry)
        var piece = Path()
        piece.addArc(center: .zero, radius: 1, startAngle: .radians(from), endAngle: .radians(to), clockwise: !sweep, transform: place)
        // Joined to the line so far: only the curves are taken over, not a new beginning.
        piece.forEach { e in if case .curve(let p, let c1, let c2) = e { path.addCurve(to: p, control1: c1, control2: c2) } }
    }
}

/// A press answers at once, before anything has loaded.
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect).opacity(configuration.isPressed ? 0.55 : 1).scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.snappy(duration: configuration.isPressed ? 0.08 : 0.25), value: configuration.isPressed)
    }
}

/// The capsule buttons of the design: one strong, the others quiet.
struct Pill: ButtonStyle {
    var main = false, danger = false, big = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(face(big ? .body : .subheadline, .semibold)).multilineTextAlignment(.center)
            .padding(.horizontal, 16).frame(maxWidth: big ? .infinity : nil, minHeight: big ? 50 : 38)
            .foregroundStyle(danger ? Color.bad : main ? .onBrand : .brand)
            .background(main && !danger ? Color.brand : .fill, in: .capsule).contentShape(.capsule)
            .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.7 : 1).scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: configuration.isPressed ? 0.08 : 0.25), value: configuration.isPressed)
    }
}

/// Lines of pieces that wrap like words.
struct Flow: Layout {
    var gap: CGFloat = 8
    /// Each line is stretched to the full width.
    var fill = false
    /// Pieces of unlike height stand on one middle line.
    var middle = false
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { set(proposal.width ?? .infinity, subviews).0 }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, set(b.width, subviews).1) { v.place(at: CGPoint(x: b.minX + p.minX, y: b.minY + p.minY), proposal: ProposedViewSize(p.size)) }
    }
    private func set(_ width: CGFloat, _ views: Subviews) -> (CGSize, [CGRect]) {
        var out: [CGRect] = [], x: CGFloat = 0, y: CGFloat = 0, high: CGFloat = 0, wide: CGFloat = 0, first = 0
        func end() {
            let more = fill && width.isFinite ? max(0, width - (x - gap)) / CGFloat(max(1, out.count - first)) : 0
            for i in first..<out.count {
                out[i].origin.x += more * CGFloat(i - first)
                out[i].size.width += more
                if middle { out[i].origin.y += (high - out[i].height) / 2 }
            }
            if more > 0 { wide = width }
            first = out.count
        }
        for v in views {
            var s = v.sizeThatFits(.unspecified)
            if s.width > width { s = v.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0, x + s.width > width { end(); x = 0; y += high + gap; high = 0 }
            out.append(CGRect(origin: CGPoint(x: x, y: y), size: s))
            x += s.width + gap
            high = max(high, s.height)
            wide = max(wide, x - gap)
        }
        end()
        return (CGSize(width: wide, height: y + high), out)
    }
}
