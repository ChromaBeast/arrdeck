import SwiftUI
import WidgetKit

struct DownloadRow: Hashable {
    let title: String
    let sub: String
    let progress: Double
    var link: URL? = nil
}

struct DownloadsEntry: TimelineEntry {
    let date: Date
    let loaded: Bool
    let headline: String
    let speed: String
    let problems: Int
    let items: [DownloadRow]
    let next: String

    static func load(at date: Date = Date()) -> DownloadsEntry {
        let d = shared
        let updated = d?.integer(forKey: "updated") ?? 0
        let items: [DownloadRow] = (0..<3).compactMap { i in
            guard let title = d?.string(forKey: "item\(i)_title"), !title.isEmpty else { return nil }
            return DownloadRow(
                title: title,
                sub: d?.string(forKey: "item\(i)_sub") ?? "",
                progress: Double(d?.integer(forKey: "item\(i)_progress") ?? 0) / 100,
                link: d?.string(forKey: "item\(i)_link").flatMap { URL(string: $0) }
            )
        }
        let nextTitle = d?.string(forKey: "next_title") ?? ""
        let nextSub = d?.string(forKey: "next_sub") ?? ""
        return DownloadsEntry(
            date: date,
            loaded: updated > 0,
            headline: d?.string(forKey: "headline") ?? "",
            speed: d?.string(forKey: "speed") ?? "",
            problems: d?.integer(forKey: "problems") ?? 0,
            items: items,
            next: nextTitle.isEmpty ? "" : (nextSub.isEmpty ? nextTitle : "\(nextTitle) · \(nextSub)")
        )
    }

    static let preview = DownloadsEntry(
        date: Date(), loaded: true, headline: "2 downloading", speed: "12.4 MB/s", problems: 0,
        items: [
            DownloadRow(title: "Harbor Lights", sub: "S1 E6, Undertow · 4 min left", progress: 0.62),
            DownloadRow(title: "Night Ferry", sub: "Movie, 2024", progress: 0.18),
        ],
        next: "Quiet Orbit · S2 E1, Second Watch"
    )
}

struct DownloadsProvider: TimelineProvider {
    func placeholder(in context: Context) -> DownloadsEntry { .preview }

    func getSnapshot(in context: Context, completion: @escaping (DownloadsEntry) -> Void) {
        completion(context.isPreview ? .preview : .load())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DownloadsEntry>) -> Void) {
        // The app and its background refresh reload the widget when data changes.
        let entry = DownloadsEntry.load()
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(30 * 60))))
    }
}

struct DownloadsWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: DownloadsEntry
    private let queueLink = URL(string: "arrdeck://downloads?homeWidget=1")

    private func download(_ row: DownloadRow) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(row.title).font(.footnote).foregroundColor(Palette.text).lineLimit(1)
            Bar(value: row.progress)
            if family != .systemSmall {
                Text(row.sub).font(.caption2).foregroundColor(Palette.meta).lineLimit(1)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("ArrDeck").font(.caption2).foregroundColor(Palette.accent)
                Spacer()
                Text(entry.speed).font(.caption2.monospacedDigit()).foregroundColor(Palette.secondary)
            }
            if !entry.loaded {
                Text("Open ArrDeck to load downloads")
                    .font(.subheadline).foregroundColor(Palette.text)
                Spacer(minLength: 0)
            } else {
                Text(entry.headline).font(.headline).foregroundColor(Palette.text).lineLimit(1)
                if entry.problems > 0 {
                    Text(entry.problems == 1 ? "1 service not connected" : "\(entry.problems) services not connected")
                        .font(.caption2).foregroundColor(Palette.error)
                }
                ForEach(entry.items.prefix(family == .systemSmall ? 1 : (family == .systemLarge ? 3 : 2)), id: \.self) { row in
                    if family != .systemSmall, let link = row.link {
                        Link(destination: link) { download(row) }
                    } else {
                        download(row)
                    }
                }
                Spacer(minLength: 0)
                if !entry.next.isEmpty && family != .systemSmall {
                    Text("Next: \(entry.next)").font(.caption2).foregroundColor(Palette.secondary).lineLimit(1)
                }
            }
        }
        .widgetBackground(Palette.surface)
        .widgetURL(family == .systemSmall ? entry.items.first?.link ?? queueLink : queueLink)
    }
}

extension View {
    @ViewBuilder
    func widgetBackground(_ color: Color) -> some View {
        if #available(iOSApplicationExtension 17.0, *) {
            self.containerBackground(color, for: .widget)
        } else {
            self.padding().background(color)
        }
    }
}

struct DownloadsWidget: Widget {
    // Must match `iOSName` in lib/data/surfaces.dart.
    let kind = "ArrDeckWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DownloadsProvider()) { entry in
            DownloadsWidgetView(entry: entry)
        }
        .configurationDisplayName("Downloads")
        .description("Active downloads, speed and the next release.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
