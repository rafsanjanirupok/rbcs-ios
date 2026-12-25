import ActivityKit
import UIKit
import UserNotifications
import WebKit

/// Reads the truck yard and today's sacks with the signed-in person's own session, and shows them in the Live Activity
/// and in alerts. It only ever reads, and it asks the way the website's own live update does: that never keeps a
/// session alive that would have ended, and it stops when the person, unit or season changes.
@MainActor final class Watch {
    enum Kind: String { case both, trucks, sacks }
    static let shared = Watch()
    #if DEBUG
    private static let site = Demo.on ? Demo.site : "https://\(WebController.host)"
    #else
    private static let site = "https://\(WebController.host)"
    #endif

    private let store = UserDefaults.standard
    private var working: Task<Bool, Never>?
    private var loop: Task<Void, Never>?
    private var revision: String?
    private var warned = Date.distantPast
    /// Tells the open page that something changed, so it renews at once too.
    var changed: () -> Void = {}
    private var askedForAlerts = false
    private(set) var problem: String?

    private var scope: String? { get { store.string(forKey: "scope") } set { store.set(newValue, forKey: "scope") } }
    private var unit: String { store.string(forKey: "unit") ?? "" }
    /// The page with the truck yard this person may open, if any.
    var yardPage: String? { store.string(forKey: "yardPage") }
    private var sacksPage: Bool { store.bool(forKey: "sacksPage") }
    private var live: Bool { store.object(forKey: "live.on") as? Bool ?? true }
    private var alerts: Bool { store.object(forKey: "alerts.on") as? Bool ?? true }
    /// Checks every two seconds with the app closed too.
    var instant: Bool { (live || alerts) && scope != nil && store.object(forKey: "instant.on") as? Bool ?? true }
    private var kind: Kind { store.string(forKey: "live.kind").flatMap(Kind.init) ?? .both }

    private let session = URLSession(configuration: {
        let set = URLSessionConfiguration.ephemeral
        set.httpShouldSetCookies = false
        set.httpCookieAcceptPolicy = .never
        set.timeoutIntervalForRequest = 12
        return set
    }(), delegate: StayHere(), delegateQueue: nil)

    // MARK: From the page

    func signedIn(_ page: Page, _ menus: Page.Menus) {
        guard let next = menus.scope else { return }
        store.set(menus.unit, forKey: "unit")
        store.set(["/gate", "/storekeeper"].first(where: menus.has), forKey: "yardPage")
        store.set(menus.has("/dashboard"), forKey: "sacksPage")
        guard next != scope else { return }
        scope = next
        revision = nil
        store.removeObject(forKey: "seen") // another unit or person: their trucks are not "new"
        Task {
            await askOnce()
            await refresh()
        }
    }

    /// The sign-in page is showing: nothing of the business stays on the Lock Screen.
    func signedOut() {
        guard scope != nil || !Activity<YardAttributes>.activities.isEmpty else { return }
        forget()
        for key in ["seen", "yardPage", "sacksPage", "unit"] { store.removeObject(forKey: key) }
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        Task { await end() }
    }

