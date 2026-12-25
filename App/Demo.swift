#if DEBUG
import ActivityKit
import UIKit

/// Only in the build that GitHub photographs, never in the IPA: made-up menus and numbers, since nobody signs in there.
@MainActor enum Demo {
    static let on = ProcessInfo.processInfo.environment["RBCS_DEMO"] != nil
    static func run(_ shell: ShellController) {
        let set = ProcessInfo.processInfo.environment
        guard let text = set["RBCS_DEMO"], let page = try? JSONDecoder().decode(Page.self, from: Data(text.utf8)) else { return }
        Task {
            try? await Task.sleep(for: .seconds(8))
            Words.bangla = page.lang == "bn"
            shell.show(page)

            let state = YardAttributes.ContentState(yard: .init(inside: 14, waiting: 6, working: 5, ready: 3), sacks: .init(received: 1250, released: 480, stock: 123456),
                plate: "বগুড়া ট ১১-০০০১", state: "আলু নামানো চলছে", since: .now - 4000, updated: .now, bangla: true, unit: "CS-1")
            func tell(_ text: String) {
                guard let path = set["RBCS_OUT"] else { return }
                let old = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
                try? (old + text + "\n").write(toFile: path, atomically: true, encoding: .utf8)
            }
            func measure(_ name: String) {
                shell.view.layoutIfNeeded()
                tell("\(name) view \(shell.view.bounds.size) safe \(shell.web.view.safeAreaInsets) inset \(shell.web.webView!.scrollView.adjustedContentInset) bar \(shell.web.navigationController!.navigationBar.frame) tabs \(shell.tabBar.frame)")
            }
            measure("titled")
            let item = shell.web.parent!.navigationItem, title = item.title, subtitle = item.subtitle
            item.subtitle = nil; try? await Task.sleep(for: .seconds(1)); measure("no subtitle")
            item.title = nil; try? await Task.sleep(for: .seconds(1)); measure("no title")
            if shell.traitCollection.horizontalSizeClass == .compact { item.title = title; item.subtitle = subtitle }
            tell("allowed \(ActivityAuthorizationInfo().areActivitiesEnabled)")
            do {
                let activity = try Activity.request(attributes: YardAttributes(), content: .init(state: state, staleDate: nil))
                for await now in activity.activityStateUpdates { tell("activity \(now)") }
            } catch { tell("activity failed \(error)") }
        }
    }
}
#endif
