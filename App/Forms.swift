import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// What a person has filled in so far. The website checks everything again when it is sent.
@MainActor @Observable final class Filled {
    let form: J
    var hidden: [(String, String)]
    var text: [String: String] = [:]
    var many: [String: Set<String>] = [:]
    var files: [String: Site.File] = [:]
    var errors: [String: String] = [:]
    /// Choices that came later: searched, linked or newly added.
    var options: [String: [J]] = [:]
    var problem: String?
    var sending = false
    var changed = false

    init(_ form: J) {
        self.form = form
        hidden = form["h"].list.map { ($0[0].s, $0[1].s) }
        for f in fields where f["n"].has {
            let n = f["n"].s
            if f["ty"].s == "checks" { many[n] = Set(f["v"].list.map(\.s)) } else { text[n] = f["ty"].s == "time" ? Self.time(f["v"].s) : f["v"].s }
            if let e = f["error"].text { errors[n] = e }
        }
        settle()
    }

    var fields: [J] { form["fields"].list }

    /// "11:09 অপরাহ্ণ" or "11:09 PM" as 23:09.
    static func time(_ s: String) -> String {
        let a = s.ascii
        guard let m = a.firstMatch(of: #/(\d{1,2}):(\d{2})/#), var h = Int(m.1) else { return "" }
        if a.contains("অপরাহ্ণ") || a.uppercased().contains("PM") { h = h % 12 + 12 } else if a.contains("পূর্বাহ্ণ") || a.uppercased().contains("AM") { h %= 12 }
        return String(format: "%02d:%@", h, String(m.2))
    }

    func set(_ name: String, _ value: String) {
        guard text[name] != value else { return }
        text[name] = value
        errors[name] = nil
        changed = true
        if name == "gate_entry_id" {
            // A truck that came with a customer keeps that customer.
            let own = fields.first { $0["n"].s == name }.flatMap { f in all(f).first { $0[0].s == value } }?[3].text
            if let own, text["customer_id"] != nil { text["customer_id"] = own } else if locked { text["customer_id"] = "" }
            locked = own != nil
        }
        settle()
    }
    private(set) var locked = false

    /// A choice that no longer fits what was chosen before it is taken back.
    private func settle() {
        for f in fields where f["ty"].s == "select" && (f["stock"].has || f["n"].s.hasSuffix("[lot_id]") || f["relFrom"].has) {
            let n = f["n"].s
            if let v = text[n], !v.isEmpty, !choices(f).contains(where: { $0[0].s == v }) { text[n] = "" }
        }
        if text["visit_type"] == "visit" { for f in fields where f["visitHide"].on { text[f["n"].s] = "" } }
    }

    func shown(_ f: J) -> Bool { !(f["visitHide"].on && text["visit_type"] == "visit") }

    private func all(_ f: J) -> [J] { options[f["n"].s] ?? f["o"].list }

    /// The choices that fit: sacks of the chosen customer, pockets that hold the chosen SR.
    func choices(_ f: J) -> [J] {
        let n = f["n"].s, all = all(f)
        if n == "customer_id", locked, let now = text[n] { return all.filter { $0[0].s == now } }
        if n.hasSuffix("[lot_id]"), let who = text["customer_id"], !who.isEmpty { return all.filter { $0[3].s.isEmpty || $0[3].s == who } }
        if f["stock"].has, let lot = text[n == "from_location_id" ? "lot_id" : n.replacingOccurrences(of: "[location_id]", with: "[lot_id]")], !lot.isEmpty {
            return all.filter { f["stock"][$0[0].s.isEmpty ? "0" : $0[0].s][lot].has }
        }
        return all
    }

    /// Which list of the website a field may search, if any.
    func kind(_ f: J) -> String? { f["rel"].text ?? f["relFrom"].text.flatMap { f["relMap"][text[$0] ?? ""].text } }

    func search(_ f: J, _ words: String) async {
        guard let kind = kind(f) else { return }
        let m = Model.shared, n = f["n"].s
        let q = [("kind", kind), ("q", words), ("selected", text[n] ?? ""), ("unit_id", String(m.shell["unit"]["id"].i)), ("season_id", String(m.shell["season"]["id"].i))]
        guard let j = try? await Site.shared.json("/related-options?" + q.map { "\($0)=\(Site.escape($1))" }.joined(separator: "&")), !Task.isCancelled else { return }
        var rows = j["rows"].list.map { J([$0["id"].s, $0["name"].s]) }
        // What is chosen stays in the list, whatever was searched for.
        if let now = text[n], !now.isEmpty, !rows.contains(where: { $0[0].s == now }), let old = all(f).first(where: { $0[0].s == now }) { rows.insert(old, at: 0) }
        options[n] = [J(["", "—"])] + rows
    }

    /// Everything as the website's own form would send it.
    func answer(_ button: J?) -> [(String, String)] {
        var out = hidden
        for f in fields where f["n"].has && !f["off"].on {
            let n = f["n"].s
            switch f["ty"].s {
            case "checks": for o in f["o"].list where many[n]?.contains(o[0].s) == true { out.append((n, o[0].s)) }
            case "check": if let v = text[n], !v.isEmpty { out.append((n, f["on"].text ?? "1")) }
            case "choice": if let v = text[n], !v.isEmpty { out.append((n, v)) }
            case "file": break
            default: out.append((n, text[n] ?? ""))
            }
        }
        if let n = button?["n"].text { out.append((n, button?["v"].s ?? "")) }
        return out
    }

    /// False when something needed is still empty.
    func complete() -> Bool {
        for f in fields where f["r"].on && !f["off"].on && shown(f) {
            let n = f["n"].s
            let empty = switch f["ty"].s { case "checks": many[n]?.isEmpty ?? true; case "file": files[n] == nil; default: (text[n] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            if empty { errors[n] = say("Fill this in.", "এটি পূরণ করুন।") }
        }
        if let first = fields.first(where: { errors[$0["n"].s] != nil }) { problem = "\(first["l"].s): \(errors[first["n"].s] ?? "")"; return false }
        return true
    }

    func fill(_ values: [String: J]) -> Bool {
        let own = values.filter { v in fields.contains { $0["n"].s == v.key } }
        for (n, v) in own { set(n, v.s) }
        return !own.isEmpty
    }
}

/// A form in Apple's grouped style. As a sheet it opens over the page; the only form of a page stands on it.
struct FormView: View {
    let form: J
    let sheet: Bool
    /// Given when another form waits for what is added here.
    var added: ((Page) -> Void)?
    @State private var f: Filled
    @State private var asking: J?
    @State private var leaving = false
    @State private var scanning = false
    @State private var open: Set<Int> = []
    @Environment(Desk.self) private var desk: Desk?
    @Environment(\.dismiss) private var dismiss

    init(form: J, sheet: Bool, added: ((Page) -> Void)? = nil) {
        self.form = form
        self.sheet = sheet
        self.added = added
        _f = State(wrappedValue: Filled(form))
    }

    var body: some View {
        if sheet {
            NavigationStack {
                ScrollView { parts.padding(16) }
                    .background(Color.ground).scrollDismissesKeyboard(.interactively)
                    .navigationTitle(form["title"].s).navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button(role: .close) { if f.changed, !f.sending { leaving = true } else { dismiss() } } }
                        if canScan { ToolbarItem(placement: .primaryAction) { Button(say("Scan", "স্ক্যান"), systemImage: "barcode.viewfinder") { scanning = true } } }
                    }
                    .safeAreaInset(edge: .bottom) { buttons.padding(.horizontal, 16).padding(.bottom, 8) }
            }
            .interactiveDismissDisabled(f.changed)
            .presentationDragIndicator(.visible)
            .confirmationDialog(say("Leave without saving?", "সংরক্ষণ না করে বের হবেন?"), isPresented: $leaving, titleVisibility: .visible) {
                Button(say("Leave", "বের হন"), role: .destructive) { dismiss() }
            }
            .modifier(Extras(f: f, asking: $asking, scanning: $scanning, send: send))
        } else {
            VStack(spacing: 14) { parts; buttons }.modifier(Extras(f: f, asking: $asking, scanning: $scanning, send: send))
        }
    }

    private var canScan: Bool { f.fields.contains { ["customer_id", "lot_id", "gate_entry_id", "outward_id", "invoice_id"].contains($0["n"].s) } }

    // MARK: Parts

    private struct Part { var id: Int; var title: J?; var fields: [J] = [] }
    private var split: [Part] {
        var out = [Part(id: 0, title: nil)]
        for (i, x) in f.fields.enumerated() {
            if ["section", "note"].contains(x["ty"].s) { out.append(Part(id: i + 1, title: x)) } else if f.shown(x) { out[out.count - 1].fields.append(x) }
        }
        return out.filter { !$0.fields.isEmpty || $0.title != nil }
    }

    private var parts: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let h = form["help"].text { Text(h).font(face(.subheadline)).foregroundStyle(.secondary).padding(.horizontal, 4) }
            if !sheet, let t = form["title"].text { Text(t).font(face(.title3, .bold)).padding(.horizontal, 4) }
            if let p = f.problem {
                Label(p, systemImage: "exclamationmark.triangle.fill").font(face(.subheadline, .semibold)).foregroundStyle(Color.bad)
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Color.bad.opacity(0.1), in: .rect(cornerRadius: 18, style: .continuous))
            }
            ForEach(split, id: \.id) { part in
                let folded = part.title?["fold"].on == true && !open.contains(part.id)
                VStack(alignment: .leading, spacing: 7) {
                    if let t = part.title {
                        Button { withAnimation(.snappy(duration: 0.25)) { if folded { open.insert(part.id) } else { open.remove(part.id) } } } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t["l"].s).font(face(.headline, .semibold))
                                    if let h = t["help"].text { Text(h).font(face(.footnote)).foregroundStyle(.secondary) }
                                }.multilineTextAlignment(.leading)
                                Spacer()
                                if t["fold"].on { Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).rotationEffect(.degrees(folded ? 0 : 180)) }
                            }.padding(.horizontal, 4).frame(minHeight: t["fold"].on ? 40 : nil)
                        }.buttonStyle(Press()).disabled(!t["fold"].on)
                    }
                    if !folded, !part.fields.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(part.fields.indices, id: \.self) { i in
                                FieldView(d: part.fields[i], f: f).padding(.horizontal, 16).padding(.vertical, 10)
                                    .overlay(alignment: .top) { if i > 0 { Color.line.frame(height: 0.5).padding(.leading, 16) } }
                            }
                        }.background(Color.card, in: .rect(cornerRadius: 26, style: .continuous))
                    }
                }
            }
        }
    }

    private var buttons: some View {
        VStack(spacing: 8) {
            let all = form["buttons"].list
            ForEach(all.indices, id: \.self) { i in
                Button { press(all[i]) } label: {
                    ZStack {
                        Text(all[i]["l"].s).opacity(f.sending ? 0 : 1)
                        if f.sending { ProgressView().tint(.onBrand) }
                    }.font(face(.body, .semibold)).frame(maxWidth: .infinity, minHeight: 36)
                }
                .modifier(Strong(main: all[i]["main"].on || all.count == 1, danger: form["danger"].on)).disabled(all[i]["off"].on || f.sending)
            }
        }
    }

    // MARK: Sending

    private func press(_ b: J) {
        f.problem = nil
        guard f.complete() else { return UINotificationFeedbackGenerator().notificationOccurred(.warning) }
        if b["c"].text ?? form["c"].text != nil { asking = b } else { send(b) }
    }

    private func send(_ b: J) {
        guard !f.sending else { return }
        let to = b["u"].text ?? form["to"].s, fields = f.answer(b)
        if form["k"].s == "filter" {
            dismiss()
            desk?.turn(Self.address(to, fields))
            return
        }
        f.sending = true
        Task {
            defer { f.sending = false }
            do {
                let page = try await Model.shared.send(to, fields, files: Array(f.files.values))
                let wrong = page.flash.first { $0["tone"].s == "error" }
                let again = same(page)
                if let again {
                    // Its one-time number is used up: the next try takes the new one.
                    f.hidden = again["h"].list.map { ($0[0].s, $0[1].s) }
                    for x in again["fields"].list { if let e = x["error"].text { f.errors[x["n"].s] = e } }
                }
                if wrong != nil || !f.errors.isEmpty {
                    f.problem = wrong?["x"].text ?? f.errors.values.first
                    Model.shared.toast = nil
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                    return
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                if sheet { dismiss() }
                if let added { added(page) } else { desk?.land(page, !sheet) }
            } catch {
                f.problem = Model.words(error)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    private func same(_ page: Page) -> J? {
        let look = Desk(page.path)
        look.page = page
        return look.forms.first { $0["to"].s == form["to"].s && $0["id"].s == form["id"].s } ?? look.forms.first { $0["to"].s == form["to"].s }
    }

    static func address(_ to: String, _ fields: [(String, String)]) -> String {
        let q = fields.filter { !$0.1.isEmpty }.map { "\(Site.escape($0.0))=\(Site.escape($0.1))" }.joined(separator: "&")
        return q.isEmpty ? to : to + (to.contains("?") ? "&" : "?") + q
    }
}

/// Apple's own glass for the button that saves.
private struct Strong: ViewModifier {
    let main: Bool, danger: Bool
    func body(content: Content) -> some View {
        if main { content.buttonStyle(.glassProminent).buttonBorderShape(.capsule).tint(danger ? .bad : .brand) } else { content.buttonStyle(.glass).buttonBorderShape(.capsule).tint(danger ? .bad : .brand) }
    }
}

private struct Extras: ViewModifier {
    let f: Filled
    @Binding var asking: J?
    @Binding var scanning: Bool
    let send: (J) -> Void
    func body(content: Content) -> some View {
        content
            .alert(asking?["c"].text ?? f.form["c"].s, isPresented: Binding { asking != nil } set: { if !$0 { asking = nil } }, presenting: asking) { b in
                Button(b["l"].s, role: f.form["danger"].on ? .destructive : nil) { send(b) }
                Button(say("Cancel", "বাতিল"), role: .cancel) {}
            }
            .sheet(isPresented: $scanning) { ScanSheet(target: f.form["to"].s) { f.fill($0) } }
    }
}

struct FieldView: View {
    let d: J
    @Bindable var f: Filled
    @State private var picking = false
    @State private var photo: PhotosPickerItem?
    @State private var photos = false
    @State private var importing = false

    private var n: String { d["n"].s }
    private var value: Binding<String> { Binding { f.text[n] ?? "" } set: { f.set(n, $0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if d["ty"].s != "check" {
                HStack(spacing: 3) { Text(d["l"].s); if d["r"].on { Text("*").foregroundStyle(Color.bad).accessibilityLabel(say("required", "আবশ্যক")) } }.font(face(.footnote)).foregroundStyle(.secondary)
            }
            input.disabled(d["off"].on)
            if let e = f.errors[n] { Text(e).font(face(.footnote, .semibold)).foregroundStyle(Color.bad) }
            if let h = d["help"].text { Text(h).font(face(.footnote)).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var input: some View {
        switch d["ty"].s {
        case "select": select
        case "choice":
            Flow { ForEach(d["o"].list.indices, id: \.self) { i in let o = d["o"][i]; Button(o[1].s) { f.set(n, o[0].s) }.buttonStyle(Pill(main: f.text[n] == o[0].s)) } }
        case "check":
            Toggle(isOn: Binding { !(f.text[n] ?? "").isEmpty } set: { f.set(n, $0 ? d["on"].text ?? "1" : "") }) { Text(d["l"].s).font(face(.body)) }.tint(.brand)
        case "checks":
            ForEach(d["o"].list.indices, id: \.self) { i in
                let o = d["o"][i]
                Toggle(isOn: Binding { f.many[n]?.contains(o[0].s) ?? false } set: { if $0 { f.many[n, default: []].insert(o[0].s) } else { f.many[n]?.remove(o[0].s) }; f.errors[n] = nil; f.changed = true }) { Text(o[1].s).font(face(.body)) }.tint(.brand)
            }
        case "date": day("yyyy-MM-dd", .date)
        case "time": day("HH:mm", .hourAndMinute)
        case "month": month
        case "file": file
        case "area": TextField(d["ph"].s, text: limited, axis: .vertical).lineLimit(2...8).font(face(.body))
        case "secret": SecureField(d["ph"].s, text: value).font(face(.body))
        default:
            let kind = d["ty"].s, number = ["number", "finance"].contains(kind)
            TextField(d["ph"].s, text: limited).font(face(.body, number ? .semibold : nil))
                .keyboardType(kind == "tel" ? .phonePad : number ? (d["scale"].i > 0 ? .decimalPad : .numbersAndPunctuation) : d["id"].on ? .asciiCapable : .default)
                .textInputAutocapitalization(d["id"].on ? .characters : .sentences).autocorrectionDisabled(d["id"].on || number)
        }
    }

    private var limited: Binding<String> { Binding { f.text[n] ?? "" } set: { let m = d["max"].i; f.set(n, m > 0 && $0.count > m ? String($0.prefix(m)) : $0) } }

    // MARK: Choosing

    @ViewBuilder private var select: some View {
        let all = f.choices(d), now = all.first { $0[0].s == f.text[n] }, kind = f.kind(d)
        if kind == nil, all.count <= 9, !makes {
            Menu { Picker("", selection: value) { ForEach(all.indices, id: \.self) { Text(all[$0][1].s).tag(all[$0][0].s) } } } label: { chosen(now) }
        } else {
            Button { picking = true } label: { chosen(now) }.buttonStyle(Press()).sheet(isPresented: $picking) { Chooser(d: d, f: f, adds: makes) }
        }
    }
    /// A new customer can be added while filling in another form.
    private var makes: Bool { n == "customer_id" && f.form["k"].s == "form" && Model.shared.can("/customers") && !f.locked }

    private func chosen(_ now: J?) -> some View {
        HStack {
            Text(now?[1].text ?? say("Choose", "বেছে নিন")).font(face(.body)).foregroundStyle((now?[0].s ?? "").isEmpty ? .secondary : .primary).multilineTextAlignment(.leading)
            Spacer()
            Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(.tertiary)
        }.frame(minHeight: 30).contentShape(.rect)
    }

    // MARK: Days and hours, in the website's own spelling

    private static func maker(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = format
        return f
    }
    @ViewBuilder private func day(_ format: String, _ parts: DatePickerComponents) -> some View {
        let maker = Self.maker(format), now = maker.date(from: f.text[n] ?? "")
        HStack {
            if let now {
                DatePicker("", selection: Binding { now } set: { f.set(n, maker.string(from: $0)) }, displayedComponents: parts).labelsHidden()
                    .environment(\.locale, Locale(identifier: Words.bangla ? "bn_BD@numbers=beng" : "en_GB")).environment(\.calendar, Calendar(identifier: .gregorian))
                Spacer()
                if !d["r"].on { Button { f.set(n, "") } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }.buttonStyle(Press()).accessibilityLabel(say("Clear", "মুছুন")) }
            } else {
                Button(parts == .date ? say("Choose a date", "তারিখ বেছে নিন") : say("Choose a time", "সময় বেছে নিন")) { f.set(n, maker.string(from: .now)) }.font(face(.body)).foregroundStyle(Color.brand)
                Spacer()
            }
        }
    }

    private var month: some View {
        let calendar = Calendar(identifier: .gregorian), maker = Self.maker("yyyy-MM"), name = Self.maker("LLLL yyyy")
        name.locale = Locale(identifier: Words.bangla ? "bn_BD@numbers=beng" : "en_GB")
        var all = (-36...12).reversed().compactMap { calendar.date(byAdding: .month, value: $0, to: .now) }.map { (maker.string(from: $0), name.string(from: $0)) }
        let now = f.text[n] ?? ""
        if !now.isEmpty, !all.contains(where: { $0.0 == now }) { all.insert((now, now), at: 0) }
        return Menu { Picker("", selection: value) { Text("—").tag(""); ForEach(all, id: \.0) { Text($0.1).tag($0.0) } } } label: { chosen(J([now, all.first { $0.0 == now }?.1 ?? ""])) }
    }

    // MARK: Files

    private var file: some View {
        Menu {
            Button(say("Photo library", "ছবি থেকে"), systemImage: "photo") { photos = true }
            Button(say("Files", "ফাইল থেকে"), systemImage: "folder") { importing = true }
        } label: { HStack { Label(f.files[n]?.name ?? say("Choose a file", "ফাইল বেছে নিন"), systemImage: "paperclip").font(face(.body)); Spacer() }.frame(minHeight: 30) }
            .photosPicker(isPresented: $photos, selection: $photo, matching: .images)
            .onChange(of: photo) {
                guard let photo else { return }
                Task {
                    guard let raw = try? await photo.loadTransferable(type: Data.self), let small = await Self.shrink(raw) else { return }
                    f.files[n] = Site.File(field: n, name: "photo.jpg", type: "image/jpeg", data: small)
                    f.errors[n] = nil
                    f.changed = true
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .jpeg, .png, .commaSeparatedText, .spreadsheet, .data]) { result in
                guard let url = try? result.get(), url.startAccessingSecurityScopedResource() else { return }
                defer { url.stopAccessingSecurityScopedResource() }
                guard let data = try? Data(contentsOf: url) else { return }
                f.files[n] = Site.File(field: n, name: url.lastPathComponent, type: UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream", data: data)
                f.errors[n] = nil
                f.changed = true
            }
    }

    /// The website takes pictures up to 2 MB.
    private static func shrink(_ raw: Data) async -> Data? {
        await Task.detached {
            guard let image = UIImage(data: raw) else { return nil }
            let k = min(1, 2000 / max(image.size.width, image.size.height)), size = CGSize(width: image.size.width * k, height: image.size.height * k)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            for q in [0.85, 0.7, 0.5, 0.3] { if let d = small.jpegData(compressionQuality: q), d.count < 1_900_000 { return d } }
            return nil
        }.value
    }
}

/// A long list of choices with a search field on top.
struct Chooser: View {
    let d: J
    let f: Filled
    let adds: Bool
    @State private var words = ""
    @State private var making: J?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let own = f.kind(d) != nil, look = words.ascii.lowercased()
        let rows = f.choices(d).filter { look.isEmpty || own || ($0[1].s + " " + $0[2].s).ascii.lowercased().contains(look) }
        NavigationStack {
            List {
                if adds { Button { make() } label: { Label(say("New customer", "নতুন গ্রাহক"), systemImage: "plus").font(face(.body, .semibold)) }.foregroundStyle(Color.brand) }
                ForEach(rows.indices, id: \.self) { i in
                    Button { f.set(d["n"].s, rows[i][0].s); dismiss() } label: {
                        HStack { Text(rows[i][1].s).font(face(.body)).foregroundStyle(Color.primary); Spacer(); if rows[i][0].s == f.text[d["n"].s] { Image(systemName: "checkmark").foregroundStyle(Color.brand) } }
                    }
                }
            }
            .searchable(text: $words, placement: .navigationBarDrawer(displayMode: .always), prompt: say("Search", "খুঁজুন"))
            .navigationTitle(d["l"].s).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
            .task(id: words) {
                guard own else { return }
                if !words.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
                if !Task.isCancelled { await f.search(d, words) }
            }
            .sheet(item: Binding { making.map(Shown.init) } set: { making = $0?.form }) { FormView(form: $0.form, sheet: true, added: took) }
        }
    }

    private func make() {
        Task {
            guard let page = try? await Model.shared.load("/customers") else { return }
            let look = Desk("/customers")
            look.page = page
            making = look.forms.first { $0["to"].s == "/customers" }
        }
    }

    /// The new customer is found by comparing the choices before and after.
    private func took(_ page: Page) {
        Task {
            let to = f.form["to"].s, name = d["n"].s, before = Set(f.choices(d).map { $0[0].s })
            guard let fresh = try? await Model.shared.load(to) else { return }
            let look = Desk(to)
            look.page = fresh
            guard let field = look.forms.first(where: { $0["to"].s == to })?["fields"].list.first(where: { $0["n"].s == name }) else { return }
            f.options[name] = field["o"].list
            let new = field["o"].list.filter { !before.contains($0[0].s) }
            if new.count == 1 { f.set(name, new[0][0].s); dismiss() }
        }
    }
}

struct Shown: Identifiable { let form: J; var id: String { form["to"].s + form["id"].s } }

/// Search in the page; the other choices of the filter open as a sheet.
struct FilterView: View {
    let b: J
    @State private var words = ""
    @State private var more = false
    @Environment(Desk.self) private var desk

    var body: some View {
        if b["inline"].on { FormView(form: b, sheet: false) } else {
            let fields = b["fields"].list, main = fields.first { $0["ty"].s == "text" }
            let used = fields.filter { $0["n"].s != main?["n"].s && $0["n"].s != "per_page" && !$0["v"].s.isEmpty && $0["v"].s != $0["o"][0][0].s }.count
            let find = { (w: String) in if let main { desk.turn(FormView.address(b["to"].s, Filled(b).answer(nil).filter { $0.0 != main["n"].s } + (w.isEmpty ? [] : [(main["n"].s, w)]))) } }
            VStack(alignment: .leading, spacing: 10) {
                if let main {
                    HStack(spacing: 8) { HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField(main["ph"].text ?? main["l"].s, text: $words).font(face(.body)).submitLabel(.search).autocorrectionDisabled()
                            .onSubmit { find(words) }
                        if !words.isEmpty { Button { words = ""; if main["v"].has { find("") } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }.accessibilityLabel(say("Clear", "মুছুন")) }
                    }.padding(.horizontal, 13).frame(minHeight: 46).background(Color.fill, in: .rect(cornerRadius: 14, style: .continuous))
                        Button { find(words) } label: { Text(b["buttons"][0]["l"].text ?? say("Search", "খুঁজুন")).frame(minHeight: 46) }.buttonStyle(Pill())
                    }
                }
                if main == nil || fields.count > 1 {
                    Button { more = true } label: { HStack(spacing: 8) { Glyph(name: "sliders", size: 18); Text(say("Filter and sort", "ফিল্টার ও সাজানো")); if used > 0 { Text(used.formatted(.number.locale(Locale(identifier: Words.bangla ? "bn_BD@numbers=beng" : "en")))) } } }
                        .buttonStyle(Pill())
                }
            }
            .onAppear { words = main?["v"].s ?? "" }
            .sheet(isPresented: $more) { FormView(form: titled, sheet: true).environment(desk).presentationDetents([.medium, .large]) }
        }
    }
    private var titled: J { var a = b.raw as? [String: Any] ?? [:]; if !b["title"].has { a["title"] = say("Filter", "ফিল্টার") }; return J(a) }
}
