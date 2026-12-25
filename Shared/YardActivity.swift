import ActivityKit
import AppIntents
import Foundation

/// The Live Activity on the Lock Screen and in the Dynamic Island. Compiled into the app and the widget.
struct YardAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Nil: not chosen in the settings, or not allowed for this account.
        var yard: Counts?
        var sacks: Reader.Sacks?
        /// The truck that has been inside longest.
        var plate: String?
        var state: String?
        var since: Date?
        var updated: Date
        var bangla: Bool
        var unit: String
    }

    struct Counts: Codable, Hashable { var inside, waiting, working, ready: Int }
}

/// The refresh button. The system runs it inside the app, even while the app is closed; the widget only draws it.
struct RefreshIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Update RBCS numbers"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        #if !RBCS_WIDGET
        await Watch.shared.refresh()
        #endif
        return .result()
    }
}
