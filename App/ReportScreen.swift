import SwiftUI

enum ReportRules {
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

    @ObservedObject var log: StudyLog
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @State private var period = Period.day
    @State private var month = Date()
    @State private var selectedDay: Date? = Date()
    private let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
    private var calendar: Calendar { log.calendar }

    var body: some View {
        let selection = currentInterval
        let records = log.records.filter { selection.contains($0.completedAt) && $0.completedAt < selection.end }
        return StudyPage("学习报告", detail: true) {
            periodTabs
            if log.loadFailed {
                Text("暂时读不到学习记录。").studyCard()
            } else {
                if period == .day {
                    if records.isEmpty { emptyReport }
                    else { summary(records) }
                }
                if period == .day && horizontalSize == .regular && !records.isEmpty {
                    Text("今天的专注").font(.headline)
                    ForEach(records) { record in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.subject).fontWeight(.medium)
                                Text(record.completedAt.formatted(date: .omitted, time: .shortened))
                                    .font(.footnote).foregroundStyle(Ink.muted)
                            }
                            Spacer()
                            Text(PracticeRules.duration(record.minutes))
                        }
                        .studyCard()
                    }
                }
                if period == .week {
                    if records.isEmpty { emptyReport }
                    weekChart(selection)
                }
                if period == .month {
                    monthChart(selection, minutes: records.reduce(0) { $0 + $1.minutes })
                    if let day = selectedDay, selection.contains(day), day < selection.end {
                        selectedDayReport(day)
                    }
                }
                if !records.isEmpty || period == .month { subjects(records) }
                Text("连续打卡 \(log.streak) 天").font(.subheadline).studyCard()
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
        let date = period == .month ? month : Date()
        return calendar.dateInterval(of: component, for: date) ?? DateInterval(start: date, duration: 0)
    }

    private func summary(_ records: [StudyRecord]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("今天有效学习").font(.subheadline).foregroundStyle(Ink.muted)
            Text(PracticeRules.duration(records.reduce(0) { $0 + $1.minutes }))
                .font(.system(size: 36, weight: .light)).monospacedDigit()
            Text("专注 \(records.count) 次 · 走神 \(records.reduce(0) { $0 + $1.reminders }) 次")
                .font(.subheadline).foregroundStyle(Ink.muted)
        }
        .studyCard()
    }

    private func weekChart(_ interval: DateInterval) -> some View {
        let totals = log.dailyMinutes
        let values = (0..<7).map { index in
            calendar.date(byAdding: .day, value: index, to: interval.start).map { totals[$0, default: 0] } ?? 0
        }
        let peak = max(values.max() ?? 0, 1)
        let comparison = ReportRules.weekComparison(totals, today: Date(), calendar: calendar)
        let todayIndex = max(0, calendar.dateComponents([.day], from: interval.start,
                                                        to: calendar.startOfDay(for: Date())).day ?? 0)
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
                            .frame(height: 140 * CGFloat(values[index]) / CGFloat(peak))
                        Text(weekdays[index]).font(.caption)
                        Text(index == todayIndex ? "今天" : " ").font(.system(size: 10))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("星期\(weekdays[index])，\(PracticeRules.duration(values[index]))")
                }
            }
            Text(comparison.prior == 0 ? "上周同期没有记录" : comparison.current == comparison.prior ? "和上周同期持平" :
                 "比上周同期\(comparison.current > comparison.prior ? "多" : "少") \(PracticeRules.duration(abs(comparison.current - comparison.prior)))")
                .font(.footnote).foregroundStyle(Ink.muted)
        }
        .studyCard()
    }

    private func monthChart(_ interval: DateInterval, minutes: Int) -> some View {
        let totals = log.dailyMinutes
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        let offset = (calendar.component(.weekday, from: interval.start) + 5) % 7
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 0
        let today = calendar.startOfDay(for: Date())
        let studiedDays = totals.keys.filter { interval.contains($0) && $0 < interval.end && totals[$0, default: 0] > 0 }.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { shiftMonth(-1) } label: {
                    Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44)
                }.accessibilityLabel("上个月")
                .disabled(monthDistance <= -12)
                Spacer()
                Text(month.formatted(.dateTime.year().month().locale(Locale(identifier: "zh_CN")))).fontWeight(.medium)
                Spacer()
                Button { shiftMonth(1) } label: {
                    Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44)
                }.accessibilityLabel("下个月")
                .disabled(calendar.isDate(month, equalTo: Date(), toGranularity: .month))
            }
            Text(PracticeRules.duration(minutes)).font(.system(size: 36, weight: .light))
            Text("学习 \(studiedDays) 天").font(.footnote).foregroundStyle(Ink.muted)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(weekdays, id: \.self) { Text($0).font(.caption).foregroundStyle(Ink.muted) }
                ForEach(0..<(count + offset), id: \.self) { index in
                    if index < offset {
                        Color.clear.frame(height: 36)
                    } else if let date = calendar.date(byAdding: .day, value: index - offset, to: interval.start) {
                        let minutes = totals[date, default: 0]
                        Button { selectedDay = date } label: {
                            Text("\(index - offset + 1)")
                                .font(.caption)
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .foregroundStyle(minutes >= 60 ? Ink.paper : Ink.text)
                                .background(Ink.reportHeat[ReportRules.heatLevel(minutes: minutes)], in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
                                    selectedDay == date ? Ink.accent : today == date ? Ink.text : Color.clear, lineWidth: 2))
                                .opacity(date > today ? 0.35 : 1)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(date.formatted(date: .abbreviated, time: .omitted))，\(PracticeRules.duration(minutes))")
                    }
                }
            }
        }
        .studyCard()
    }

    private var monthDistance: Int {
        let current = calendar.dateInterval(of: .month, for: Date())?.start ?? Date()
        let shown = calendar.dateInterval(of: .month, for: month)?.start ?? month
        return calendar.dateComponents([.month], from: current, to: shown).month ?? 0
    }

    private func shiftMonth(_ amount: Int) {
        guard (-12...0).contains(monthDistance + amount),
              let next = calendar.date(byAdding: .month, value: amount, to: month) else { return }
        month = next
        selectTodayIfVisible()
    }

    private func selectTodayIfVisible() {
        let today = Date()
        selectedDay = calendar.isDate(month, equalTo: today, toGranularity: .month) ? calendar.startOfDay(for: today) : nil
    }

    @ViewBuilder private func selectedDayReport(_ day: Date) -> some View {
        let records = log.records.filter { calendar.isDate($0.completedAt, inSameDayAs: day) }
        VStack(alignment: .leading, spacing: 8) {
            Text(day.formatted(.dateTime.month().day().locale(Locale(identifier: "zh_CN")))).font(.headline)
            Text(PracticeRules.duration(records.reduce(0) { $0 + $1.minutes })).font(.title2)
            if records.isEmpty { Text("当天暂无学习记录").font(.footnote).foregroundStyle(Ink.muted) }
        }
        .studyCard()
        if !records.isEmpty { subjects(records) }
    }

    private func subjects(_ records: [StudyRecord]) -> some View {
        let totals = Dictionary(grouping: records, by: \.subject).mapValues { $0.reduce(0) { $0 + $1.minutes } }
        let names = totals.keys.sorted { lhs, rhs in
            totals[lhs] == totals[rhs] ? lhs < rhs : totals[lhs, default: 0] > totals[rhs, default: 0]
        }
        return VStack(alignment: .leading, spacing: 10) {
            Text("科目时长").font(.headline)
            ForEach(names, id: \.self) { name in
                HStack {
                    Text(name.isEmpty ? "未分类" : name)
                    Spacer()
                    Text(PracticeRules.duration(totals[name, default: 0]))
                        .foregroundStyle(Ink.muted)
                }.frame(minHeight: 38)
            }
        }
        .studyCard()
    }
}
