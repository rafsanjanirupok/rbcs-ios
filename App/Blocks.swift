import Charts
import SwiftUI

/// What one open screen remembers and does: which parts are folded open, which form is up, what a button asked for.
@MainActor @Observable final class Desk {
    var path: String
    var page: Page?
    var pieces: [Piece] = []
    var open: Set<String> = []
    var form: J?
    var asking: J?
    var busy = false
    var scanning = false
    var pocket: String?
    /// Counts up when the screen should stand at its beginning again.
    var top = 0
    /// Puts another page in the place of this one (tabs, filters, page numbers).
    @ObservationIgnored var turn: (String) -> Void = { _ in }
    /// What the website shows after something was saved. True: the form stood on the page itself, so the answer takes its place.
    @ObservationIgnored var land: (Page, Bool) -> Void = { _, _ in }

    init(_ path: String) { self.path = path }

    var forms: [J] {
        var out: [J] = []
        func look(_ blocks: [J]) {
            for b in blocks {
                switch b["k"].s {
                case "form": out.append(b)
                case "opens": out += b["items"].list
                default: look(b["blocks"].list)
                }
            }
        }
        look(page?.blocks ?? [])
        return out
    }

    func show(_ page: Page) {
        self.page = page
        pieces = Piece.cut(page.blocks, open)
    }

    func fold(_ id: String) {
        if open.contains(id) { open.remove(id) } else { open.insert(id) }
        if let page { pieces = Piece.cut(page.blocks, open) }
    }

    func go(_ path: String) {
        guard path.hasPrefix("/") else {
            if let url = URL(string: path), ["https", "tel", "mailto"].contains(url.scheme) { UIApplication.shared.open(url) }
            return
        }
        let parts = path.split(separator: "#", maxSplits: 1).map(String.init)
        if let id = parts.dropFirst().first, parts[0] == Model.key(self.path), let hit = forms.first(where: { $0["id"].s == id }) { form = hit; return }
        Model.shared.open(path)
    }

    /// A button of the page: a place to go, or something to do (after its question, if it has one).
    func press(_ a: J, sure: Bool = false) {
        if let u = a["u"].text { return go(u) }
        guard let to = a["p"].text, !busy else { return }
        if a["c"].has, !sure { asking = a; return }
        busy = true
        Task {
            defer { busy = false }
            do { land(try await Model.shared.send(to, a["f"].list.map { ($0[0].s, $0[1].s) }), false) } catch { Model.shared.toast = .init(text: Model.words(error), bad: true) }
        }
    }
}

/// One line of the screen. A page is cut into lines so that only the ones in sight are drawn: long lists stay smooth.
struct Piece: Identifiable {
    enum Kind { case head, fold, row, block }
    let id: String
    let kind: Kind
    let b: J
    var place = 0
    var card = false, first = false, last = false, open = false

    static func cut(_ blocks: [J], _ open: Set<String>) -> [Piece] {
        blocks.enumerated().flatMap { i, b in top(b, "\(i)", open) }
    }

    private static func top(_ b: J, _ id: String, _ open: Set<String>) -> [Piece] {
        switch b["k"].s {
        case "card", "group", "list":
            var all = inside(b, id, open)
            for i in all.indices { all[i].card = true }
            if !all.isEmpty { all[0].first = true; all[all.count - 1].last = true }
            return all
        default: return [Piece(id: id, kind: .block, b: b)]
        }
    }

    private static func inside(_ b: J, _ id: String, _ open: Set<String>) -> [Piece] {
        switch b["k"].s {
        case "list": return b["rows"].list.enumerated().map { Piece(id: "\(id).\($0)", kind: .row, b: $1, place: $0, open: open.contains("\(id).\($0)")) }
        case "card":
            let head = b["title"].has || b["see"].has ? [Piece(id: id, kind: .head, b: b)] : []
            return head + b["blocks"].list.enumerated().flatMap { inside($1, "\(id).\($0)", open) }
        case "group":
            // The website remembers a part as open; a tap turns that around.
            let shown = b["open"].on != open.contains(id)
            return [Piece(id: id, kind: .fold, b: b, open: shown)] + (shown ? b["blocks"].list.enumerated().flatMap { inside($1, "\(id).\($0)", open) } : [])
        default: return [Piece(id: id, kind: .block, b: b)]
        }
    }
}