    private func forget() {
        scope = nil
        revision = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["stopped"])
    }

    // MARK: Watching

    /// Asks the website's small "has anything changed?" page every two seconds, and reads the numbers only when it has.
    func start() {
        guard loop == nil else { return }
        loop = Task {
            var failures = 0
            while !Task.isCancelled {
                Awake.shared.hold()
                failures = await check() ? 0 : failures + 1
                // Two seconds; four while the website or the internet is away.
                try? await Task.sleep(for: .seconds(failures == 0 ? 2 : 4))
            }
        }
    }

    private func check() async -> Bool {
        guard live || alerts, let asked = scope else { return true }
        var address = URLComponents(string: "\(Self.site)/live-status")!
        address.queryItems = [URLQueryItem(name: "scope", value: asked)]
        guard let (data, code) = await ask(address.url!, asked) else {
            #if DEBUG
            Demo.tell("miss")
            #endif
            return false
        }
        guard scope == asked else { return true }
        if code == 401 || code == 409 {
            // On the screen the page itself says so and the menus follow it.
            if UIApplication.shared.applicationState == .background { await lapsed() }
            return true
        }
        guard code == 200, let now = (try? JSONDecoder().decode([String: String].self, from: data))?["revision"] else { return false }
        if now != revision {
            guard await refresh() else { return false }
            revision = now
            if UIApplication.shared.applicationState == .active { changed() }
        }
        guardAlive()
        return true
    }

    /// An alert that waits ten minutes ahead and is pushed on while the checks go well. It is only ever heard when they
    /// have stopped: the app was swiped away, the phone restarted, or the internet is gone.
    private func guardAlive() {
        guard instant, alerts, yardPage != nil else { return UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["stopped"]) }
        guard Date.now.timeIntervalSince(warned) > 60 else { return }
        warned = .now
        Task {
            await notify("stopped", say("RBCS is not checking", "RBCS খোঁজ নিতে পারছে না"),
                         say("No truck alerts for 10 minutes. Check the internet and open the app.", "১০ মিনিট ধরে ট্রাকের খবর আসছে না। ইন্টারনেট দেখুন ও অ্যাপটি খুলুন।"), after: 600)
        }
    }

    /// The website ended the session, or this person's rights changed, while the app was away.
    private func lapsed() async {
        let trucks = alerts && yardPage != nil
        forget()
        await end()
        guard trucks else { return }
        await notify("lapsed", say("Truck alerts have stopped", "ট্রাকের সতর্কবার্তা বন্ধ হয়েছে"),
                     say("Open RBCS and sign in. Tick the box that keeps you signed in for 30 days.", "অ্যাপ খুলে প্রবেশ করুন। ৩০ দিন প্রবেশ চালু রাখার ঘরে টিক দিন।"))
    }

    // MARK: Reading

    /// One reading at a time; whoever asks meanwhile waits for the same one, then the newest settings are read again.
    @discardableResult func refresh() async -> Bool {
        let before = working
        let next = Task { _ = await before?.value; return await self.read() }
        working = next
        return await next.value
    }

    /// False when the numbers could not be read.
    private func read() async -> Bool {
        problem = nil
        guard let asked = scope, live || alerts else {
            await end()
            return true
        }
        let wantsYard = live && kind != .sacks, wantsSacks = live && kind != .trucks
        var yard: Reader.Yard?, sacks: Reader.Sacks?
        // Both pages at the same time.
        let yardFrom = wantsYard || alerts ? yardPage : nil, sacksFrom = wantsSacks && sacksPage ? "/dashboard" : nil
        async let yardText = load(yardFrom, asked)
        async let sacksText = load(sacksFrom, asked)
        yard = await Self.parse(yardText, Reader.yard)
        guard scope == asked, !Task.isCancelled else { return false }
        if let yard { await tell(yard) } // before anything else: seconds count
        sacks = await Self.parse(sacksText, Reader.sacks)
        guard scope == asked, !Task.isCancelled else { return false }
        guard live else {
            await end()
            return yard != nil || yardPage == nil
        }
        let shownYard = wantsYard ? yard : nil
        guard shownYard != nil || sacks != nil else {
            let none = (!wantsYard || yardPage == nil) && (!wantsSacks || !sacksPage)
            problem = none ? say("Your RBCS account may not open these numbers.", "আপনার অ্যাকাউন্টে এই হিসাব দেখার অনুমতি নেই।")
                : say("The numbers could not be read. Check the internet, or open the app and sign in.", "হিসাব পড়া যায়নি। ইন্টারনেট দেখুন, অথবা অ্যাপ খুলে প্রবেশ করুন।")
            if none { await end() }
            return none
        }
        let truck = shownYard?.trucks.first
        await show(YardAttributes.ContentState(
            yard: shownYard.map { YardAttributes.Counts(inside: $0.inside, waiting: $0.waiting, working: $0.working, ready: $0.ready) }, sacks: sacks,
            plate: truck.map { String($0.plate.prefix(24)) }, state: truck.map { String($0.state.prefix(40)) }, since: truck?.arrived,
            updated: .now, bangla: Words.bangla, unit: String(unit.prefix(16))))
        return (yard != nil || !(wantsYard || alerts) || yardPage == nil) && (sacks != nil || !wantsSacks || !sacksPage)
    }

    /// A page is long: it is read beside the thread that draws, so scrolling never catches on it.
    private static func parse<T: Sendable>(_ html: String?, _ read: @escaping @Sendable (String) -> T?) async -> T? {
        guard let html else { return nil }
        return await Task.detached(priority: .userInitiated) { read(html) }.value
    }

    private func load(_ path: String?, _ scope: String) async -> String? {
        guard let path, let (data, code) = await ask(URL(string: "\(Self.site)\(path)")!, scope), code == 200 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    private func ask(_ url: URL, _ scope: String) async -> (Data, Int)? {
        let now = Date.now
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies().filter {
            $0.domain.trimmingCharacters(in: ["."]) == WebController.host && ($0.expiresDate.map { $0 > now } ?? true)
        }
        #if !DEBUG
        guard !cookies.isEmpty else { return nil }
        #endif
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        HTTPCookie.requestHeaderFields(with: cookies).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.setValue("1", forHTTPHeaderField: "X-Coldstorage-Live")
        request.setValue(scope, forHTTPHeaderField: "X-Live-Scope")
        // The small question must be answered soon, or it is asked again.
        if url.path == "/live-status" { request.timeoutInterval = 6 }
        guard let (data, response) = try? await session.data(for: request), let code = (response as? HTTPURLResponse)?.statusCode else { return nil }
        return (data, code)
    }

    // MARK: The Live Activity

    private func show(_ state: YardAttributes.ContentState) async {
        // Past this moment the numbers are marked as old.
        let content = ActivityContent(state: state, staleDate: .now + (instant ? 3 : 30) * 60)
        var running = Activity<YardAttributes>.activities
        // iPhone takes a Live Activity away after eight hours, so opening the app starts a fresh one.
        let begun = store.object(forKey: "live.begun") as? Date ?? .distantPast
        if UIApplication.shared.applicationState == .active, Date.now.timeIntervalSince(begun) > 3600, ActivityAuthorizationInfo().areActivitiesEnabled, !running.isEmpty {
            await end()
            running = []
        }
        if let first = running.first(where: { $0.activityState == .active || $0.activityState == .stale }) {
            await first.update(content)
            for extra in running where extra.id != first.id { await extra.end(nil, dismissalPolicy: .immediate) }
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            problem = say("Live Activities are off for RBCS in the iPhone's Settings.", "আইফোনের সেটিংসে RBCS-এর লাইভ অ্যাক্টিভিটি বন্ধ আছে।")
            return
        }
        // iOS lets an app start one only while it is on the screen.
        guard UIApplication.shared.applicationState == .active else { return }
        do {
            _ = try Activity.request(attributes: YardAttributes(), content: content)
            store.set(Date.now, forKey: "live.begun")
        } catch { problem = error.localizedDescription }
    }

    private func end() async {
        for activity in Activity<YardAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    // MARK: Alerts

    private func tell(_ yard: Reader.Yard) async {
        let seen = store.stringArray(forKey: "seen").map(Set.init)
        store.set(yard.trucks.map(\.entry), forKey: "seen")
        // The first reading only notes the trucks that are already there.
        guard alerts, let seen else { return }
        for truck in yard.trucks.filter({ !seen.contains($0.entry) }).suffix(5) {
            await notify(truck.entry, say("New truck", "নতুন ট্রাক") + " · " + truck.plate, [truck.entry, truck.purpose].filter { !$0.isEmpty }.joined(separator: " · "))
        }
    }

    private func notify(_ id: String, _ title: String, _ body: String, after seconds: Double? = nil) async {
        #if DEBUG
        if seconds == nil { Demo.tell("alert \(id)") }
        #endif
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = "trucks"
        let trigger = seconds.map { UNTimeIntervalNotificationTrigger(timeInterval: $0, repeats: false) }
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    /// iOS asks once by itself, the first time a signed-in page is on the screen; a no is left alone.
    private func askOnce() async {
        guard alerts, !askedForAlerts, UIApplication.shared.applicationState != .background else { return }
        askedForAlerts = true
        guard await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined else { return }
        await ask()
    }

    func ask() async { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) }

    func test() async {
        await ask()
        await notify("test", say("Test alert", "পরীক্ষামূলক সতর্কবার্তা"), say("A new truck will be announced like this.", "নতুন ট্রাক এলে এভাবে জানানো হবে।"), after: 5)
    }
}

/// An answer that points elsewhere (the sign-in page) is not followed.
private final class StayHere: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
}
