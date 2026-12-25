import SwiftUI
import UIKit

/// The whole app: Apple's floating glass bar on iPhone, a side menu on iPad and an open iPhone Duo.
struct RootView: View {
    @State private var model = Model.shared
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        Group {
            switch model.stage {
            case .starting: Starting()
            case .signIn: SignIn().transition(.opacity)
            case .web: WebScreen(path: "/", whole: true)
            case .open: if width == .compact { tabs } else { wide }
            }
        }
        .animation(.smooth(duration: 0.3), value: model.stage)
        .tint(.brand)
        .overlay(alignment: .top) { ToastView() }
        .task { await model.start(); go() }
        .onChange(of: model.stage) { go() }
    }

    private func go() {
        guard model.stage == .open, let path = model.wanted else { return }
        model.wanted = nil
        model.jump(path)
    }

    private var tabs: some View {
        TabView(selection: $model.place) {
            Tab(value: Place.home) { stack(.home) { PageScreen(path: model.home, root: true).id(model.home) } } label: { mark("Home", "হোম", "grid", "square.grid.2x2") }
            Tab(value: Place.work) { stack(.work) { PageScreen(path: "/work", root: true) } } label: { mark("Work", "কাজ", "sacks", "shippingbox") }
            Tab(value: Place.inbox) { stack(.inbox) { PageScreen(path: "/inbox", root: true) } } label: { mark("Inbox", "ইনবক্স", "bell", "bell") }.badge(waiting)
            Tab(value: Place.scan) { stack(.scan) { ScanScreen(live: model.place == .scan) } } label: { mark("Scan", "স্ক্যান", "scan", "barcode.viewfinder") }
            Tab(value: Place.menu) { stack(.menu) { MenuScreen() } } label: { mark("Menu", "মেনু", "list", "list.bullet") }
        }.tabBarMinimizeBehavior(.never) // the menu is always in reach
            .task(id: model.unread) { try? await Task.sleep(for: .milliseconds(50)); Self.green() }
    }

    /// The count of new messages is green, as on the website; Apple's is red unless each item is told otherwise.
    private static func green() {
        func look(_ view: UIView) {
            if let bar = view as? UITabBar { bar.items?.forEach { $0.badgeColor = .brand } } else { view.subviews.forEach(look) }
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { scene.windows.forEach(look) }
    }

    /// The website's own drawing with its name below.
    private func mark(_ english: String, _ bengali: String, _ drawing: String, _ symbol: String) -> some View {
        Label { Text(say(english, bengali)) } icon: { if let image = Glyphs.image(drawing) { Image(uiImage: image) } else { Image(systemName: symbol) } }
    }

    private var waiting: Text? {
        guard model.unread > 0 else { return nil }
        return Text(min(model.unread, 99).formatted(.number.locale(Locale(identifier: Words.bangla ? "bn_BD@numbers=beng" : "en"))) + (model.unread > 99 ? "+" : ""))
    }

    private var wide: some View {
        // The menu stands beside the page here; what was open on the narrow screen stays open.
        let place = model.place
        return NavigationSplitView {
            MenuScreen(side: true).navigationSplitViewColumnWidth(min: 290, ideal: 330, max: 380)
        } detail: {
            stack(place) {
                switch place {
                case .work: PageScreen(path: "/work", root: true)
                case .inbox: PageScreen(path: "/inbox", root: true)
                case .scan: ScanScreen(live: true)
                default: PageScreen(path: model.home, root: true).id(model.home)
                }
            }.id(place)
        }
    }

    private func stack(_ place: Place, @ViewBuilder _ root: () -> some View) -> some View {
        NavigationStack(path: Binding { model.ways[place] ?? [] } set: { model.ways[place] = $0 }) {
            root().navigationDestination(for: Route.self) { PageScreen(path: $0.path, title: $0.title).id($0.path) }
        }
    }
}

struct Starting: View {
    @State private var model = Model.shared
    var body: some View {
        VStack(spacing: 18) {
            Image("LaunchMark").accessibilityHidden(true)
            if let t = model.trouble {
                Text(t).font(face(.body)).multilineTextAlignment(.center).foregroundStyle(.secondary)
                Button(say("Try again", "আবার চেষ্টা করুন")) { model.trouble = nil; Task { await model.start() } }.buttonStyle(.glassProminent).font(face(.body, .semibold))
            } else { ProgressView() }
        }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.ground)
    }
}

