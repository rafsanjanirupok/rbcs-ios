import SwiftUI
import UIKit

struct Route: Hashable {
    var path: String
    var title = ""
    let id = UUID()
    static func == (a: Route, b: Route) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

enum Place: String, Hashable, CaseIterable { case home, work, inbox, scan, menu }

/// What the whole app knows: who is signed in, the menu, and the last copy of every screen, so a tap shows it at once.
@MainActor @Observable final class Model {
    static let shared = Model()

    enum Stage { case starting, signIn, open, web }
    private(set) var stage = Stage.starting
    private(set) var shell = J(nil)
    private(set) var csrf = ""
    private(set) var scope = ""
    private(set) var unread = 0
    private(set) var signInError: String?
    var trouble: String?
    var place = Place.home
    var ways: [Place: [Route]] = [:]
    /// Counts up when the website says something changed.
    private(set) var news = 0
    var toast: Toast?
    struct Toast: Equatable { let id = UUID(); let text: String; let bad: Bool }

    @ObservationIgnored private var pages: [String: Page] = [:]
    @ObservationIgnored private var asked: [String: Task<Page, Error>] = [:]
    @ObservationIgnored private var fetching: Task<Void, Never>?
    @ObservationIgnored var wanted: String?

    var home: String { shell["home"].text ?? "/dashboard" }
    var unit: String { shell["unit"]["code"].s }
    var season: String { shell["season"]["title"].s }

    // MARK: Start

    func start() async {
        if Site.cookies.isEmpty { await Site.shared.fromWeb() } // signed in with the first version of the app
        if let kept = await Kept.read("shell"), let j = await Site.read(kept) { shell = j; Glyphs.learn(j["icons"]) }
        if shell.has, let kept = await Kept.read(home), let j = await Site.read(kept) {
            pages[home] = Page(j)
            stage = .open
        }
        do {
            #if DEBUG
            Demo.tell("asking")
            #endif
            _ = try await load("/")
            #if DEBUG
            Demo.tell("answered")
            #endif
            stage = .open
            ready()
        } catch {
            if case Trouble.old = error { stage = .web } else if stage != .open { fail(error) }
        }
    }

    private func fail(_ error: Error) {
        if case Trouble.signIn = error { return } // take() has shown the sign-in screen
        trouble = Self.words(error)
    }

    static func words(_ error: Error) -> String {
        switch error {
        case Trouble.said(let text): text
        case Trouble.old: say("The website has not been updated for this app yet.", "ওয়েবসাইটে অ্যাপের হালনাগাদ এখনও বসানো হয়নি।")
        default: say("No connection. Check the internet and try again.", "সংযোগ নেই। ইন্টারনেট দেখে আবার চেষ্টা করুন।")
        }
    }

    /// The screens most often opened are fetched one after another while nothing else is asked.
    private func ready() {
        guard fetching == nil else { return }
        fetching = Task(priority: .utility) {
            defer { fetching = nil }
            for path in ["/work", "/gate", "/customers", "/lots", "/inward", "/outward", "/invoices", "/payments", "/storage"] where can(path) {
                guard !Task.isCancelled else { return }
                if pages[path] == nil { _ = try? await load(path) }
            }
        }
    }

    func can(_ path: String) -> Bool { shell["groups"].list.contains { $0["items"].list.contains { $0["path"].s == path } } }
    func title(_ path: String) -> String { for g in shell["groups"].list { for i in g["items"].list where i["path"].s == path { return i["title"].s } }; return "" }

    // MARK: Screens

    static func key(_ path: String) -> String { path.components(separatedBy: "#").first ?? path }
    func ready(_ path: String) -> Page? { pages[Self.key(path)] }

    /// The last copy, from the phone's own storage if the app was closed since.
    func kept(_ path: String) async -> Page? {
        if let page = ready(path) { return page }
        guard let data = await Kept.read(Self.key(path)), let j = await Site.read(data) else { return nil }
        let page = Page(j)
        if pages[Self.key(path)] == nil { pages[Self.key(path)] = page }
        return page
    }

    @discardableResult func load(_ path: String) async throws -> Page {
        let key = Self.key(path)
        if let running = asked[key] { return try await running.value }
        let task = Task { () throws -> Page in
            defer { asked[key] = nil }
            do {
                let (page, data) = try await Site.shared.page(key)
                take(page, data, asked: key)
                return page
            } catch { try refuse(error) }
        }
        asked[key] = task
        return try await task.value
    }

    func send(_ path: String, _ fields: [(String, String)], files: [Site.File] = []) async throws -> Page {
        do {
            let (page, data) = try await Site.shared.page(path, post: fields, files: files)
            take(page, data, asked: nil)
            return page
        } catch { try refuse(error) }
    }

