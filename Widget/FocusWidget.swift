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
                FocusWidgetView(entry: entry).background(Color("WidgetPaper"))
            }
        }
        .configurationDisplayName("凝神")
        .description("今天学了多久，一点就开始专注")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

private struct FocusWidgetView: View {
    let entry: Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("今天").font(.system(size: 14))
                Spacer()
                Image("WidgetFox").resizable().scaledToFit().frame(width: 40, height: 40).accessibilityHidden(true)
            }
            .foregroundStyle(Color("WidgetMuted"))
            Text(entry.snapshot.studyTime(on: entry.date)).font(.system(size: 23, weight: .medium))
                .lineLimit(1).minimumScaleFactor(0.65)
            Text("\(entry.snapshot.name) \(entry.snapshot.tails) 尾").font(.footnote).lineLimit(1)
            Spacer(minLength: 1)
            Text("点我开始专注").font(.system(size: 11)).foregroundStyle(Color("WidgetMuted"))
        }
        .foregroundStyle(Color("WidgetInk"))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
        .widgetURL(FocusWidgetSnapshot.launchURL)
    }
}