struct PieceView: View {
    let p: Piece
    @Environment(Desk.self) private var desk

    var body: some View {
        if p.card {
            inner.padding(.horizontal, 16).padding(.top, p.first && p.kind != .row ? 6 : 0).padding(.bottom, p.last && p.kind != .row ? 14 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.card, in: UnevenRoundedRectangle(cornerRadii: .init(topLeading: p.first ? 26 : 0, bottomLeading: p.last ? 26 : 0, bottomTrailing: p.last ? 26 : 0, topTrailing: p.first ? 26 : 0), style: .continuous))
                .overlay(alignment: .top) { if p.kind == .row || p.kind == .fold, !p.first { Color.line.frame(height: 0.5).padding(.leading, p.b["ic"].has ? 62 : 16) } }
                .padding(.bottom, p.last ? 14 : 0)
        } else { inner.padding(.bottom, 14) }
    }

    @ViewBuilder private var inner: some View {
        switch p.kind {
        case .head: CardHead(b: p.b)
        case .fold:
            Button { withAnimation(.snappy(duration: 0.28)) { desk.fold(p.id) } } label: {
                HStack(spacing: 12) {
                    if let i = p.b["i"].text { Tile(icon: i, color: .tile(p.place)) }
                    Text(p.b["title"].s).font(face(.body, .semibold)).frame(maxWidth: .infinity, alignment: .leading)
                    if let n = p.b["badge"].text { Badge(text: n) }
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).rotationEffect(.degrees(p.open ? 180 : 0))
                }.frame(minHeight: 54)
            }.buttonStyle(Press())
        case .row: if p.b["f"].has { Record(p: p) } else { Item(p: p) }
        case .block: BlockView(b: p.b, card: p.card).padding(.vertical, p.card ? 7 : 0)
        }
    }
}

struct CardHead: View {
    let b: J
    @Environment(Desk.self) private var desk
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(b["title"].s).font(face(.title3, .bold)).accessibilityAddTraits(.isHeader)
                if let n = b["badge"].text { Badge(text: n) }
                Spacer(minLength: 4)
                if let l = b["see"]["l"].text { Button(l) { desk.go(b["see"]["u"].s) }.font(face(.subheadline)).foregroundStyle(Color.brand).buttonStyle(Press()) }
            }
            if let h = b["help"].text { Text(h).font(face(.subheadline)).foregroundStyle(.secondary) }
        }.padding(.top, 12).padding(.bottom, 6)
    }
}

struct Badge: View {
    let text: String
    var tone = ""
    var body: some View {
        let c = Color.tone(tone)
        Text(text).font(face(.footnote, .semibold)).foregroundStyle(c ?? .secondary).padding(.horizontal, 9).padding(.vertical, 3)
            .background(c.map { $0.opacity(0.14) } ?? .fill, in: .capsule)
    }
}

/// The buttons of a row or a card; more than three stand in a menu.
struct Actions: View {
    let items: [J]
    var big = false
    @Environment(Desk.self) private var desk
    var body: some View {
        let shown = items.count > 4 ? Array(items.prefix(3)) : items
        Flow {
            ForEach(shown.indices, id: \.self) { i in
                Button { desk.press(shown[i]) } label: { label(shown[i]) }
                    .buttonStyle(Pill(main: shown[i]["main"].on, danger: shown[i]["danger"].on, big: big)).disabled(shown[i]["off"].on)
            }
            if shown.count < items.count {
                Menu { ForEach(shown.count..<items.count, id: \.self) { i in Button(items[i]["l"].s) { desk.press(items[i]) } } } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(Color.brand).frame(width: 46, height: big ? 50 : 38).background(Color.fill, in: .capsule)
                }.accessibilityLabel(say("More", "আরও"))
            }
        }
    }
    @ViewBuilder private func label(_ a: J) -> some View {
        if let i = a["i"].text { HStack(spacing: 7) { Glyph(name: i, size: 18); Text(a["l"].s) } } else { Text(a["l"].s) }
    }
}

