import ActivityKit
import SwiftUI
import WidgetKit

@main
struct RBCSWidgets: WidgetBundle {
    var body: some Widget { YardLiveActivity() }
}

private typealias Now = YardAttributes.ContentState
/// The Lock Screen and the island draw our text themselves: they know Kalpurush by its name only, not as the stand-in
/// font that the app uses. So Bangla asks for it by name here, or it would be measured in one font and drawn in another.
private func face(_ style: UIFont.TextStyle, _ weight: UIFont.Weight, _ bangla: Bool) -> Font {
    let size = UIFont.preferredFont(forTextStyle: style).pointSize
    return bangla ? .custom(weight.rawValue >= UIFont.Weight.semibold.rawValue ? "RBCSBangla-Bold" : "Kalpurush", fixedSize: size) : Font(UIFont.systemFont(ofSize: size, weight: weight) as CTFont).monospacedDigit()
}
private func isBangla(_ text: String) -> Bool { text.unicodeScalars.contains { (0x0964...0x09FF).contains($0.value) } }

private let leaf = Color(red: 0.42, green: 0.84, blue: 0.62)

private extension YardAttributes.ContentState {
    func say(_ english: String, _ bengali: String) -> String { bangla ? bengali : english }
    func count(_ n: Int) -> String { n.formatted(.number.locale(locale)) }
    var locale: Locale { Locale(identifier: bangla ? "bn_BD@numbers=beng" : "en_IN") }
    var page: URL? { URL(string: yard != nil ? "rbcs://gate" : "rbcs://dashboard") }
}

struct YardLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: YardAttributes.self) { context in
            // No colour of our own behind it: the Lock Screen gives it the system's glass.
            VStack(alignment: .leading, spacing: 10) {
                Head(now: context.state, old: context.isStale)
                Numbers(now: context.state)
            }
            .padding(16)
            .environment(\.locale, context.state.locale)
            .widgetURL(context.state.page)
        } dynamicIsland: { context in
            let now = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(now.unit, systemImage: now.yard != nil ? "truck.box.fill" : "shippingbox.fill").font(face(.headline, .semibold, isBangla(now.unit))).foregroundStyle(leaf).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) { Refresh(now: now, old: context.isStale).padding(.trailing, 4) }
                DynamicIslandExpandedRegion(.bottom) { Numbers(now: now, tight: true).padding(.horizontal, 8).environment(\.locale, now.locale) }
            } compactLeading: {
                Image(systemName: now.yard != nil ? "truck.box.fill" : "shippingbox.fill").foregroundStyle(leaf)
            } compactTrailing: {
                Group {
                    if let yard = now.yard { Text(now.count(yard.inside)) } else if let sacks = now.sacks { Text("↓\(now.count(sacks.received))") }
                }.font(face(.body, .semibold, now.bangla)).foregroundStyle(leaf).contentTransition(.numericText())
            } minimal: {
                if let yard = now.yard { Text(now.count(yard.inside)).font(face(.body, .bold, now.bangla)).foregroundStyle(leaf) } else { Image(systemName: "shippingbox.fill").foregroundStyle(leaf) }
            }
            .keylineTint(leaf)
            .widgetURL(now.page)
        }
    }
}

private struct Head: View {
    let now: Now
    let old: Bool
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: now.yard != nil ? "truck.box.fill" : "shippingbox.fill").foregroundStyle(.tint)
            Text(now.yard != nil ? now.say("Trucks in the yard", "ভিতরে থাকা ট্রাক") : now.say("Sacks today", "আজকের বস্তা")).font(face(.headline, .regular, now.bangla))
            Text(now.unit).font(face(.subheadline, .regular, isBangla(now.unit))).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Refresh(now: now, old: old)
        }.lineLimit(1).tint(.green)
    }
}

/// When the numbers were read, and the button that reads them again.
private struct Refresh: View {
    let now: Now
    let old: Bool
    var body: some View {
        Button(intent: RefreshIntent()) {
            HStack(spacing: 4) {
                Image(systemName: old ? "exclamationmark.arrow.circlepath" : "arrow.clockwise")
                Text(now.updated, style: .time).environment(\.locale, now.locale).environment(\.timeZone, TimeZone(identifier: "Asia/Dhaka")!)
            }.font(face(.caption1, .medium, now.bangla))
        }
        .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(old ? .orange : .secondary)
        .accessibilityLabel(now.say("Update now", "এখনই হালনাগাদ করুন"))
    }
}

private struct Numbers: View {
    let now: Now
    /// The opened island is 160 points high at most and cuts off what stands below.
    var tight = false
    var body: some View {
        VStack(alignment: .leading, spacing: tight ? 3 : 8) {
            if let yard = now.yard {
                HStack(spacing: 0) {
                    figure(yard.inside, now.say("Inside", "ভিতরে"), .primary)
                    figure(yard.waiting, now.say("Waiting", "অপেক্ষায়"), .orange)
                    figure(yard.working, now.say("Handling", "কাজ চলছে"), .blue)
                    figure(yard.ready, now.say("Ready", "বের হবে"), .green)
                }
                if let plate = now.plate, let since = now.since {
                    HStack(spacing: 6) {
                        Text(plate).font(face(tight ? .footnote : .subheadline, .semibold, isBangla(plate)))
                        if let state = now.state { Text(state).foregroundStyle(.secondary) }
                        Spacer(minLength: 4)
                        // The system counts this by itself, so it runs without the app. After a day, days say more than hours.
                        if now.updated.timeIntervalSince(since) < 86_400 {
                            Text(since, style: .timer).multilineTextAlignment(.trailing).frame(maxWidth: 80, alignment: .trailing)
                        } else {
                            Text(since, style: .relative).multilineTextAlignment(.trailing).frame(maxWidth: 130, alignment: .trailing)
                        }
                    }.font(face(tight ? .footnote : .subheadline, .regular, now.bangla)).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            if let sacks = now.sacks {
                if now.yard == nil {
                    HStack(spacing: 0) {
                        figure(sacks.received, now.say("Received", "জমা"), .green)
                        figure(sacks.released, now.say("Released", "খালাস"), .orange)
                        figure(sacks.stock, now.say("In store", "মজুত"), .primary)
                    }
                } else {
                    HStack(spacing: 14) {
                        Label(now.count(sacks.received), systemImage: "arrow.down").foregroundStyle(.green)
                        Label(now.count(sacks.released), systemImage: "arrow.up").foregroundStyle(.orange)
                        Spacer(minLength: 4)
                        Text("\(now.say("In store", "মজুত")) \(now.count(sacks.stock))").foregroundStyle(.secondary)
                    }.font(face(tight ? .footnote : .subheadline, .medium, now.bangla)).lineLimit(1).labelStyle(.titleAndIcon)
                }
            }
        }
    }

    private func figure(_ n: Int, _ name: String, _ colour: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(now.count(n)).font(face(tight ? .title2 : .title1, .bold, now.bangla)).foregroundStyle(colour).contentTransition(.numericText())
            Text(name).font(face(.caption1, .regular, now.bangla)).foregroundStyle(.secondary)
        }.lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
    }
}
