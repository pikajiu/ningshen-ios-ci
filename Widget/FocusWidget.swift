import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    let snapshot: FocusWidgetSnapshot
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: .init(minutes: 25)) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : Entry(date: .now, snapshot: .load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date()
        let snapshot = FocusWidgetSnapshot.load()
        let midnight = Calendar.current.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(3600)
        completion(Timeline(entries: [Entry(date: now, snapshot: snapshot), Entry(date: midnight, snapshot: snapshot)],
                            policy: .after(midnight)))
    }
}

@main
struct FocusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FocusWidgetSnapshot.kind, provider: Provider()) { entry in
            if #available(iOS 17, *) {
                FocusWidgetView(entry: entry).containerBackground(for: .widget) { Color("WidgetPaper") }
            } else {
                FocusWidgetView(entry: entry).padding(16).background(Color("WidgetPaper"))
            }
        }
        .configurationDisplayName("凝神专注")
        .description("看今天学了多久，点一下开始专注。")
        .supportedFamilies([.systemSmall])
    }
}

private struct FocusWidgetView: View {
    let entry: Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("今天").font(.footnote)
                Spacer()
                Image("WidgetFox").resizable().scaledToFit().frame(width: 36, height: 36).accessibilityHidden(true)
            }
            .foregroundStyle(.secondary)
            Text(entry.snapshot.studyTime(on: entry.date)).font(.system(size: 23, weight: .medium))
                .lineLimit(1).minimumScaleFactor(0.65)
            Text("\(entry.snapshot.name) \(entry.snapshot.tails) 尾").font(.footnote).lineLimit(1)
            Spacer(minLength: 1)
            Text("点我开始专注").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(FocusWidgetSnapshot.launchURL)
    }
}