/// One thing per line, as in Apple's Settings.
struct Item: View {
    let p: Piece
    @Environment(Desk.self) private var desk
    var body: some View {
        let b = p.b
        VStack(alignment: .leading, spacing: 8) {
            if let u = b["u"].text { Button { desk.go(u) } label: { line }.buttonStyle(Press()) } else { line }
            if b["a"].has { Actions(items: b["a"].list).padding(.bottom, 10) }
        }
    }
    private var line: some View {
        let b = p.b
        return HStack(spacing: 12) {
            if let i = b["ic"].text { Tile(icon: i, color: .tile(p.place, b["tone"].s)) } else if let u = b["i"].text { Picture(path: u).frame(width: 44, height: 44).clipShape(.circle) }
            VStack(alignment: .leading, spacing: 2) {
                Text(b["t"].s).font(face(.body, .semibold))
                if let s = b["s"].text { Text(s).font(face(.subheadline)).foregroundStyle(.secondary) }
            }.frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
            if b["e"].has {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(b["e"].s).font(face(.body, .semibold)).foregroundStyle(Color.tone(b["tone"].s) ?? .primary)
                    if let e = b["e2"].text { Text(e).font(face(.footnote)).foregroundStyle(.secondary) }
                }.multilineTextAlignment(.trailing).layoutPriority(0.5)
            }
            if b["u"].has { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
        }.padding(.vertical, 10).frame(minHeight: 58)
    }
}

/// A line of a business list. The same facts stand in the same places as on the website's phone card.
struct Record: View {
    let p: Piece
    @Environment(Desk.self) private var desk

    private func at(_ place: String) -> [J] { p.b["f"].list.filter { $0["p"].s == place } }

    var body: some View {
        let b = p.b, rest = at("")
        VStack(alignment: .leading, spacing: 8) {
            if let u = b["u"].text { Button { desk.go(u) } label: { top }.buttonStyle(Press()) } else { top }
            if p.open {
                VStack(spacing: 0) { ForEach(rest.indices, id: \.self) { i in Fact(f: rest[i]) } }.transition(.opacity)
            }
            if !rest.isEmpty || b["a"].has {
                HStack(alignment: .top, spacing: 8) {
                    if !rest.isEmpty {
                        Button { withAnimation(.snappy(duration: 0.28)) { desk.fold(p.id) } } label: {
                            HStack(spacing: 5) { Text(say("Details", "বিস্তারিত")); Image(systemName: "chevron.down").font(.caption.weight(.bold)).rotationEffect(.degrees(p.open ? 180 : 0)) }
                        }.buttonStyle(Pill())
                    }
                    if b["a"].has { Actions(items: b["a"].list) }
                }
            }
        }.padding(.vertical, 13).fontWeight(b["total"].on ? .bold : nil)
    }

