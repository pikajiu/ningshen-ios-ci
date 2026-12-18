import Foundation
import Combine

struct StudyRecord: Codable, Identifiable {
    var id = UUID()
    let subject: String
    let completedAt: Date
    let seconds: Int
    let reminders: Int
    var switches: Int? = nil
    var distractionSeconds: Int? = nil
    var studyDay: DateComponents? = nil

    var minutes: Int { seconds / 60 }

    func day(in calendar: Calendar) -> Date {
        let date = studyDay.flatMap { calendar.date(from: $0) } ?? completedAt
        return calendar.startOfDay(for: date)
    }

    static func duration(_ seconds: Int) -> String {
        seconds < 60 ? "\(seconds) 秒" : "\(seconds / 60) 分 \(seconds % 60) 秒"
    }
}

struct FocusPlan: Identifiable {
    var id = UUID()
    let subject: String
    let minutes: Int
    let cameraEnabled: Bool
}

final class StudyLog: ObservableObject {
    private struct Snapshot: Codable {
        var records: [StudyRecord] = []
        var practice = PracticeProgress()
        var timeZoneIdentifier: String?
    }

    @Published private var snapshot = Snapshot()
    private let url: URL
    private let fixedTimeZone: TimeZone?
    private(set) var loadFailed = false

    var records: [StudyRecord] { snapshot.records }
    var practice: PracticeProgress { editableSnapshot().practice }
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = fixedTimeZone ?? .current
        return calendar
    }

    init(url: URL = URL.applicationSupportDirectory.appending(path: "study-log.json"), timeZone: TimeZone? = nil) {
        self.url = url
        fixedTimeZone = timeZone
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            if let saved = try? decoder.decode(Snapshot.self, from: data) {
                snapshot = saved
            } else {
                snapshot.records = try decoder.decode([StudyRecord].self, from: data)
            }
        } catch {
            loadFailed = true
        }
        if !loadFailed && (snapshot.timeZoneIdentifier == nil || records.contains { $0.studyDay == nil }) {
            let originalCalendar = calendarWithStoredTimeZone
            var migrated = editableSnapshot()
            for index in migrated.records.indices where migrated.records[index].studyDay == nil {
                migrated.records[index].studyDay = originalCalendar.dateComponents([.year, .month, .day],
                                                                                   from: migrated.records[index].completedAt)
            }
            snapshot = migrated
            try? persist(migrated)
        }
    }

    var dailyMinutes: [Date: Int] { totals(for: records) }
    var totalMinutes: Int { records.reduce(0) { $0 + $1.minutes } }
    var todayMinutes: Int { dailyMinutes[calendar.startOfDay(for: Date()), default: 0] }
    var todaySessionCount: Int {
        let today = calendar.startOfDay(for: .now)
        return records.reduce(0) { $0 + ($1.day(in: calendar) == today ? 1 : 0) }
    }
    var streak: Int { PracticeRules.streak(on: Date(), dailyMinutes: dailyMinutes, leave: practice.leave, calendar: calendar) }
    var availableLeave: Int { max(0, min(7, totalMinutes / 600 - practice.leave.count)) }

    func unlockedTails(goalHours: Double) -> Int {
        let current = PracticeRules.tails(hours: Double(practice.minutes) / 60, goal: goalHours)
        return max(current, practice.chapters.map(\.tails).max() ?? 1)
    }

    func studyDays(through date: Date = .now) -> Int {
        let lastDay = calendar.startOfDay(for: date)
        return dailyMinutes.reduce(into: 0) { count, day in
            if day.key <= lastDay && day.value >= 5 { count += 1 }
        }
    }

    func examPace(goalHours: Double, days: Int) -> String {
        let remaining = max(0, goalHours * 60 - Double(practice.minutes))
        if remaining == 0 { return "九尾已满，安心备考" }
        guard days > 0 else { return "考试日期已到，慢慢修行，不急。" }
        let today = calendar.startOfDay(for: Date())
        let totals = dailyMinutes
        let lastSeven = (0..<7).reduce(0) { sum, offset in
            sum + (calendar.date(byAdding: .day, value: -offset, to: today).map { totals[$0, default: 0] } ?? 0)
        }
        let average = Double(lastSeven) / 7
        if average >= 3 && average * Double(days) >= remaining {
            return "按最近每天 \(PracticeRules.duration(Int(average.rounded())))，考前能修满九尾"
        }
        return "考前修满九尾，每天要学 \(PracticeRules.duration(Int((remaining / Double(days)).rounded())))"
    }

    private func totals(for records: [StudyRecord]) -> [Date: Int] {
        let calendar = self.calendar
        return records.reduce(into: [:]) { totals, record in
            totals[record.day(in: calendar), default: 0] += record.minutes
        }
    }

    @discardableResult
    func save(_ record: StudyRecord, dailyGoal: Double = 4, goalHours: Double = 500) throws -> FocusSettlement {
        guard !records.contains(where: { $0.id == record.id }) else { return FocusSettlement() }
        var updated = editableSnapshot()
        var record = record
        let calendar = self.calendar
        if record.studyDay == nil {
            record.studyDay = calendar.dateComponents([.year, .month, .day], from: record.completedAt)
        }
        var summary = FocusSettlement()
        let day = record.day(in: calendar)
        let before = dailyMinutes
        let practiceBefore = updated.practice
        summary.tailsBefore = PracticeRules.tails(hours: Double(practiceBefore.minutes) / 60, goal: goalHours)
        var after = before
        after[day, default: 0] += record.minutes
        let dailyTotal = after[day, default: 0]
        let reachedGoal = Double(dailyTotal) >= dailyGoal * 60
        summary.reachedGoal = reachedGoal
        let priorStreak = PracticeRules.streak(on: day, dailyMinutes: before, leave: practiceBefore.leave, calendar: calendar)
        summary.gain = PracticeRules.gain(minutes: record.minutes, goalReached: reachedGoal, streak: priorStreak)
        summary.streakDays = PracticeRules.streak(on: day, dailyMinutes: after, leave: practiceBefore.leave, calendar: calendar)
        updated.records.insert(record, at: 0)
        if summary.gain > 0 {
            if reachedGoal && practiceBefore.goalRewardDay != day {
                summary.goalStones = 10
                updated.practice.goalRewardDay = day
            }
            if summary.streakDays >= 2 && practiceBefore.streakRewardDay != day {
                summary.streakStones = 5
                updated.practice.streakRewardDay = day
            }
            updated.practice.minutes += summary.gain
            summary.stones = record.minutes + summary.goalStones + summary.streakStones
            updated.practice.stones += summary.stones
        }
        summary.tailsAfter = PracticeRules.tails(hours: Double(updated.practice.minutes) / 60, goal: goalHours)
        if dailyTotal >= 5 { updated.practice.leave.remove(day) }
        updated.practice.dimmed = false
        try persist(updated)
        return summary
    }

    func plannedLeave(start: Date, days: Int, now: Date = Date()) -> [Date] {
        let today = calendar.startOfDay(for: now)
        var day = calendar.startOfDay(for: start)
        guard (1...7).contains(days),
              day == today || day == calendar.date(byAdding: .day, value: 1, to: today) else { return [] }
        var result: [Date] = []
        while result.count < days {
            if !practice.leave.contains(day) { result.append(day) }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return [] }
            day = next
        }
        return result
    }

    func requestLeave(start: Date, days: Int, now: Date = Date()) throws -> Bool {
        guard days <= availableLeave else { return false }
        let dates = plannedLeave(start: start, days: days, now: now)
        guard !dates.isEmpty else { return false }
        var updated = editableSnapshot()
        updated.practice.leave.formUnion(dates)
        updated.practice.leave.subtract(refundableLeave(updated.practice.leave, through: now))
        try persist(updated)
        return true
    }

    func refundStudiedLeave(through date: Date = .now) throws {
        var updated = editableSnapshot()
        let refunded = refundableLeave(updated.practice.leave, through: date)
        guard !refunded.isEmpty else { return }
        updated.practice.leave.subtract(refunded)
        try persist(updated)
    }

    private func refundableLeave(_ leave: Set<Date>, through date: Date) -> Set<Date> {
        guard !leave.isEmpty else { return [] }
        let today = calendar.startOfDay(for: date)
        let totals = dailyMinutes
        return leave.filter { $0 <= today && totals[$0, default: 0] >= 5 }
    }

    func cancelLeave(_ day: Date, now: Date = Date()) throws {
        guard day > calendar.startOfDay(for: now), practice.leave.contains(day) else { return }
        var updated = editableSnapshot()
        updated.practice.leave.remove(day)
        try persist(updated)
    }

    func checkDecay(goalHours: Double, now: Date = Date()) throws {
        let today = calendar.startOfDay(for: now)
        guard let last = dailyMinutes.filter({ $0.key <= today && $0.value >= 5 }).keys.max(),
              let gap = calendar.dateComponents([.day], from: last, to: today).day else { return }
        let excused = practice.leave.filter { $0 > last && $0 < today }.count
        let idle = max(0, gap - 1 - excused)
        let loss = idle / 7
        let dimmed = idle >= 3
        let previousLoss = practice.decayAnchor == last ? practice.tailsLost : 0
        guard practice.decayAnchor != last || dimmed != practice.dimmed || loss > previousLoss else { return }
        var updated = editableSnapshot()
        updated.practice.decayAnchor = last
        updated.practice.dimmed = dimmed
        updated.practice.tailsLost = max(previousLoss, loss)
        let current = PracticeRules.tails(hours: Double(practice.minutes) / 60, goal: goalHours)
        if loss > previousLoss && current > 1 {
            let remaining = max(1, current - (loss - previousLoss))
            updated.practice.minutes = Int((PracticeRules.thresholds(goalHours)[remaining - 1] * 60).rounded())
        }
        try persist(updated)
    }

    func purchase(_ key: String, cost: Int) throws -> Bool {
        guard cost >= 0, cost <= practice.stones, !practice.owned.contains(key) else { return false }
        var updated = editableSnapshot()
        updated.practice.stones -= cost
        updated.practice.owned.insert(key)
        try persist(updated)
        return true
    }

    func archive(name: String, goal: String, goalHours: Double, now: Date = Date()) throws {
        var updated = editableSnapshot()
        let hours = Double(updated.practice.minutes) / 60
        let today = PracticeRules.dayKey(for: now, calendar: calendar)
        updated.practice.chapters.insert(FoxChapter(name: name, goal: goal,
            tails: PracticeRules.tails(hours: hours, goal: goalHours), hours: hours,
            startedAt: updated.practice.startedAt, endedAt: now,
            goalHours: goalHours, startDay: updated.practice.startedDay, endDay: today), at: 0)
        updated.practice.minutes = 0
        updated.practice.startedAt = now
        updated.practice.startedDay = today
        updated.practice.decayAnchor = nil
        updated.practice.tailsLost = 0
        updated.practice.dimmed = false
        try persist(updated)
    }

    func clear() throws {
        try persist(Snapshot(timeZoneIdentifier: calendar.timeZone.identifier), replacingCorruptFile: true)
        loadFailed = false
    }

    func setPracticeStart(on date: Date) throws {
        var updated = editableSnapshot()
        updated.practice.startedAt = date
        updated.practice.startedDay = PracticeRules.dayKey(for: date, calendar: calendar)
        try persist(updated)
    }

    private var calendarWithStoredTimeZone: Calendar {
        var original = calendar
        if let stored = snapshot.timeZoneIdentifier, let zone = TimeZone(identifier: stored) {
            original.timeZone = zone
        }
        return original
    }

    // Practice dates represent calendar days. Recreate their local midnight when the system time zone changes.
    private func editableSnapshot() -> Snapshot {
        var updated = snapshot
        let calendar = self.calendar
        updated.timeZoneIdentifier = calendar.timeZone.identifier
        let original = calendarWithStoredTimeZone
        if updated.practice.startedDay == nil {
            updated.practice.startedDay = PracticeRules.dayKey(for: updated.practice.startedAt, calendar: original)
        }
        guard original.timeZone != calendar.timeZone else { return updated }
        func localMidnight(_ date: Date) -> Date {
            calendar.date(from: original.dateComponents([.year, .month, .day], from: date)) ?? date
        }
        updated.practice.leave = Set(updated.practice.leave.map(localMidnight))
        updated.practice.goalRewardDay = updated.practice.goalRewardDay.map(localMidnight)
        updated.practice.streakRewardDay = updated.practice.streakRewardDay.map(localMidnight)
        updated.practice.decayAnchor = updated.practice.decayAnchor.map(localMidnight)
        return updated
    }

    private func persist(_ updated: Snapshot, replacingCorruptFile: Bool = false) throws {
        guard !loadFailed || replacingCorruptFile else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: url, options: .atomic)
        snapshot = updated
    }
}