/// A short message from the website, on glass below the island.
struct ToastView: View {
    @State private var model = Model.shared
    var body: some View {
        ZStack {
            if let t = model.toast {
                HStack(spacing: 10) {
                    Image(systemName: t.bad ? "exclamationmark.triangle.fill" : "checkmark.circle.fill").foregroundStyle(t.bad ? Color.bad : .good)
                    Text(t.text).font(face(.subheadline, .semibold)).lineLimit(4)
                }
                .padding(.horizontal, 18).padding(.vertical, 13).glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
                .padding(.horizontal, 16).padding(.top, 6).onTapGesture { model.toast = nil }
                .transition(.move(edge: .top).combined(with: .opacity)).id(t.id)
                .task {
                    UIAccessibility.post(notification: .announcement, argument: t.text)
                    try? await Task.sleep(for: .seconds(t.bad ? 6 : 3))
                    if !Task.isCancelled, model.toast?.id == t.id { model.toast = nil }
                }
            }
        }.animation(.snappy(duration: 0.35), value: model.toast)
    }
}

extension View {
    /// The page fades away below the status bar and the floating glass, so that its words never run through them.
    func edgesFaded(_ on: Bool = true) -> some View {
        overlay(alignment: .top) {
            if on { Color.clear.frame(height: 10).background(LinearGradient(stops: [.init(color: .ground, location: 0.45), .init(color: .ground.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom), ignoresSafeAreaEdges: .top).allowsHitTesting(false).accessibilityHidden(true) }
        }
        .overlay(alignment: .bottom) {
            if on { Color.clear.frame(height: 10).background(LinearGradient(colors: [.ground.opacity(0), .ground.opacity(0.85)], startPoint: .top, endPoint: .bottom), ignoresSafeAreaEdges: .bottom).allowsHitTesting(false).accessibilityHidden(true) }
        }
    }
}

// MARK: One page

struct PageScreen: View {
    let path: String
    var title = ""
    var root = false
    @State private var desk: Desk
    @State private var trouble: String?
    @State private var slow = false
    @State private var asked = false
    @State private var spot = ScrollPosition(edge: .top)
    @State private var model = Model.shared
    @Environment(\.dismiss) private var dismiss

    init(path: String, title: String = "", root: Bool = false) {
        self.path = path
        self.title = title
        self.root = root
        _desk = State(wrappedValue: Desk(Model.key(path)))
    }

    var body: some View {
        Group {
            if let page = desk.page, page.web != nil { WebScreen(path: desk.path, print: page.web == "print") } else { content }
        }
        .background(Color.ground)
        .navigationTitle(desk.page?.title ?? title).navigationBarTitleDisplayMode(.inline)
        .toolbar { Bars(root: root) }
        .environment(desk)
        .task(id: "\(desk.path) \(model.news)") { await load() }
        .sheet(item: Binding { desk.form.map(Shown.init) } set: { desk.form = $0?.form }) { FormView(form: $0.form, sheet: true).environment(desk) }
        .sheet(isPresented: $desk.scanning) { ScanSheet(target: Self.plain(desk.path), fill: nil) }
        .sheet(item: Binding { desk.pocket.map(Pocket.init) } set: { desk.pocket = $0?.id }) { PocketSheet(id: $0.id).environment(desk).presentationDetents([.medium, .large]) }
        .alert(desk.asking?["c"].s ?? "", isPresented: Binding { desk.asking != nil } set: { if !$0 { desk.asking = nil } }, presenting: desk.asking) { a in
            Button(a["l"].s) { desk.press(a, sure: true) }
            Button(say("Cancel", "বাতিল"), role: .cancel) {}
        }
        .onAppear {
            // The last copy is there with the first picture, so a page never opens empty when it was seen before.
            if desk.page == nil, let page = model.ready(desk.path) { desk.show(page) }
            desk.turn = { to in
                desk.path = Model.key(to)
                if let page = model.ready(to) { desk.show(page) }
                desk.top += 1
            }
            desk.land = land
        }
    }

    private var content: some View {
        ScrollView {
            if desk.page != nil {
                LazyVStack(alignment: .leading, spacing: 0) { ForEach(desk.pieces) { PieceView(p: $0) } }
                    .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 20).frame(maxWidth: 900).frame(maxWidth: .infinity)
                    .opacity(slow ? 0.45 : 1)
            } else if let trouble {
                ContentUnavailableView {
                    Label { Text(say("Could not open", "খোলা যায়নি")).font(face(.title3, .bold)) } icon: { Image(systemName: "wifi.exclamationmark") }
                } description: { Text(trouble).font(face(.body)) } actions: {
                    Button(say("Try again", "আবার চেষ্টা করুন")) { Task { await load() } }.buttonStyle(.glassProminent).font(face(.body, .semibold))
                }.padding(.top, 80)
            } else if slow { ProgressView().controlSize(.large).padding(.top, 140).frame(maxWidth: .infinity) }
        }
        .edgesFaded().scrollPosition($spot).scrollDismissesKeyboard(.interactively)
        .refreshable { await load() }
        .overlay(alignment: .top) { if slow, desk.page != nil { ProgressView().padding(12).glassEffect(in: .circle).padding(.top, 8).transition(.opacity) } }
        .animation(.smooth(duration: 0.2), value: slow)
        .onChange(of: desk.top) { withAnimation(.snappy(duration: 0.3)) { spot.scrollTo(edge: .top) } }
    }

    private func load() async {
        let path = desk.path
        trouble = nil
        if desk.page == nil, let page = await model.kept(path), !Task.isCancelled { desk.show(page) }
        let fresh = model.ready(path) != nil
        // A quick answer shows no waiting sign at all.
        let wait = Task { try? await Task.sleep(for: .milliseconds(fresh ? 1500 : 250)); if !Task.isCancelled { slow = true } }
        defer { wait.cancel(); if desk.path == path { slow = false } }
        do {
            let page = try await model.load(path)
            guard desk.path == path, !Task.isCancelled else { return }
            desk.show(page)
            jump()
        } catch is CancellationError {} catch Trouble.signIn {} catch {
            guard desk.path == path, !Task.isCancelled else { return }
            if desk.page == nil { trouble = Model.words(error) } else if !fresh { model.toast = .init(text: Model.words(error), bad: true) }
        }
    }

    /// A link such as /gate#form-gate opens that form at once.
    private func jump() {
        guard !asked else { return }
        asked = true
        let parts = path.split(separator: "#", maxSplits: 1)
        guard parts.count == 2, let form = desk.forms.first(where: { $0["id"].s == String(parts[1]) }), !form["inline"].on else { return }
        if let u = form["launch"].text { model.open(u) } else { desk.form = form }
    }

    private static func plain(_ path: String) -> String { path.components(separatedBy: "?").first ?? path }

    private func land(_ page: Page, _ inPlace: Bool) {
        let to = Model.key(page.path)
        if Self.plain(to) == Self.plain(desk.path), page.web == nil {
            desk.path = to
            desk.show(page)
            desk.top += 1
            return
        }
        let route = Route(path: to, title: page.title)
        if inPlace, page.web == nil, !root, var way = model.ways[model.place], !way.isEmpty {
            way[way.count - 1] = route
            model.ways[model.place] = way
        } else { model.ways[model.place, default: []].append(route) }
    }
}

private struct Pocket: Identifiable { let id: String }

/// The pieces of glass above a page: unit and season on one side; scan, light or dark, and the account on the other.
struct Bars: ToolbarContent {
    var root = true
    @State private var model = Model.shared
    @State private var scanning = false
    @State private var settings = false
    @AppStorage("theme") private var theme = "system"
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var width