    private var top: some View {
        VStack(alignment: .leading, spacing: 5) {
            pair(Text(p.b["t"].s).font(face(.body, .semibold)), at("quantity"), strong: true)
            if let s = p.b["s"].text { Text(s).font(face(.subheadline)).foregroundStyle(.secondary) }
            if let who = at("party").first {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    words(who).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(at("status").indices, id: \.self) { state(at("status")[$0]) }
                }
            } else if let s = at("status").first { state(s) }
            if at("second").first != nil || !at("amount").isEmpty {
                pair(Text(at("second").first?["v"].s ?? "").font(face(.subheadline)).foregroundStyle(.secondary), at("amount"), strong: true)
            }
            let shown = at("shown")
            ForEach(shown.indices, id: \.self) { i in Fact(f: shown[i], line: false) }
        }.frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
    }

    private func pair(_ left: some View, _ right: [J], strong: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            left.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 1) {
                ForEach(right.indices, id: \.self) { i in
                    Text(right[i]["v"].s).font(face(.body, .semibold)).foregroundStyle(Color.tone(right[i]["tone"].s) ?? .primary)
                    if let s = right[i]["s"].text { Text(s).font(face(.footnote)).foregroundStyle(.secondary) }
                }
            }.multilineTextAlignment(.trailing)
        }
    }

    private func words(_ f: J) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(f["v"].s).font(face(.subheadline)).foregroundStyle(.secondary)
            if let s = f["s"].text { Text(s).font(face(.footnote)).foregroundStyle(.secondary) }
        }
    }

    private func state(_ f: J) -> some View { Badge(text: [f["v"].s, f["s"].s].filter { !$0.isEmpty }.joined(separator: " · "), tone: f["tone"].s) }
}

/// A name and its value.
struct Fact: View {
    let f: J
    var line = true
    @Environment(Desk.self) private var desk
    var body: some View {
        let value = VStack(alignment: .trailing, spacing: 1) {
            if f["badge"].on { Badge(text: f["v"].s, tone: f["tone"].s) } else { Text(f["v"].s).font(face(.subheadline)).foregroundStyle(f["u"].has && line ? Color.brand : .primary) }
            if let s = f["s"].text { Text(s).font(face(.footnote)).foregroundStyle(.secondary) }
        }.multilineTextAlignment(.trailing)
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(f["l"].s).font(face(.subheadline)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            if line, let u = f["u"].text { Button { desk.go(u) } label: { value }.buttonStyle(Press()) } else { value.textSelection(.enabled) }
        }
        .padding(.vertical, line ? 9 : 1)
        .overlay(alignment: .top) { if line { Color.line.frame(height: 0.5) } }
    }
}

/// Pictures are asked for with the same sign-in, and only from the website itself.
struct Picture: View {
    let path: String
    var body: some View {
        AsyncImage(url: Site.url(path)) { $0.resizable().scaledToFill() } placeholder: { Color.fill }
    }
}

struct BlockView: View {
    let b: J
    var card = false
    @Environment(Desk.self) private var desk

    var body: some View {
        switch b["k"].s {
        case "title": TitleBlock(b: b)
        case "head": Text(b["x"].s).font(face(b["n"].i <= 2 ? .title3 : .headline, .bold)).padding(.horizontal, card ? 0 : 4).accessibilityAddTraits(.isHeader)
        case "text": Text(b["x"].s).font(face(b["quiet"].on ? .subheadline : .body)).foregroundStyle(b["quiet"].on ? .secondary : .primary).textSelection(.enabled).padding(.horizontal, card ? 0 : 4)
        case "note": note
        case "stats": Stats(items: b["items"].list, card: card)
        case "facts": facts
        case "buttons": Actions(items: b["items"].list, big: !card)
        case "opens": opens
        case "tabs": Tabs(items: b["items"].list)
        case "tiles", "links": tiles
        case "meter": ProgressView(value: min(b["v"].d, b["max"].d), total: max(b["max"].d, 0.0001)) { b["x"].text.map { Text($0).font(face(.footnote)) } }.tint(.brand)
        case "image": Picture(path: b["u"].s).frame(width: 96, height: 96).clipShape(.rect(cornerRadius: 20, style: .continuous)).accessibilityLabel(b["x"].s)
        case "empty": empty
        case "chambers": chambers
        case "legend": legend
        case "pockets": pockets
        case "scan": scan
        case "pages": pages
        case "grid": boxed { Grid2(b: b) }
        case "filter": FilterView(b: b).id(desk.path)
        case "form": inlineForm
        default: EmptyView()
        }
    }

