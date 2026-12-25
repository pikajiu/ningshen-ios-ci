import Foundation

struct CompanionWidgetSnapshot: Codable, Equatable {
    var paired = false
    var partnerNickname = ""
    var partnerState = "offline"
    var partnerCoat = "snow"
    var partnerTails = 1
    var partnerElapsed = 0
    var partnerUpdatedAtMs: Int64 = 0
    var entitlementStatus = "none"
    var sharingEnabled = true

    func isStale(on now: Date) -> Bool {
        guard partnerUpdatedAtMs > 0 else { return true }
        let nowMs = Int64(now.timeIntervalSince1970 * 1000)
        return (nowMs - partnerUpdatedAtMs) > 120_000
    }

    func displayStatus(on now: Date) -> String {
        guard paired else { return "邀熟人并坐" }
        if entitlementStatus == "dormant" || partnerState == "dormant" {
            return "权益已休眠"
        }
        if isStale(on: now) || partnerState == "offline" {
            return "当前离线"
        }
        switch partnerState {
        case "focusing":
            let mins = max(0, partnerElapsed / 60)
            return mins > 0 ? "专注中 · \(mins)分" : "正在专注"
        case "paused":
            return "暂离案前"
        case "finished":
            return "本轮已完成"
        default:
            return "案前准备中"
        }
    }
}

struct FocusWidgetSnapshot: Codable, Equatable {
    static let kind = "NingShenFocus"
    static let launchURL = URL(string: "ningshen://focus")
    static let companionLaunchURL = URL(string: "ningshen://companion")
    private static let filename = "focus-widget.json"

    var minutes = 0
    var tails = 1
    var name = "阿凝"
    var date = Date()
    var studyDay: DateComponents? = nil
    var companion: CompanionWidgetSnapshot? = nil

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