    var body: some ToolbarContent {
        ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
        ToolbarItem(placement: .topBarLeading) { season } // beside the back button, where there is one
        ToolbarItem(placement: .topBarTrailing) { menuButtons }
    }

    private var season: some View {
        Menu {
            let shell = model.shell
            if shell["units"].list.count > 1 { Section(say("Cold storage", "হিমাগার")) { choices(shell["units"].list, "unit_id") } }
            Section(say("Season", "মৌসুম")) { choices(shell["seasons"].list, "season_id") }
        } label: {
            HStack(spacing: 7) {
                Text(model.unit).font(.footnote.weight(.bold)).foregroundStyle(Color.brand).padding(.horizontal, 8).padding(.vertical, 4).background(Color.fill, in: .capsule)
                if room > 30 { Text(model.season).font(face(.subheadline)).foregroundStyle(Color.primary).lineLimit(1).truncationMode(.tail).frame(maxWidth: room, alignment: .leading) }
                Circle().fill(Color.brand).frame(width: 8, height: 8)
            }.padding(.horizontal, 3)
        }.accessibilityLabel(say("Cold storage and season", "হিমাগার ও মৌসুম") + ": \(model.unit), \(model.season)")
    }

    /// What the season's name may take, so that the pieces beside it never have to fold away.
    private var room: CGFloat {
        guard width == .compact else { return 260 }
        let all = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first?.bounds.width ?? 390
        return min(root ? 150 : 90, all - (root ? 278 : 330))
    }

