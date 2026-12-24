import SwiftUI
import UIKit

enum ReportRules {
    static func streak(_ totals: [Date: Int], today: Date, calendar: Calendar) -> Int {
        PracticeRules.streak(on: today, dailyMinutes: totals, leave: [], calendar: calendar)
    }

    static func weekComparison(_ totals: [Date: Int], today: Date, calendar: Calendar) -> (current: Int, prior: Int) {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: today),
              let lastStart = calendar.date(byAdding: .day, value: -7, to: week.start),
              let lastEnd = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: today)) else {
            return (0, 0)
        }
        let now = calendar.startOfDay(for: today)
        return totals.reduce(into: (current: 0, prior: 0)) { result, entry in
            if entry.key >= week.start && entry.key <= now { result.current += entry.value }
            if entry.key >= lastStart && entry.key <= lastEnd { result.prior += entry.value }
        }
    }

    static func heatLevel(minutes: Int) -> Int {
        if minutes <= 0 { return 0 }
        if minutes < 30 { return 1 }
        if minutes < 60 { return 2 }
        if minutes < 120 { return 3 }
        return 4
    }
}

struct ReportScreen: View {
    enum Period: String, CaseIterable, Identifiable {
        case day = "今天", week = "本周", month = "本月"
        var id: Self { self }
    }

    private struct SubjectTotal: Identifiable {
        let name: String
        let minutes: Int
        var id: String { name }
    }

    @ObservedObject var log: StudyLog
    @State private var period = Period.day
    @State private var today = Date()
    @State private var monthOffset = 0
    @State private var selectedDay: Date?
    private let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
    private var calendar: Calendar { log.calendar }

