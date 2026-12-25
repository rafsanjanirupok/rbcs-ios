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

    private let store = UserDefaults.standard
    private var working: Task<Void, Never>?
    private var askedForAlerts = false
    private(set) var problem: String?

    private var scope: String? { get { store.string(forKey: "scope") } set { store.set(newValue, forKey: "scope") } }
    private var unit: String { store.string(forKey: "unit") ?? "" }
    /// The page with the truck yard this person may open, if any.
    var yardPage: String? { store.string(forKey: "yardPage") }
    private var sacksPage: Bool { store.bool(forKey: "sacksPage") }
    private var live: Bool { store.object(forKey: "live.on") as? Bool ?? true }
    private var alerts: Bool { store.object(forKey: "alerts.on") as? Bool ?? true }
    private var kind: Kind { store.string(forKey: "live.kind").flatMap(Kind.init) ?? .both }

    private let session = URLSession(configuration: {
        let set = URLSessionConfiguration.ephemeral
        set.httpShouldSetCookies = false
        set.httpCookieAcceptPolicy = .never
        set.timeoutIntervalForRequest = 20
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
        store.removeObject(forKey: "seen") // another unit or person: their trucks are not "new"
        Task {
            await askOnce()
            await refresh()
        }
    }

    /// The sign-in page is showing: nothing of the business stays on the Lock Screen.
    func signedOut() {
        guard scope != nil || !Activity<YardAttributes>.activities.isEmpty else { return }
        scope = nil
        for key in ["seen", "yardPage", "sacksPage", "unit"] { store.removeObject(forKey: key) }
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        Task { await end() }
    }

    // MARK: Reading

    /// One reading at a time; whoever asks meanwhile waits for the same one, then the newest settings are read again.
    func refresh() async {
        let before = working
        let next = Task { await before?.value; await self.read() }
        working = next
        await next.value
    }

    private func read() async {
        problem = nil
        guard let asked = scope else { return await end() }
        guard live || alerts else { return await end() }
        let wantsYard = live && kind != .sacks, wantsSacks = live && kind != .trucks
        var yard: Reader.Yard?, sacks: Reader.Sacks?
        if wantsYard || alerts, let path = yardPage { yard = await load(path, asked).flatMap(Reader.yard) }
        if wantsSacks, sacksPage { sacks = await load("/dashboard", asked).flatMap(Reader.sacks) }
        guard scope == asked, !Task.isCancelled else { return }
        if let yard { await tell(yard) }
        guard live else { return await end() }
        let shownYard = wantsYard ? yard : nil
        guard shownYard != nil || sacks != nil else {
            let none = (!wantsYard || yardPage == nil) && (!wantsSacks || !sacksPage)
            problem = none ? say("Your RBCS account may not open these numbers.", "আপনার অ্যাকাউন্টে এই হিসাব দেখার অনুমতি নেই।")
                : say("The numbers could not be read. Check the internet, or open the app and sign in.", "হিসাব পড়া যায়নি। ইন্টারনেট দেখুন, অথবা অ্যাপ খুলে প্রবেশ করুন।")
            if none { await end() }
            return
        }
        let truck = shownYard?.trucks.first
        await show(YardAttributes.ContentState(
            yard: shownYard.map { YardAttributes.Counts(inside: $0.inside, waiting: $0.waiting, working: $0.working, ready: $0.ready) }, sacks: sacks,
            plate: truck.map { String($0.plate.prefix(24)) }, state: truck.map { String($0.state.prefix(40)) }, since: truck?.arrived,
            updated: .now, bangla: Words.bangla, unit: String(unit.prefix(16))))
    }

    private func load(_ path: String, _ scope: String) async -> String? {
        let now = Date.now
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies().filter {
            $0.domain.trimmingCharacters(in: ["."]) == WebController.host && ($0.expiresDate.map { $0 > now } ?? true)
        }
        guard !cookies.isEmpty else { return nil }
        var request = URLRequest(url: URL(string: "https://\(WebController.host)\(path)")!, cachePolicy: .reloadIgnoringLocalCacheData)
        HTTPCookie.requestHeaderFields(with: cookies).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.setValue("1", forHTTPHeaderField: "X-Coldstorage-Live")
        request.setValue(scope, forHTTPHeaderField: "X-Live-Scope")
        guard let (data, response) = try? await session.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: The Live Activity

    private func show(_ state: YardAttributes.ContentState) async {
        // Past this moment the numbers are marked as old.
        let content = ActivityContent(state: state, staleDate: .now + 30 * 60)
        let running = Activity<YardAttributes>.activities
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
        do { _ = try Activity.request(attributes: YardAttributes(), content: content) } catch { problem = error.localizedDescription }
    }

    private func end() async {
        #if DEBUG
        if Demo.on { return }
        #endif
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