    @ViewBuilder private func boxed(@ViewBuilder _ inner: () -> some View) -> some View {
        if card { inner() } else { inner().padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.card, in: .rect(cornerRadius: 26, style: .continuous)) }
    }

    private var note: some View {
        let c = Color.tone(b["tone"].s) ?? .info
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: ["bad": "exclamationmark.octagon.fill", "warn": "exclamationmark.triangle.fill", "ok": "checkmark.circle.fill"][b["tone"].s] ?? "info.circle.fill").foregroundStyle(c)
                Text(b["x"].s).font(face(.subheadline))
            }
            if b["items"].has { Actions(items: b["items"].list) }
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(c.opacity(0.1), in: .rect(cornerRadius: 18, style: .continuous))
    }

    private var facts: some View {
        let items = b["items"].list
        return boxed { VStack(spacing: 0) { ForEach(items.indices, id: \.self) { Fact(f: items[$0]) } } }
    }

    /// The page's forms: each opens as a sheet from its button.
    private var opens: some View {
        let all = b["items"].list
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(all.indices.filter { all[$0]["main"].on }, id: \.self) { i in
                Button { open(all[i]) } label: { Label(all[i]["title"].s, systemImage: "plus").frame(maxWidth: .infinity) }.buttonStyle(Pill(main: true, big: true))
            }
            let others = all.indices.filter { !all[$0]["main"].on }
            if !others.isEmpty {
                Flow { ForEach(others, id: \.self) { i in Button(all[i]["title"].s) { open(all[i]) }.buttonStyle(Pill(danger: all[i]["danger"].on)) } }
            }
        }
    }
    private func open(_ f: J) { if let u = f["launch"].text { desk.go(u) } else { desk.form = f } }

    private var tiles: some View {
        let items = b["items"].list, two = [GridItem(.adaptive(minimum: 150), spacing: 4)]
        return LazyVGrid(columns: two, alignment: .leading, spacing: 4) {
            ForEach(items.indices, id: \.self) { i in
                Button { desk.press(items[i]) } label: {
                    HStack(spacing: 10) {
                        Tile(icon: items[i]["i"].s, color: .tile(i))
                        Text(items[i]["l"].s).font(face(.subheadline)).lineLimit(2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(minHeight: 50)
                }.buttonStyle(Press())
            }
        }
    }

    private var empty: some View {
        HStack(spacing: 12) {
            Image(systemName: "tray").font(.title3).foregroundStyle(.secondary)
            Text(b["x"].s).font(face(.subheadline)).foregroundStyle(.secondary)
        }.padding(card ? 0 : 18).frame(maxWidth: .infinity, alignment: .leading).background(card ? .clear : Color.card, in: .rect(cornerRadius: 26, style: .continuous))
    }

    private var chambers: some View {
        let items = b["items"].list
        return VStack(spacing: 10) {
            ForEach(items.indices, id: \.self) { i in
                let c = items[i]
                VStack(alignment: .leading, spacing: 7) {
                    HStack { Text(c["t"].s).font(face(.headline, .semibold)); Spacer(); Text(c["v"].s).font(face(.headline, .bold)) }
                    if c["p"].has { ProgressView(value: min(1, max(0, c["p"].d))).tint(c["p"].d > 0.9 ? .warn : .brand) }
                    Text(c["s"].s).font(face(.subheadline)).foregroundStyle(.secondary)
                    if c["temp"].has || c["wet"].has {
                        HStack(spacing: 14) {
                            if let t = c["temp"].text { Label(t, systemImage: "thermometer.medium") }
                            if let w = c["wet"].text { Label(w, systemImage: "humidity") }
                        }.font(face(.subheadline, .semibold))
                    }
                    if let n = c["n"].text { Text(n).font(face(.footnote)).foregroundStyle(Color.tone(c["tone"].s) ?? .secondary) }
                }.padding(14).background(Color.fill, in: .rect(cornerRadius: 18, style: .continuous))
            }
        }
    }

    static func pocket(_ state: String) -> Color {
        ["empty": Color.pair(0x1F8A57, 0x3ECF8A), "partial": .pair(0xB98900, 0xF0C14B), "full": .pair(0x5F6673, 0x9AA3B2), "due": .pair(0xD70015, 0xFF6961), "booked": .pair(0x2B6CD4, 0x6FA3FF),
         "reserved": .pair(0x7B4FC9, 0xB692F5), "rotating": .pair(0xB25000, 0xFFB340)][state] ?? .secondary
    }

    private var legend: some View {
        Flow(gap: 12) {
            ForEach(b["items"].list.indices, id: \.self) { i in
                let l = b["items"][i]
                HStack(spacing: 6) {
                    if l["c"].s != "number" { RoundedRectangle(cornerRadius: 4).fill(Self.pocket(l["c"].s)).frame(width: 14, height: 14) }
                    Text(l["x"].s).font(face(.footnote)).foregroundStyle(.secondary)
                }
            }
        }.padding(.horizontal, card ? 0 : 4)
    }

    /// Pocket number and free sacks are what the storekeeper looks for; the colour says how full.
    private var pockets: some View {
        let items = b["items"].list
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 86), spacing: 8)], spacing: 8) {
            ForEach(items.indices, id: \.self) { i in
                let q = items[i], c = Self.pocket(q["state"].s)
                Button { desk.pocket = q["id"].text } label: {
                    VStack(spacing: 2) {
                        Text(q["t"].s).font(.system(.subheadline, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                        Text(q["free"].s).font(face(.title2, .bold)).foregroundStyle(c)
                        if let s = q["s"].text { Text(s).font(.caption2).lineLimit(1) }
                        Text(q["n"].s).font(face(.caption1)).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity).padding(.vertical, 9).padding(.horizontal, 4)
                        .background(c.opacity(0.16), in: .rect(cornerRadius: 16, style: .continuous))
                }.buttonStyle(Press())
            }
        }
    }

    private var scan: some View {
        boxed {
            Button { desk.scanning = true } label: {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "barcode.viewfinder").font(.title2).foregroundStyle(.white).frame(width: 46, height: 46).background(Color.tile(1), in: .rect(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(b["title"].s).font(face(.headline, .semibold))
                        Text(b["x"].s).font(face(.subheadline)).foregroundStyle(.secondary)
                    }.multilineTextAlignment(.leading)
                }
            }.buttonStyle(Press())
        }
    }

    private var pages: some View {
        HStack {
            Button { b["prev"].text.map(desk.turn) } label: { Image(systemName: "chevron.left").frame(width: 24) }.buttonStyle(Pill()).disabled(!b["prev"].has).accessibilityLabel(say("Previous page", "আগের পাতা"))
            Spacer()
            Text(b["x"].s).font(face(.subheadline)).foregroundStyle(.secondary)
            Spacer()
            Button { b["next"].text.map(desk.turn) } label: { Image(systemName: "chevron.right").frame(width: 24) }.buttonStyle(Pill()).disabled(!b["next"].has).accessibilityLabel(say("Next page", "পরের পাতা"))
        }
    }

    /// The only form of a page is shown on the page itself; one inside a folded part opens as a sheet.
    @ViewBuilder private var inlineForm: some View {
        if b["inline"].on { FormView(form: b, sheet: false).id("\(desk.path) \(desk.top)") } else {
            Button(b["title"].text ?? b["buttons"][0]["l"].s) { desk.form = b }.buttonStyle(Pill(danger: b["danger"].on))
        }
    }
}

