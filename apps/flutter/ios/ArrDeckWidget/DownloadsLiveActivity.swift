import ActivityKit
import SwiftUI
import WidgetKit

/// Must be named exactly this and match the live_activities plugin's ContentState.
struct LiveActivitiesAppAttributes: ActivityAttributes, Identifiable {
    public typealias LiveDeliveryData = ContentState
    public struct ContentState: Codable, Hashable {
        var appGroupId: String?
        var updateId: Double?
    }
    var id = UUID()
}

extension LiveActivitiesAppAttributes {
    func prefixedKey(_ key: String) -> String { "\(id)_\(key)" }
}

/// Values the app wrote for one activity (see `_syncLiveActivity` in lib/data/surfaces.dart).
struct LiveDownloads {
    let title: String
    let subtitle: String
    let progress: Double
    let speed: String
    let eta: String

    init(_ a: LiveActivitiesAppAttributes) {
        let d = shared
        title = d?.string(forKey: a.prefixedKey("title")) ?? "Downloading"
        subtitle = d?.string(forKey: a.prefixedKey("subtitle")) ?? ""
        progress = d?.double(forKey: a.prefixedKey("progress")) ?? 0
        speed = d?.string(forKey: a.prefixedKey("speed")) ?? ""
        eta = d?.string(forKey: a.prefixedKey("eta")) ?? ""
    }

    var percent: String { "\(Int((progress * 100).rounded()))%" }
}

struct DownloadsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveActivitiesAppAttributes.self) { context in
            let v = LiveDownloads(context.attributes)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "arrow.down.circle.fill").foregroundColor(Palette.accent)
                    Text(v.title).font(.headline).foregroundColor(Palette.text).lineLimit(1)
                    Spacer()
                    Text(v.percent).font(.headline.monospacedDigit()).foregroundColor(Palette.text)
                }
                Bar(value: v.progress)
                HStack {
                    Text(v.subtitle).lineLimit(1)
                    Spacer()
                    Text([v.speed, v.eta].filter { !$0.isEmpty }.joined(separator: " · "))
                }
                .font(.caption)
                .foregroundColor(Palette.secondary)
            }
            .padding(16)
            .activityBackgroundTint(Palette.surface)
            .activitySystemActionForegroundColor(Palette.text)
        } dynamicIsland: { context in
            let v = LiveDownloads(context.attributes)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "arrow.down.circle.fill").foregroundColor(Palette.accent)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(v.percent).font(.headline.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(v.title).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Bar(value: v.progress)
                        Text([v.subtitle, v.speed, v.eta].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundColor(Palette.secondary).lineLimit(1)
                    }
                }
            } compactLeading: {
                Image(systemName: "arrow.down.circle.fill").foregroundColor(Palette.accent)
            } compactTrailing: {
                Text(v.percent).font(.caption.monospacedDigit())
            } minimal: {
                Image(systemName: "arrow.down.circle.fill").foregroundColor(Palette.accent)
            }
        }
    }
}