    private func choices(_ all: [J], _ field: String) -> some View {
        ForEach(all.indices, id: \.self) { i in
            let c = all[i]
            Button { if !c["on"].on { Task { await model.choose(field, c["id"].i) } } } label: {
                Text(c["title"].s)
                Text(c["detail"].s)
                if c["on"].on { Image(systemName: "checkmark") }
            }
        }
    }

    /// One piece of glass, as Apple groups its own buttons.
    private var menuButtons: some View {
        HStack(spacing: 13) {
            Button { scanning = true } label: { Image(systemName: "barcode.viewfinder") }.accessibilityLabel(say("Scan", "স্ক্যান"))
            Button { theme = scheme == .dark ? "light" : "dark" } label: { Image(systemName: scheme == .dark ? "sun.max.fill" : "moon.fill").contentTransition(.symbolEffect(.replace)) }.accessibilityLabel(say("Light or dark", "আলো বা অন্ধকার"))
            Menu { account } label: { Image(systemName: "person.crop.circle.fill") }.accessibilityLabel(say("Account", "অ্যাকাউন্ট"))
        }
        .font(.body).foregroundStyle(Color.primary).padding(.horizontal, 4)
        .sheet(isPresented: $scanning) { ScanSheet(target: "/", fill: nil) }
        .sheet(isPresented: $settings) { SettingsView().presentationDetents([.medium, .large]).presentationDragIndicator(.visible) }
    }

    @ViewBuilder private var account: some View {
        Section(model.shell["name"].s) {
            Button(say("Live Activity and alerts", "লাইভ অ্যাক্টিভিটি ও সতর্কবার্তা"), systemImage: "bell.badge") { settings = true }
            Picker(selection: $theme) {
                Text(say("Same as iPhone", "আইফোনের মতো")).tag("system")
                Text(say("Light", "আলো")).tag("light")
                Text(say("Dark", "অন্ধকার")).tag("dark")
            } label: { Label(say("Appearance", "রং"), systemImage: "circle.lefthalf.filled") }.pickerStyle(.menu)
            Button(Words.bangla ? "English" : "বাংলা", systemImage: "globe") { Task { await model.language(Words.bangla ? "en" : "bn") } }
        }
        Section { Button(say("Sign out", "বের হন"), systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { Task { await model.signOut() } } }
    }
}

// MARK: The menu

/// Everything the website's menu holds, in the same order, with a search that finds Bangla and English words.
struct MenuScreen: View {
    var side = false
    @State private var model = Model.shared
    @State private var words = ""
    @AppStorage("menu.open") private var opened = ""

    var body: some View {
        let look = words.trimmingCharacters(in: .whitespaces).lowercased()
        ScrollView {
            LazyVStack(spacing: 12) { if look.isEmpty { groups } else { hits(look) } }.padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .edgesFaded(!side).background(Color.ground).scrollDismissesKeyboard(.immediately)
        .searchable(text: $words, placement: side ? .sidebar : .navigationBarDrawer(displayMode: .always), prompt: say("Find anything in the menu", "মেনুতে যা দরকার খুঁজুন"))
        .navigationTitle(say("Menu", "মেনু")).navigationBarTitleDisplayMode(side ? .inline : .large)
        .toolbar { if !side { Bars() } }
    }

    private var groups: some View {
        let all = model.shell["groups"].list
        return ForEach(all.indices, id: \.self) { g in
            let group = all[g], id = group["id"].s, open = opened.split(separator: "|").contains(Substring(id)), items = group["items"].list
            VStack(spacing: 0) {
                Button { withAnimation(.snappy(duration: 0.28)) { toggle(id) } } label: {
                    HStack(spacing: 12) {
                        Tile(icon: group["icon"].s, color: .area(group["area"].s))
                        Text(group["title"].s).font(face(.body, .semibold)).multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).rotationEffect(.degrees(open ? 180 : 0))
                    }.padding(.horizontal, 14).frame(minHeight: 56)
                }.buttonStyle(Press()).accessibilityHint(open ? say("Closes", "বন্ধ হবে") : say("Opens", "খুলবে"))
                if open { ForEach(items.indices, id: \.self) { row(items[$0], group["area"].s, line: true) }.transition(.opacity) }
            }.background(Color.card, in: .rect(cornerRadius: 24, style: .continuous)).clipShape(.rect(cornerRadius: 24, style: .continuous))
        }
    }

