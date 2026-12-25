import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    let snapshot: FocusWidgetSnapshot
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, snapshot: .init(minutes: 25))
    }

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
                WidgetFamilyRouter(entry: entry).containerBackground(for: .widget) { Color("WidgetPaper") }
            } else {
                WidgetFamilyRouter(entry: entry).background(Color("WidgetPaper"))
            }
        }
        .configurationDisplayName("凝神")
        .description("今天学了多久，或双狐并坐查看同桌状态")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

private struct WidgetFamilyRouter: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        switch family {
        case .systemMedium:
            CompanionWidgetView(entry: entry)
        default:
            FocusWidgetView(entry: entry)
        }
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

private struct CompanionWidgetView: View {
    let entry: Entry

    private var companion: CompanionWidgetSnapshot {
        entry.snapshot.companion ?? CompanionWidgetSnapshot()
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image("WidgetFox").resizable().scaledToFit().frame(width: 28, height: 28).accessibilityHidden(true)
                    Text("\(entry.snapshot.name) \(entry.snapshot.tails) 尾")
                        .font(.footnote.weight(.medium)).lineLimit(1)
                }
                Text(entry.snapshot.studyTime(on: entry.date))
                    .font(.system(size: 20, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 1)
                Text("我的今日专注").font(.system(size: 11)).foregroundStyle(Color("WidgetMuted"))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Rectangle()
                .fill(Color("WidgetMuted").opacity(0.25))
                .frame(width: 1)
                .padding(.vertical, 6)

            VStack(alignment: .leading, spacing: 6) {
                Text("案前同桌").font(.system(size: 11)).foregroundStyle(Color("WidgetMuted"))
                Text(companion.paired ? (companion.partnerNickname.isEmpty ? "同桌" : companion.partnerNickname) : "未配对")
                    .font(.system(size: 16, weight: .medium)).lineLimit(1)
                Text(companion.paired ? "\(companion.partnerTails) 尾" : "鸿蒙 · iOS 互通")
                    .font(.caption).foregroundStyle(Color("WidgetMuted")).lineLimit(1)
                Spacer(minLength: 1)
                Text(companion.displayStatus(on: entry.date))
                    .font(.system(size: 11)).foregroundStyle(Color("WidgetMuted")).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(Color("WidgetInk"))
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(FocusWidgetSnapshot.companionLaunchURL)
    }
}