    var body: some View {
        let selection = currentInterval
        let records = log.records.filter {
            let day = $0.day(in: calendar)
            return selection.contains(day) && day < selection.end
        }
        return GeometryReader { geometry in
            let tablet = geometry.size.width >= 700
            let wide = geometry.size.width >= 900 && geometry.size.width > geometry.size.height
            StudyPage("学习报告", detail: true, contentWidth: wide ? 1080 : tablet ? 780 : 620,
                      scrolls: !wide) {
                if wide {
                    Spacer()
                    periodTabs.frame(width: 308)
                }
            } content: {
                if !wide { periodTabs }
                if log.loadFailed {
                    Text("暂时读不到学习记录。").studyCard()
                } else if wide {
                    HStack(alignment: .top, spacing: 28) {
                        ScrollView {
                            VStack(spacing: 20) {
                                overview(records)
                                subjects(records)
                            }
                        }.frame(width: min(400, (geometry.size.width - 48) * 0.34))
                        ScrollView {
                            VStack(alignment: .leading, spacing: 20) {
                                details(selection, records: records, tablet: true, wide: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    }
                    .scrollIndicators(.hidden)
                } else if tablet {
                    overview(records)
                    details(selection, records: records, tablet: true, wide: false)
                    subjects(records, columns: 2)
                } else {
                    details(selection, records: records, tablet: false, wide: false)
                    if period == .month || (period == .day && !records.isEmpty)
                        || (period == .week && weekComparison.current > 0) {
                        subjects(records)
                    }
                    Text(streakLabel).font(.subheadline).studyCard()
                }
            }
        }
        .onAppear(perform: refreshToday)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refreshToday()
        }
    }

    @ViewBuilder private func details(_ selection: DateInterval, records: [StudyRecord], tablet: Bool, wide: Bool) -> some View {
        switch period {
        case .day:
            if tablet {
                if wide {
                    if records.isEmpty {
                        emptyReport
                    } else {
                        Text("今天的专注").font(.title2.bold())
                        dayChart(records)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 20) {
                        Text("今天的专注").font(.title2.bold())
                        if records.isEmpty { emptyReport }
                        else { dayChart(records) }
                    }
                    .frame(minHeight: 404, alignment: .topLeading)
                    .studyCard()
                }
            } else if records.isEmpty {
                emptyReport
            } else {
                summary(records)
            }
        case .week:
            let empty = weekComparison.current == 0
            if empty && !tablet { emptyReport }
            weekChart(selection, height: tablet ? 350 : 140)
            if empty && tablet { emptyReport }
        case .month:
            let minutes = records.reduce(0) { $0 + $1.minutes }
            if tablet && !wide {
                VStack(alignment: .leading, spacing: 20) {
                    monthCalendar(selection, minutes: minutes, cellHeight: 64)
                    if let day = selectedDay, day >= selection.start, day < selection.end {
                        selectedDayReport(day, inline: true)
                    }
                }
                .studyCard()
            } else {
                monthCalendar(selection, minutes: minutes, cellHeight: tablet ? 64 : 44)
                    .studyCard(horizontal: tablet ? 16 : 8)
                if let day = selectedDay, day >= selection.start, day < selection.end {
                    selectedDayReport(day, inline: false)
                }
            }
        }
    }

    private var streakLabel: String {
        "连续打卡 \(ReportRules.streak(log.dailyMinutes, today: today, calendar: calendar)) 天"
    }

    private var weekComparison: (current: Int, prior: Int) {
        ReportRules.weekComparison(log.dailyMinutes, today: today, calendar: calendar)
    }

    private var weekComparisonLabel: String {
        let comparison = weekComparison
        if comparison.prior == 0 { return "上周同期没有记录" }
        if comparison.current == comparison.prior { return "和上周同期持平" }
        return "比上周同期\(comparison.current > comparison.prior ? "多" : "少") \(PracticeRules.duration(abs(comparison.current - comparison.prior)))"
    }

    private func overview(_ records: [StudyRecord]) -> some View {
        let label: String
        let subtitle: String
        let minutes: Int
        switch period {
        case .day:
            label = "今天有效学习"
            minutes = records.reduce(0) { $0 + $1.minutes }
            subtitle = "专注 \(records.count) 次 · 走神 \(records.reduce(0) { $0 + $1.reminders }) 次"
        case .week:
            label = "本周有效学习"
            minutes = weekComparison.current
            subtitle = weekComparisonLabel
        case .month:
            label = "本月有效学习"
            minutes = records.reduce(0) { $0 + $1.minutes }
            let days = Set(records.filter { $0.minutes > 0 }.map { $0.day(in: calendar) })
            subtitle = "学习 \(days.count) 天"
        }
        return VStack(alignment: .leading, spacing: 16) {
            Text(label).font(.subheadline)
            Text(PracticeRules.duration(minutes))
                .scaledFont(48, weight: .bold, relativeTo: .largeTitle).monospacedDigit()
                .lineLimit(2).minimumScaleFactor(0.65)
            Text(subtitle).font(.subheadline)
            Text(streakLabel).font(.subheadline)
        }
        .foregroundStyle(Ink.paper)
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.text, in: RoundedRectangle(cornerRadius: 28))
    }

    private func dayChart(_ records: [StudyRecord]) -> some View {
        let totals = subjectTotals(records)
        let minutes = max(1, totals.reduce(0) { $0 + $1.minutes })
        return VStack(spacing: 16) {
            Text("按科目统计").font(.subheadline).foregroundStyle(Ink.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
            ScrollView(.horizontal) {
                HStack(alignment: .bottom, spacing: 20) {
                    ForEach(totals) { item in
                        VStack(spacing: 10) {
                            Text(PracticeRules.duration(item.minutes)).font(.footnote).foregroundStyle(Ink.muted)
                            RoundedRectangle(cornerRadius: 8).fill(Ink.reportHeat[3])
                                .frame(height: 300 * CGFloat(item.minutes) / CGFloat(minutes))
                                .frame(height: 300, alignment: .bottom)
                            Text(item.name.isEmpty ? "未分类" : item.name).font(.caption).lineLimit(2)
                        }
                        .frame(minWidth: 72, maxWidth: .infinity)
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity)
            }
        }
    }

    private var periodTabs: some View {
        HStack(spacing: 4) {
            ForEach(Period.allCases) { item in
                Button {
                    period = item
                    if item == .month { selectTodayIfVisible() }
                } label: {
                    Text(item.rawValue).font(.subheadline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(period == item ? Ink.paper : Ink.muted)
                        .background(period == item ? Ink.text : Ink.soft, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(period == item ? Color.clear : Ink.controlLine))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(period == item ? .isSelected : [])
            }
        }
        .padding(4).background(Ink.soft, in: RoundedRectangle(cornerRadius: 16))
    }

    private var emptyReport: some View {
        VStack(spacing: 8) {
            AningFox().frame(width: 80)
            Text("这里还空空的").font(.headline)
            Text("完成第一个番茄钟，就能看到你的专注报告")
                .font(.footnote).foregroundStyle(Ink.muted)
        }
        .frame(maxWidth: .infinity)
        .studyCard()
    }

    private var currentInterval: DateInterval {
        let component: Calendar.Component
        switch period {
        case .day: component = .day
        case .week: component = .weekOfYear
        case .month: component = .month
        }
        let date = period == .month ? month : today
        return calendar.dateInterval(of: component, for: date) ?? DateInterval(start: date, duration: 0)
    }

    private func summary(_ records: [StudyRecord]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("今天有效学习").font(.subheadline).foregroundStyle(Ink.muted)
            Text(PracticeRules.duration(records.reduce(0) { $0 + $1.minutes }))
                .scaledFont(36, weight: .light, relativeTo: .largeTitle).monospacedDigit()
            Text("专注 \(records.count) 次 · 走神 \(records.reduce(0) { $0 + $1.reminders }) 次")
                .font(.subheadline).foregroundStyle(Ink.muted)
        }
        .studyCard()
    }

    private func weekChart(_ interval: DateInterval, height: CGFloat) -> some View {
        let totals = log.dailyMinutes
        let values = (0..<7).map { index in
            calendar.date(byAdding: .day, value: index, to: interval.start).map { totals[$0, default: 0] } ?? 0
        }
        let peak = max(values.max() ?? 0, 1)
        let comparison = ReportRules.weekComparison(totals, today: today, calendar: calendar)
        let todayIndex = max(0, calendar.dateComponents([.day], from: interval.start,
                                                        to: calendar.startOfDay(for: today)).day ?? 0)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("这一周").font(.headline)
                Spacer()
                Text("共 \((Double(comparison.current) / 60).formatted(.number.precision(.fractionLength(0...1)))) 小时")
                    .font(.footnote).foregroundStyle(Ink.muted)
            }
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(values.indices, id: \.self) { index in
                    VStack {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(index == todayIndex ? Ink.text : Ink.line)
                            .frame(height: height * CGFloat(values[index]) / CGFloat(peak))
                            .frame(height: height, alignment: .bottom)
                        Text(weekdays[index]).font(.caption)
                        Text(index == todayIndex ? "今天" : " ").scaledFont(10, relativeTo: .caption2)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("星期\(weekdays[index])，\(PracticeRules.duration(values[index]))")
                }
            }
            Text(weekComparisonLabel)
                .font(.footnote).foregroundStyle(Ink.muted)
        }
        .studyCard()
    }

    private func monthCalendar(_ interval: DateInterval, minutes: Int, cellHeight: CGFloat) -> some View {
        let totals = log.dailyMinutes
        // A phone calendar uses the full card width: 7 * 44pt still fits at 375pt.
        let narrow = cellHeight < 60
        let columns = Array(repeating: GridItem(.flexible(), spacing: narrow ? 0 : 6), count: 7)
        let offset = (calendar.component(.weekday, from: interval.start) + 5) % 7
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 0
        let today = calendar.startOfDay(for: self.today)
        let studiedDays = totals.keys.filter { interval.contains($0) && $0 < interval.end && totals[$0, default: 0] > 0 }.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { shiftMonth(-1) } label: {
                    Image(systemName: "chevron.left").frame(width: 44, height: 44)
                        .background(Ink.soft, in: Circle())
                        .contentShape(Rectangle())
                }.accessibilityLabel("上个月")
                .buttonStyle(.plain)
                .disabled(monthOffset <= -12).opacity(monthOffset <= -12 ? 0.35 : 1)
                Spacer()
                Text("\(calendar.component(.year, from: month).formatted(.number.grouping(.never))) 年 \(calendar.component(.month, from: month)) 月")
                    .font(.headline)
                    .accessibilityIdentifier("reportMonthTitle")
                Spacer()
                Button { shiftMonth(1) } label: {
                    Image(systemName: "chevron.right").frame(width: 44, height: 44)
                        .background(Ink.soft, in: Circle())
                        .contentShape(Rectangle())
                }.accessibilityLabel("下个月")
                .buttonStyle(.plain)
                .disabled(monthOffset == 0).opacity(monthOffset == 0 ? 0.35 : 1)
            }
            Text(PracticeRules.duration(minutes)).scaledFont(36, weight: .light, relativeTo: .largeTitle)
            Text("学习 \(studiedDays) 天").font(.footnote).foregroundStyle(Ink.muted)
            LazyVGrid(columns: columns, spacing: narrow ? 4 : 6) {
                ForEach(weekdays, id: \.self) { Text($0).font(.caption).foregroundStyle(Ink.muted) }
                ForEach(0..<(count + offset), id: \.self) { index in
                    if index < offset {
                        Color.clear.frame(height: cellHeight)
                    } else if let date = calendar.date(byAdding: .day, value: index - offset, to: interval.start) {
                        let minutes = totals[date, default: 0]
                        Button { selectedDay = date } label: {
                            Text("\(index - offset + 1)")
                                .font(.caption)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity, minHeight: cellHeight)
                                .foregroundStyle(minutes >= 60 ? Ink.paper : Ink.text)
                                .background(Ink.reportHeat[ReportRules.heatLevel(minutes: minutes)], in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
                                    selectedDay == date ? Ink.accent : today == date ? Ink.text : Color.clear, lineWidth: 2))
                                .opacity(date > today ? 0.35 : 1)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(dayLabel(date))，学习\(PracticeRules.duration(minutes))")
                        .accessibilityIdentifier("reportDay-\(index - offset + 1)")
                        .accessibilityAddTraits(selectedDay == date ? .isSelected : [])
                    }
                }
            }
            heatLegend
        }
    }

    private var heatLegend: some View {
        let labels = ["0", "<30", "<60", "<120", "120+"]
        return VStack(alignment: .leading, spacing: 6) {
            Text("每日学习分钟").font(.caption2).foregroundStyle(Ink.muted)
            HStack(spacing: 8) {
                ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                    HStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Ink.reportHeat[index])
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Ink.muted.opacity(0.35), lineWidth: 0.5))
                            .frame(width: 12, height: 12)
                        Text(label).font(.caption2).foregroundStyle(Ink.muted)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("图例：每日学习分钟，0、少于30、少于60、少于120、120以上，颜色越深学习越久")
        .accessibilityIdentifier("reportHeatLegend")
    }

    private var month: Date {
        let start = calendar.dateInterval(of: .month, for: today)?.start ?? today
        return calendar.date(byAdding: .month, value: monthOffset, to: start) ?? start
    }

    private func shiftMonth(_ amount: Int) {
        guard (-12...0).contains(monthOffset + amount) else { return }
        monthOffset += amount
        selectTodayIfVisible()
    }

    private func selectTodayIfVisible() {
        selectedDay = monthOffset == 0 ? calendar.startOfDay(for: today) : nil
    }

    private func refreshToday() {
        today = .now
        if period == .month { selectTodayIfVisible() }
    }

    private func dayLabel(_ date: Date) -> String {
        "\(calendar.component(.month, from: date))月\(calendar.component(.day, from: date))日"
    }

    /// The subject breakdown for the whole period is rendered exactly once by the caller.
    @ViewBuilder private func selectedDayReport(_ day: Date, inline: Bool) -> some View {
        let records = log.records.filter { $0.day(in: calendar) == calendar.startOfDay(for: day) }
        if inline {
            selectedDaySummary(day, records: records)
        } else {
            selectedDaySummary(day, records: records).studyCard()
        }
    }

    private func selectedDaySummary(_ day: Date, records: [StudyRecord]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(dayLabel(day)).font(.headline).accessibilityIdentifier("reportSelectedDay")
            Text(PracticeRules.duration(records.reduce(0) { $0 + $1.minutes })).font(.title2)
            if records.isEmpty { Text("当天暂无学习记录").font(.footnote).foregroundStyle(Ink.muted) }
        }
    }

    private func subjectTotals(_ records: [StudyRecord]) -> [SubjectTotal] {
        let totals = Dictionary(grouping: records, by: \.subject).mapValues { $0.reduce(0) { $0 + $1.minutes } }
        return totals.map { SubjectTotal(name: $0.key, minutes: $0.value) }.sorted { lhs, rhs in
            lhs.minutes == rhs.minutes ? lhs.name < rhs.name : lhs.minutes > rhs.minutes
        }
    }

    private func subjects(_ records: [StudyRecord], columns: Int = 1) -> some View {
        let items = subjectTotals(records)
        let total = Double(max(1, items.reduce(0) { $0 + $1.minutes }))
        return VStack(alignment: .leading, spacing: 10) {
            Text("科目时长").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 32), count: columns), spacing: 12) {
                ForEach(items) { item in
                    VStack(spacing: 8) {
                        HStack {
                            Text(item.name.isEmpty ? "未分类" : item.name)
                            Spacer()
                            Text(PracticeRules.duration(item.minutes)).foregroundStyle(Ink.muted)
                        }.frame(minHeight: columns == 2 ? 44 : 38)
                        if columns == 2 {
                            ProgressView(value: Double(item.minutes), total: total)
                                .tint(Ink.reportHeat[3])
                                .accessibilityHidden(true)
                        } else {
                            Divider()
                        }
                    }
                }
            }
        }
        .studyCard()
    }
}
