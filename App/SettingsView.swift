import ActivityKit
import SwiftUI
import UserNotifications

/// The app's own settings: what the Live Activity shows, and the truck alerts.
struct SettingsView: View {
    @AppStorage("live.on") private var live = true
    @AppStorage("live.kind") private var kind = Watch.Kind.both.rawValue
    @AppStorage("alerts.on") private var alerts = true
    @State private var allowed = true
    @State private var note: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase

    static func sheet() -> UIViewController {
        let sheet = UIHostingController(rootView: SettingsView())
        sheet.sheetPresentationController?.detents = [.medium(), .large()]
        sheet.sheetPresentationController?.prefersGrabberVisible = true
        return sheet
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(say("Show Live Activity", "লাইভ অ্যাক্টিভিটি দেখান"), isOn: $live)
                    if live {
                        Picker(say("What it shows", "কী দেখাবে"), selection: $kind) {
                            Text(say("Trucks and sacks", "ট্রাক ও বস্তা")).tag(Watch.Kind.both.rawValue)
                            Text(say("Trucks in the yard", "ভিতরে থাকা ট্রাক")).tag(Watch.Kind.trucks.rawValue)
                            Text(say("Sacks today", "আজকের বস্তা")).tag(Watch.Kind.sacks.rawValue)
                        }
                        .pickerStyle(.inline).labelsHidden()
                    }
                } header: { Text(say("Live Activity", "লাইভ অ্যাক্টিভিটি")) } footer: {
                    Text(note ?? say("Shown on the Lock Screen and in the Dynamic Island. The numbers renew every minute while the app is open. With the app closed iPhone decides when, or tap the time on the Live Activity.",
                                     "লক স্ক্রিন ও ডাইনামিক আইল্যান্ডে দেখা যায়। অ্যাপ খোলা থাকলে প্রতি মিনিটে নতুন হিসাব আসে। অ্যাপ বন্ধ থাকলে কখন আসবে তা আইফোন ঠিক করে, অথবা লাইভ অ্যাক্টিভিটির সময়ের উপর চাপ দিন।"))
                }
                Section {
                    Toggle(say("Alert for a new truck", "নতুন ট্রাক এলে সতর্কবার্তা"), isOn: $alerts)
                    if alerts, allowed { Button(say("Send a test alert", "পরীক্ষামূলক সতর্কবার্তা পাঠান")) { Task { await Watch.shared.test() } } }
                    if alerts, !allowed {
                        Button(say("Allow notifications in Settings", "আইফোনের সেটিংসে অনুমতি দিন")) { URL(string: UIApplication.openNotificationSettingsURLString).map { openURL($0) } }
                    }
                } header: { Text(say("Alerts", "সতর্কবার্তা")) } footer: {
                    Text(say("While the app is closed an alert can come late. Do not swipe the app away: that stops it from checking.",
                             "অ্যাপ বন্ধ থাকলে সতর্কবার্তা দেরিতে আসতে পারে। অ্যাপটি উপরে টেনে সরিয়ে দেবেন না, তাতে খোঁজ নেওয়া বন্ধ হয়ে যায়।"))
                }
            }
            .navigationTitle(say("Live Activity and alerts", "লাইভ অ্যাক্টিভিটি ও সতর্কবার্তা"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(role: .close) { dismiss() } } }
        }
        .tint(Color(uiColor: .brand))
        .onChange(of: live) { renew() }
        .onChange(of: kind) { renew() }
        .onChange(of: alerts) { if alerts { Task { await Watch.shared.ask(); await look() } } }
        .task(id: phase) { await look() }
    }

    private func renew() { Task { await Watch.shared.refresh(); await look() } }

    private func look() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        allowed = status != .denied
        note = live ? Watch.shared.problem : nil
    }
}
