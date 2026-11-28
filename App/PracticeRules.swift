import Foundation

enum PracticeRules {
    static let names = ["一尾", "二尾", "三尾", "四尾", "五尾", "六尾", "七尾", "八尾", "九尾"]

    static func thresholds(_ goal: Double) -> [Double] {
        var cumulative = 0
        return [0] + [2, 3, 3, 4, 4, 5, 5, 6].map { weight in
            cumulative += weight
            return (Double(cumulative) * goal / 32 * 10).rounded() / 10
        }
    }

    static func tails(hours: Double, goal: Double) -> Int {
        max(1, thresholds(goal).lastIndex(where: { $0 <= hours }).map { $0 + 1 } ?? 1)
    }

    static func nextTailDate(hours: Double, goal: Double, dailyGoal: Double, from date: Date,
                             calendar: Calendar) -> Date? {
        let count = tails(hours: hours, goal: goal)
        guard count < 9, dailyGoal > 0, dailyGoal.isFinite else { return nil }
        let remaining = max(0, thresholds(goal)[count] - hours)
        guard let days = Int(exactly: ceil(remaining / dailyGoal)) else { return nil }
        return calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: date))
    }

    static func dayKey(for date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func date(forDayKey key: String, calendar: Calendar) -> Date? {
        let fields = key.split(separator: "-").compactMap { Int($0) }
        guard fields.count == 3,
              let date = calendar.date(from: DateComponents(year: fields[0], month: fields[1], day: fields[2])),
              dayKey(for: date, calendar: calendar) == key else { return nil }
        return date
    }

    static func canArchive(tails: Int, examDate: Date?, on date: Date, calendar: Calendar) -> Bool {
        tails == 9 || examDate.map { calendar.startOfDay(for: $0) < calendar.startOfDay(for: date) } == true
    }

    static func examGoalHours(on date: Date, examDate: Date, dailyHours: Double, calendar: Calendar) -> Double {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: examDate)).day ?? 1
        return Double(max(1, days)) * dailyHours
    }

    static func gain(minutes: Int, goalReached: Bool, streak: Int) -> Int {
        guard minutes >= 5 else { return 0 }
        let dailyBonus = goalReached ? 10 : 0
        let streakBonus = streak >= 14 ? 10 : streak >= 7 ? 5 : 0
        return (minutes * (100 + dailyBonus + streakBonus) + 50) / 100
    }

    static func duration(_ minutes: Int) -> String {
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours == 0 { return "\(remainder) 分钟" }
        if remainder == 0 { return "\(hours) 小时" }
        return "\(hours) 小时 \(remainder) 分"
    }

    static func checkInShareText(foxName: String, minutes: Int, streak: Int) -> String {
        let streakText = streak >= 2 ? "，已连续打卡 \(streak) 天" : ""
        return "今天和白狐\(foxName)一起在凝神专注了 \(duration(minutes))\(streakText)。"
    }

    static func streak(on date: Date, dailyMinutes: [Date: Int], leave: Set<Date>,
                       calendar: Calendar) -> Int {
        let today = calendar.startOfDay(for: date)
        let studied = Set(dailyMinutes.keys.filter { dailyMinutes[$0, default: 0] >= 5 && $0 <= today })
        guard let earliest = studied.min() else { return 0 }
        var day = studied.contains(today) ? today : calendar.date(byAdding: .day, value: -1, to: today)!
        var count = 0
        while day >= earliest {
            if studied.contains(day) { count += 1 }
            else if !leave.contains(day) { break }
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = yesterday
        }
        return count
    }
}

struct FoxChapter: Codable, Identifiable {
    var id = UUID()
    let name: String
    let goal: String
    let tails: Int
    let hours: Double
    let startedAt: Date
    let endedAt: Date
    var goalHours: Double? = nil
    var startDay: String? = nil
    var endDay: String? = nil
}

struct PracticeProgress: Codable {
    var minutes = 0
    var stones = 300
    var owned: Set<String> = []
    var goalRewardDay: Date?
    var streakRewardDay: Date?
    var leave: Set<Date> = []
    var chapters: [FoxChapter] = []
    var startedAt = Date()
    var startedDay: String?
    var decayAnchor: Date?
    var tailsLost = 0
    var dimmed = false
}

struct FocusSettlement: Equatable {
    var reachedGoal = false
    var gain = 0
    var stones = 0
    var goalStones = 0
    var streakStones = 0
    var streakDays = 0
    var tailsBefore = 1
    var tailsAfter = 1
}