    private func toggle(_ id: String) {
        var all = opened.split(separator: "|").map(String.init)
        if let i = all.firstIndex(of: id) { all.remove(at: i) } else { all.append(id) }
        opened = all.joined(separator: "|")
    }

    @ViewBuilder private func hits(_ look: String) -> some View {
        let found = model.shell["groups"].list.flatMap { g in g["items"].list.filter { ($0["title"].s + " " + $0["find"].s).lowercased().contains(look) }.map { ($0, g["area"].s) } }
        if found.isEmpty { ContentUnavailableView.search(text: words) } else {
            VStack(spacing: 0) { ForEach(found.indices, id: \.self) { row(found[$0].0, found[$0].1, line: $0 > 0) } }.background(Color.card, in: .rect(cornerRadius: 24, style: .continuous))
        }
    }

    private func row(_ item: J, _ area: String, line: Bool) -> some View {
        Button {
            if side { model.jump(item["path"].s) } else { model.open(item["path"].s, title: item["title"].s) }
        } label: {
            HStack(spacing: 12) {
                Glyph(name: item["icon"].s).foregroundStyle(Color.area(area)).frame(width: 34)
                Text(item["title"].s).font(face(.body)).multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }.padding(.horizontal, 14).frame(minHeight: 50)
                .overlay(alignment: .top) { if line { Color.line.frame(height: 0.5).padding(.leading, 60) } }
        }.buttonStyle(Press())
    }
}

// MARK: Sign-in

struct SignIn: View {
    @State private var model = Model.shared
    @State private var name = ""
    @State private var password = ""
    @State private var stay = true
    @State private var busy = false
    @FocusState private var at: Field?
    private enum Field { case name, password }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image("LaunchMark").padding(.top, 60).accessibilityHidden(true)
                Text(say("RBCS Cold Storage", "RBCS হিমাগার")).font(face(.title1, .bold))
                VStack(spacing: 0) {
                    TextField(say("Username", "ব্যবহারকারীর নাম"), text: $name).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($at, equals: .name).submitLabel(.next).onSubmit { at = .password }.padding(16)
                    Color.line.frame(height: 0.5).padding(.leading, 16)
                    SecureField(say("Password", "পাসওয়ার্ড"), text: $password).textContentType(.password).focused($at, equals: .password).submitLabel(.go).onSubmit(go).padding(16)
                }.font(face(.body)).background(Color.card, in: .rect(cornerRadius: 26, style: .continuous))
                Toggle(say("Keep me signed in for 30 days", "৩০ দিন প্রবেশ চালু রাখুন"), isOn: $stay).font(face(.body)).tint(.brand).padding(.horizontal, 16).padding(.vertical, 11).background(Color.card, in: .rect(cornerRadius: 26, style: .continuous))
                if let e = model.signInError { Text(e).font(face(.subheadline, .semibold)).foregroundStyle(Color.bad).multilineTextAlignment(.center) }
                Button(action: go) {
                    ZStack { Text(say("Sign in", "প্রবেশ করুন")).opacity(busy ? 0 : 1); if busy { ProgressView().tint(.onBrand) } }.font(face(.body, .semibold)).frame(maxWidth: .infinity, minHeight: 38)
                }.buttonStyle(.glassProminent).buttonBorderShape(.capsule).disabled(busy || name.isEmpty || password.isEmpty)
            }.padding(.horizontal, 20).frame(maxWidth: 460).frame(maxWidth: .infinity)
        }.background(Color.ground).scrollDismissesKeyboard(.interactively)
    }

    private func go() {
        guard !busy, !name.isEmpty, !password.isEmpty else { return }
        busy = true
        Task {
            await model.signIn(name.ascii, password, stay: stay)
            password = ""
            busy = false
        }
    }
}