struct TitleBlock: View {
    let b: J
    @State private var help = false
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(b["x"].s).font(Font(UIFont.systemFont(ofSize: UIFontMetrics(forTextStyle: .largeTitle).scaledValue(for: 33), weight: .bold).withKalpurush as CTFont)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if b["help"].has {
                    Button { withAnimation(.snappy(duration: 0.25)) { help.toggle() } } label: { Image(systemName: "questionmark.circle").font(.title3).foregroundStyle(Color.brand).frame(width: 40, height: 40) }
                        .buttonStyle(Press()).accessibilityLabel(say("How to work here", "এখানে কীভাবে কাজ করবেন"))
                }
            }
            if let who = b["who"].text { Text(who).font(face(.headline, .semibold)).foregroundStyle(.secondary) }
            if let sub = b["sub"].text { Text(sub).font(face(.subheadline)).foregroundStyle(.secondary) }
            if let date = b["date"].text {
                HStack(spacing: 8) {
                    Text(date)
                    if b["clock"].on { TimelineView(.periodic(from: .now, by: 1)) { Text(Self.clock($0.date)).monospacedDigit() } }
                }.font(face(.subheadline)).foregroundStyle(.secondary)
            }
            if help, let h = b["help"].text { Text(h).font(face(.subheadline)).foregroundStyle(.secondary).transition(.opacity) }
        }.padding(.horizontal, 4).frame(maxWidth: .infinity, alignment: .leading)
    }

    private static let maker: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "Asia/Dhaka")
        return f
    }()
    static func clock(_ date: Date) -> String {
        maker.locale = Locale(identifier: Words.bangla ? "bn_BD@numbers=beng" : "en_US")
        maker.dateFormat = Words.bangla ? "h:mm:ss B" : "h:mm:ss a"
        return maker.string(from: date)
    }
}