struct FocusClock {
    enum Presence: Equatable {
        case unverified, present, absent, turned
    }

    struct Recovery: Equatable {
        let kind: Presence
        let seconds: Int
    }

    let targetSeconds: TimeInterval
    private(set) var focused: TimeInterval = 0
    private(set) var reminders = 0
    private(set) var switches = 0
    private(set) var distractionSeconds: TimeInterval = 0
    private(set) var interruption: TimeInterval = 0
    private(set) var interruptionKind: Presence = .unverified
    private(set) var showReminder = false
    private var wasCounted = false
    private var elapsed: TimeInterval = 0
    private var lastReminder: TimeInterval?
    private var lastTick: TimeInterval?

    init(targetSeconds: TimeInterval) { self.targetSeconds = targetSeconds }

    var displayedSeconds: Int { targetSeconds == 0 ? Int(focused) : max(0, Int(ceil(targetSeconds - focused))) }
    var remainingSeconds: TimeInterval { targetSeconds == 0 ? 0 : max(0, targetSeconds - focused) }
    var finished: Bool { targetSeconds > 0 && focused >= targetSeconds }
    var waiting: Bool { interruption > warningThreshold }
    private var warningThreshold: TimeInterval { interruptionKind == .turned ? 20 : 10 }

    @discardableResult
    mutating func update(at instant: TimeInterval, presence: Presence) -> Recovery? {
        defer { lastTick = instant }
        guard let lastTick, !finished else { return nil }
        let interval = min(max(0, instant - lastTick), 1.5)
        elapsed += interval
        let isPresent = presence == .present || presence == .turned
        let recovery = isPresent && waiting
            ? Recovery(kind: interruptionKind, seconds: Int(interruption.rounded(.down))) : nil
        switch presence {
        case .present, .turned, .unverified:
            settleInterruption()
            credit(interval)
        case .absent:
            if interruptionKind != presence { settleInterruption() }
            interruptionKind = presence
            credit(min(interval, max(0, warningThreshold - interruption)))
            interruption += interval
            if interruption > warningThreshold + 20 && !wasCounted {
                wasCounted = true
                if lastReminder.map({ elapsed - $0 >= 120 }) ?? true {
                    lastReminder = elapsed
                    showReminder = true
                }
            }
        }
        return recovery
    }

    mutating func pause() {
        lastTick = nil
        settleInterruption()
    }

    mutating func recordSwitch() { switches += 1 }

    /// 后台/熄屏继续计时模式：按经过时间补算有效时长，清除未结算的离座状态且不记切屏。
    mutating func advanceInBackground(seconds: TimeInterval) {
        let delta = max(0, seconds)
        lastTick = nil
        interruption = 0
        interruptionKind = .unverified
        wasCounted = false
        showReminder = false
        guard delta > 0, !finished else { return }
        elapsed += delta
        credit(delta)
    }

    mutating func dismissReminder() { showReminder = false }

    mutating func markFalseAlarm() {
        credit(max(0, interruption - warningThreshold))
        wasCounted = false
        settleInterruption()
    }

    private mutating func credit(_ seconds: TimeInterval) {
        focused += targetSeconds == 0 ? seconds : min(seconds, targetSeconds - focused)
    }

    private mutating func settleInterruption() {
        if wasCounted {
            reminders += 1
            distractionSeconds += interruption
        }
        interruption = 0
        interruptionKind = .unverified
        wasCounted = false
        showReminder = false
    }
}
