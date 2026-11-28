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

    var minutes: Int { seconds / 60 }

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
    }

    @Published private var snapshot = Snapshot()
    private let url: URL
    private(set) var loadFailed = false

    var records: [StudyRecord] { snapshot.records }
    var practice: PracticeProgress { snapshot.practice }
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        return calendar
    }

    init(url: URL = URL.applicationSupportDirectory.appending(path: "study-log.json")) {
        self.url = url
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
    }

    var dailyMinutes: [Date: Int] { totals(for: records) }
    var totalMinutes: Int { records.reduce(0) { $0 + $1.minutes } }
    var todayMinutes: Int { dailyMinutes[calendar.startOfDay(for: Date()), default: 0] }
    var todaySessionCount: Int { records.filter { calendar.isDateInToday($0.completedAt) }.count }
    var streak: Int { PracticeRules.streak(on: Date(), dailyMinutes: dailyMinutes, leave: practice.leave, calendar: calendar) }
    var availableLeave: Int { max(0, min(7, totalMinutes / 600 - practice.leave.count)) }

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
        records.reduce(into: [:]) { totals, record in
            totals[calendar.startOfDay(for: record.completedAt), default: 0] += record.minutes
        }
    }

    @discardableResult
    func save(_ record: StudyRecord, dailyGoal: Double = 4, goalHours: Double = 500) throws -> FocusSettlement {
        guard !records.contains(where: { $0.id == record.id }) else { return FocusSettlement() }
        var updated = snapshot
        var summary = FocusSettlement()
        let day = calendar.startOfDay(for: record.completedAt)
        let before = dailyMinutes
        summary.tailsBefore = PracticeRules.tails(hours: Double(practice.minutes) / 60, goal: goalHours)
        let reachedGoal = Double(before[day, default: 0] + record.minutes) >= dailyGoal * 60
        summary.reachedGoal = reachedGoal
        let priorStreak = PracticeRules.streak(on: day, dailyMinutes: before, leave: practice.leave, calendar: calendar)
        summary.gain = PracticeRules.gain(minutes: record.minutes, goalReached: reachedGoal, streak: priorStreak)
        updated.records.insert(record, at: 0)
        if summary.gain > 0 {
            let streak = PracticeRules.streak(on: day, dailyMinutes: totals(for: updated.records),
                                              leave: practice.leave, calendar: calendar)
            if reachedGoal && practice.goalRewardDay != day {
                summary.goalStones = 10
                updated.practice.goalRewardDay = day
            }
            if streak >= 2 && practice.streakRewardDay != day {
                summary.streakStones = 5
                updated.practice.streakRewardDay = day
            }
            updated.practice.minutes += summary.gain
            summary.stones = record.minutes + summary.goalStones + summary.streakStones
            updated.practice.stones += summary.stones
        }
        summary.tailsAfter = PracticeRules.tails(hours: Double(updated.practice.minutes) / 60, goal: goalHours)
        if before[day, default: 0] + record.minutes >= 5 {
            updated.practice.leave.remove(day)
            updated.practice.dimmed = false
        }
        try persist(updated)
        return summary
    }

    func plannedLeave(start: Date, days: Int, now: Date = Date()) -> [Date] {
        let today = calendar.startOfDay(for: now)
        var day = calendar.startOfDay(for: start)
        guard days > 0, days <= availableLeave,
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
        let dates = plannedLeave(start: start, days: days, now: now)
        guard !dates.isEmpty else { return false }
        var updated = snapshot
        updated.practice.leave.formUnion(dates)
        try persist(updated)
        return true
    }

    func cancelLeave(_ day: Date, now: Date = Date()) throws {
        guard day > calendar.startOfDay(for: now), practice.leave.contains(day) else { return }
        var updated = snapshot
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
        var updated = snapshot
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
        var updated = snapshot
        updated.practice.stones -= cost
        updated.practice.owned.insert(key)
        try persist(updated)
        return true
    }

    func archive(name: String, goal: String, goalHours: Double, now: Date = Date()) throws {
        var updated = snapshot
        let hours = Double(practice.minutes) / 60
        updated.practice.chapters.insert(FoxChapter(name: name, goal: goal,
            tails: PracticeRules.tails(hours: hours, goal: goalHours), hours: hours,
            startedAt: practice.startedAt, endedAt: now), at: 0)
        updated.practice.minutes = 0
        updated.practice.startedAt = now
        updated.practice.decayAnchor = nil
        updated.practice.tailsLost = 0
        updated.practice.dimmed = false
        try persist(updated)
    }

    func clear() throws {
        try persist(Snapshot(), replacingCorruptFile: true)
        loadFailed = false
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
    var finished: Bool { targetSeconds > 0 && focused >= targetSeconds }
    var waiting: Bool { interruption > warningThreshold }
    private var warningThreshold: TimeInterval { interruptionKind == .turned ? 20 : 10 }

    @discardableResult
    mutating func update(at instant: TimeInterval, presence: Presence) -> Recovery? {
        defer { lastTick = instant }
        guard let lastTick, !finished else { return nil }
        let interval = min(max(0, instant - lastTick), 1.5)
        elapsed += interval
        let recovery = presence == .present && waiting
            ? Recovery(kind: interruptionKind, seconds: Int(interruption.rounded(.down))) : nil
        switch presence {
        case .present, .unverified:
            settleInterruption()
            credit(interval)
        case .absent, .turned:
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