struct Stats: View {
    let items: [J]
    let card: Bool
    @Environment(Desk.self) private var desk
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 10, alignment: .top)], spacing: 10) {
            ForEach(items.indices, id: \.self) { i in
                let s = items[i]
                if let u = s["u"].text { Button { desk.go(u) } label: { box(s, i) }.buttonStyle(Press()) } else { box(s, i) }
            }
        }
    }
    private func box(_ s: J, _ i: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top) {
                if let icon = s["i"].text { Tile(icon: icon, color: .tile([0, 3, 1, 2][i % 4], s["tone"].s)) }
                Spacer(minLength: 0)
                if let r = s["ring"].text {
                    ZStack {
                        Circle().stroke(Color.fill, lineWidth: 5)
                        Circle().trim(from: 0, to: min(1, (r.figure ?? 0) / 100)).stroke(Color.brand, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                        Text(r).font(face(.caption2, .bold))
                    }.frame(width: 46, height: 46)
                }
            }
            Text(s["l"].s).font(face(.footnote)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(s["v"].s).font(face(.title2, .bold)).foregroundStyle(Color.tone(s["tone"].s) ?? .primary).lineLimit(1).minimumScaleFactor(0.55).contentTransition(.numericText())
                if let u = s["unit"].text { Text(u).font(face(.footnote)).foregroundStyle(.secondary) }
            }
            if let n = s["n"].text { Text(n).font(face(.caption1)).foregroundStyle(.secondary) }
            if let g = s["go"].text { Text(g).font(face(.subheadline)).foregroundStyle(Color.brand) }
        }
        .multilineTextAlignment(.leading).padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(card ? Color.fill : .card, in: .rect(cornerRadius: card ? 18 : 26, style: .continuous))
    }
}

