import BackgroundTasks
import SwiftUI
import UIKit
import UserNotifications

/// RBCS Cold Storage for iPhone, iPad and iPhone Duo: every screen drawn by the app itself, with the live
/// website's (rbcs.rafsanjanirupok.com) own order, words and rights. Everybody signs in with their own RBCS account.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    private static let check = "com.rafsanjanirupok.rbcs.refresh"

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        BanglaLabels.start()
        // The names under the menu's drawings are as large as Bangla needs; the count of new messages is green, as on the website.
        UITabBarItem.appearance().setTitleTextAttributes([.font: UIFont.systemFont(ofSize: 12, weight: .medium).withKalpurush], for: .normal)
        UITabBarItem.appearance().badgeColor = .brand
        UITabBarItem.appearance().setBadgeTextAttributes([.font: UIFont.systemFont(ofSize: 12, weight: .semibold).withKalpurush, .foregroundColor: UIColor.pair(0xFFFFFF, 0x00210F)], for: .normal)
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
        await MainActor.run { Model.shared.jump(Watch.shared.yardPage ?? "/dashboard") }
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var themes: NSKeyValueObservation?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        window = UIWindow(windowScene: scene)
        #if DEBUG
        Demo.listen()
        Demo.pulse()
        #endif
        Model.shared.wanted = Self.page(connectionOptions.urlContexts) ?? (connectionOptions.notificationResponse == nil ? nil : Watch.shared.yardPage)
        window?.rootViewController = UIHostingController(rootView: RootView())
        window?.tintColor = .brand
        themes = UserDefaults.standard.observe(\.theme, options: [.initial, .new]) { [weak self] store, _ in
            let style: UIUserInterfaceStyle = ["light": .light, "dark": .dark][store.theme ?? ""] ?? .unspecified
            Task { @MainActor in
                guard let window = self?.window, window.overrideUserInterfaceStyle != style else { return }
                UIView.transition(with: window, duration: 0.3, options: [.transitionCrossDissolve, .allowUserInteraction]) { window.overrideUserInterfaceStyle = style }
            }
        }
        window?.makeKeyAndVisible()
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        if let page = Self.page(URLContexts) { Model.shared.jump(page) }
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
        Watch.shared.changed = { Model.shared.changed() }
        Watch.shared.start()
        Task { await Watch.shared.refresh() }
    }

    /// Any app can send a link like this, so it only ever names one of these two pages.
    private static func page(_ links: Set<UIOpenURLContext>) -> String? {
        guard let url = links.first?.url, url.scheme == "rbcs" else { return nil }
        return ["gate": Watch.shared.yardPage ?? "/", "dashboard": "/dashboard"][url.host() ?? ""]
    }
}

private extension UserDefaults { @objc dynamic var theme: String? { string(forKey: "theme") } }
