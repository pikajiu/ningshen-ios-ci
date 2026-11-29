import Foundation

struct FocusWidgetSnapshot: Codable, Equatable {
    static let kind = "NingShenFocus"
    static let launchURL = URL(string: "ningshen://focus")
    private static let filename = "focus-widget.json"

    var minutes = 0
    var tails = 1
    var name = "阿凝"
    var date = Date()
    var studyDay: DateComponents? = nil

    static func load(from fileURL: URL? = nil) -> Self {
        guard let url = fileURL ?? Self.url, let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return snapshot
    }

    func publish(to fileURL: URL? = nil) -> Bool {
        guard let url = fileURL ?? Self.url, self != Self.load(from: url),
              let data = try? JSONEncoder().encode(self) else { return false }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch { return false }
    }

    static var containerURL: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "NingShenAppGroup") as? String,
              group.hasPrefix("group.") else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    private static var url: URL? { containerURL?.appendingPathComponent(filename) }

    func studyTime(on day: Date, calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let recordedDay = studyDay.flatMap { gregorian.date(from: $0) } ?? date
        guard calendar.isDate(day, inSameDayAs: recordedDay), minutes > 0 else { return "还没开始" }
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours == 0 { return "\(remainder)分" }
        return remainder == 0 ? "\(hours)小时" : "\(hours)小时\(remainder)分"
    }
}