/// Choices beside each other in one capsule. They change the page in place.
struct Tabs: View {
    let items: [J]
    @Environment(Desk.self) private var desk
    @State private var chosen: Int?
    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(items.indices, id: \.self) { i in
                        let on = chosen.map { $0 == i } ?? items[i]["on"].on
                        Button {
                            withAnimation(.snappy(duration: 0.25)) { chosen = i }
                            items[i]["u"].text.map(desk.turn)
                        } label: {
                            HStack(spacing: 6) {
                                Text(items[i]["l"].s).font(face(.subheadline, on ? .semibold : .regular)).lineLimit(1)
                                if let c = items[i]["c"].text { Text(c).font(face(.footnote, .semibold)).foregroundStyle(.secondary) }
                            }.padding(.horizontal, 14).frame(height: 36)
                                .background { if on { Capsule().fill(Color.pair(0xFFFFFF, 0x636366)).shadow(color: .black.opacity(0.12), radius: 4, y: 2) } }
                        }.buttonStyle(Press()).id(i).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }.padding(3).background(Color.fill, in: .capsule)
            }.scrollIndicators(.hidden).scrollClipDisabled()
                .onAppear { if let on = items.firstIndex(where: { $0["on"].on }) { reader.scrollTo(on, anchor: .center) } }
        }.onChange(of: items.map { $0["on"].on }) { chosen = nil }
    }
}

/// A small table of figures; the first figures are drawn as a line above it when there are enough of them.
struct Grid2: View {
    let b: J
    @Environment(Desk.self) private var desk
    @State private var all = false
    var body: some View {
        let heads = b["heads"].list, rows = b["rows"].list, shown = all ? rows : Array(rows.prefix(12))
        VStack(alignment: .leading, spacing: 10) {
            chart(heads, rows.filter { !$0["total"].on })
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 0) {
                    GridRow { ForEach(heads.indices, id: \.self) { i in Text(heads[i].s).font(face(.footnote, .semibold)).foregroundStyle(.secondary).padding(.vertical, 7) } }
                    ForEach(shown.indices, id: \.self) { r in
                        Rectangle().fill(Color.line).frame(height: 0.5).gridCellUnsizedAxes(.horizontal)
                        GridRow {
                            let cells = shown[r]["c"].list
                            ForEach(cells.indices, id: \.self) { i in
                                let c = cells[i]
                                Text(c["x"].s).font(face(.subheadline, shown[r]["total"].on ? .bold : .regular)).foregroundStyle(c["u"].has ? .brand : Color.tone(c["tone"].s) ?? .primary)
                                    .padding(.vertical, 8).gridCellColumns(max(1, c["span"].i)).gridColumnAlignment(c["num"].on ? .trailing : .leading)
                                    .onTapGesture { if let u = c["u"].text { desk.go(u) } }
                            }
                        }
                    }
                }
            }.scrollIndicators(.hidden)
            if rows.count > shown.count { Button(say("Show all", "সব দেখুন")) { all = true }.buttonStyle(Pill()) }
        }
    }

    @ViewBuilder private func chart(_ heads: [J], _ rows: [J]) -> some View {
        let column = rows.first?["c"].list.indices.first { $0 > 0 && rows[0]["c"][$0]["num"].on }
        let points = column.map { c in rows.compactMap { $0["c"][c]["x"].s.figure } } ?? []
        if let column, points.count >= 5, points.count == rows.count, points.contains(where: { $0 != 0 }) {
            VStack(alignment: .leading, spacing: 6) {
                Text(heads.indices.contains(column) ? heads[column].s : "").font(face(.subheadline, .semibold))
                Chart(points.indices, id: \.self) { i in
                    AreaMark(x: .value("", i), y: .value("", points[i])).foregroundStyle(LinearGradient(colors: [.brand.opacity(0.28), .brand.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("", i), y: .value("", points[i])).foregroundStyle(Color.brand)
                }.chartXAxis(.hidden).frame(height: 160).accessibilityHidden(true)
                HStack { Text(rows.first?["c"][0]["x"].s ?? ""); Spacer(); Text(rows.last?["c"][0]["x"].s ?? "") }.font(face(.caption1)).foregroundStyle(.secondary)
            }
        }
    }
}