    private func refuse(_ error: Error) throws -> Never {
        if case Trouble.signIn(let j) = error { signedOut(j) }
        throw error
    }

    private func take(_ page: Page, _ data: Data, asked: String?) {
        let j = page.all
        Words.bangla = j["lang"].s != "en"
        csrf = j["csrf"].text ?? csrf
        unread = j["unread"].i
        if j["shell"].has {
            let before = (unit, shell["season"]["id"].i)
            shell = j["shell"]
            Site.shared.shellHash = j["shellHash"].s
            Glyphs.learn(shell["icons"])
            if let kept = try? JSONSerialization.data(withJSONObject: shell.raw as Any) { Kept.write("shell", kept) }
            if before.1 != 0, before != (unit, shell["season"]["id"].i) { pages = [:]; Kept.clear(but: "shell") }
        }
        // A message is said once, never again from the copy.
        for f in page.flash { toast = Toast(text: f["x"].s, bad: f["tone"].s == "error") }
        if let asked { pages[asked] = page; Kept.write(asked, data) }
        let own = Self.key(page.path)
        if own != asked { pages[own] = page; Kept.write(own, data) }
        if let scope = j["scope"].text { self.scope = scope; Watch.shared.signedIn(scope: scope, unit: unit, can: can) }
        if stage == .signIn { stage = .open; ready() }
    }

    func changed() { news += 1 }

    // MARK: Going places

    func open(_ path: String, title: String = "") {
        guard stage == .open else { wanted = path; return }
        let route = Route(path: path, title: title.isEmpty ? self.title(Self.key(path)) : title)
        if place == .scan { place = .home }
        ways[place, default: []].append(route)
    }

    /// From an alert or the Live Activity.
    func jump(_ path: String) {
        guard stage == .open else { wanted = path; return }
        place = .home
        ways[.home] = Self.key(path) == home ? [] : [Route(path: path, title: title(path))]
    }

    // MARK: Person

    func signIn(_ name: String, _ password: String, stay: Bool) async {
        signInError = nil
        var fields = [("_csrf", csrf), ("username", name), ("password", password)]
        if stay { fields.append(("remember_me", "1")) }
        do {
            _ = try await send("/login", fields)
            ways = [:]
            place = .home
            stage = .open
            ready()
        } catch Trouble.signIn(let j) { signInError = j["error"].text ?? say("Try again.", "আবার চেষ্টা করুন।") } catch { signInError = Self.words(error) }
    }

    func signOut() async {
        _ = try? await Site.shared.page("/logout", post: [("_csrf", csrf)])
        await Site.shared.forget()
        signedOut(J(nil))
        do { _ = try await load("/login") } catch {}
    }

    private func signedOut(_ j: J) {
        if let token = j["csrf"].text { csrf = token }
        if j["lang"].has { Words.bangla = j["lang"].s != "en" }
        fetching?.cancel()
        pages = [:]
        ways = [:]
        shell = J(nil)
        Site.shared.shellHash = ""
        Kept.clear()
        unread = 0
        trouble = nil
        stage = .signIn
        Watch.shared.signedOut()
    }

    func choose(_ field: String, _ id: Int) async { await turn("/context", [(field, String(id)), ("return_to", home)]) }
    func language(_ id: String) async { await turn("/language", [("language", id), ("return_to", home)]) }

    private func turn(_ path: String, _ fields: [(String, String)]) async {
        fetching?.cancel()
        do {
            var all = [("_csrf", csrf)] + fields
            if path == "/context" { // both choices are always named
                if !fields.contains(where: { $0.0 == "unit_id" }) { all.append(("unit_id", String(shell["unit"]["id"].i))) }
            }
            Site.shared.shellHash = ""
            pages = [:]
            _ = try await send(path, all)
            ways = [:]
            place = .home
            news += 1
        } catch { toast = Toast(text: Self.words(error), bad: true) }
    }
}

/// The last copy of each screen, locked with the phone and erased at sign-out.
enum Kept {
    private static let folder: URL = {
        let f = URL.cachesDirectory.appending(path: "screens", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        return f
    }()
    private static let queue = DispatchQueue(label: "rbcs.kept", qos: .utility)
    private static func file(_ name: String) -> URL {
        var h: UInt64 = 14695981039346656037
        for b in name.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return folder.appending(path: String(h, radix: 36) + ".json")
    }
    static func read(_ name: String) async -> Data? { await withCheckedContinuation { c in queue.async { c.resume(returning: try? Data(contentsOf: file(name))) } } }
    static func write(_ name: String, _ data: Data) { queue.async { try? data.write(to: file(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) } }
    static func clear(but name: String? = nil) {
        queue.async {
            for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where name.map({ f.lastPathComponent != file($0).lastPathComponent }) ?? true { try? FileManager.default.removeItem(at: f) }
        }
    }
}
