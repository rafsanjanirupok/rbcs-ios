#if DEBUG
import ActivityKit
import UIKit

/// Only in the build that GitHub photographs, never in the IPA: made-up menus and numbers, since nobody signs in there.
@MainActor enum Demo {
    static func run(_ shell: ShellController) {
        let set = ProcessInfo.processInfo.environment
        guard let text = set["RBCS_DEMO"], let page = try? JSONDecoder().decode(Page.self, from: Data(text.utf8)) else { return }
        Task {
            try? await Task.sleep(for: .seconds(8))
            Words.bangla = page.lang == "bn"
            shell.show(page)
            if set["RBCS_SHEET"] != nil { shell.settings() }
            if set["RBCS_MENU"] != nil { shell.selectedTab = shell.tab(forIdentifier: "#menu") }
            let state = YardAttributes.ContentState(yard: .init(inside: 14, waiting: 6, working: 5, ready: 3), sacks: .init(received: 1250, released: 480, stock: 123456),
                plate: "বগুড়া ট ১১-০০০১", state: "আলু নামানো চলছে", since: .now - 4000, updated: .now, bangla: true, unit: "CS-1")
            func tell(_ text: String) { FileHandle.standardError.write(Data(("DEMO " + text + "\n").utf8)) }
            tell("allowed \(ActivityAuthorizationInfo().areActivitiesEnabled)")
            do {
                let activity = try Activity.request(attributes: YardAttributes(), content: .init(state: state, staleDate: nil))
                for await now in activity.activityStateUpdates { tell("activity \(now)") }
            } catch { tell("activity failed \(error)") }
        }
    }
}
#endif
