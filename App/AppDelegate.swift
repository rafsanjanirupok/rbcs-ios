import BackgroundTasks
import UIKit
import UserNotifications

/// RBCS Cold Storage for iPhone, iPad and iPhone Duo: the live website (rbcs.rafsanjanirupok.com) under Apple's own glass
/// menus, with a Live Activity. The app holds no business data; everybody signs in with their own RBCS account.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    private static let check = "com.rafsanjanirupok.rbcs.refresh"

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        BanglaLabels.start()
        UNUserNotificationCenter.current().delegate = self
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.check, using: nil) { task in
            Self.checkLater()
            // iPhone gave the app a turn after it was stopped: go on from here if it may.
            Awake.shared.set(Watch.shared.instant)
            Watch.shared.start()
            let work = Task {
                await Watch.shared.refresh()
                task.setTaskCompleted(success: !Task.isCancelled)
            }
            task.expirationHandler = { work.cancel() }
        }
        return true
    }

    /// iOS picks the moment, a quarter of an hour from now at the earliest.
    static func checkLater() {
        let request = BGAppRefreshTaskRequest(identifier: check)
        request.earliestBeginDate = .now + 15 * 60
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Alerts show while the app is open too.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { UIApplication.shared.connectedScenes.compactMap { $0.delegate as? SceneDelegate }.first?.shell.open("/gate") }
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    let shell = ShellController()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        window = UIWindow(windowScene: scene)
        shell.web.start = Self.page(connectionOptions.urlContexts) ?? (connectionOptions.notificationResponse == nil ? "/" : "/gate")
        window?.rootViewController = shell
        window?.makeKeyAndVisible()
        #if DEBUG
        Demo.run(shell)
        #endif
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        if let page = Self.page(URLContexts) { shell.open(page) }
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        #if DEBUG
        Demo.tell("closed")
        #endif
        AppDelegate.checkLater()
    }

    /// Begun while still on the screen: later iPhone would not allow it.
    func sceneWillResignActive(_ scene: UIScene) { Awake.shared.set(Watch.shared.instant) }

    func sceneDidBecomeActive(_ scene: UIScene) {
        #if DEBUG
        Demo.tell("opened")
        #endif
        Awake.shared.set(false)
        Watch.shared.changed = { [weak self] in self?.shell.web.run("fresh") }
        Watch.shared.start()
        Task { await Watch.shared.refresh() }
    }

    /// Any app can send a link like this, so it only ever names one of these two pages.
    private static func page(_ links: Set<UIOpenURLContext>) -> String? {
        guard let url = links.first?.url, url.scheme == "rbcs" else { return nil }
        return ["gate": Watch.shared.yardPage ?? "/", "dashboard": "/dashboard"][url.host() ?? ""]
    }
}
