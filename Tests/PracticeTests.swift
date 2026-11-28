import XCTest
@testable import NingShen

final class PracticeTests: XCTestCase {
    func testWeeklyComparisonExcludesTheRestOfLastWeek() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 23)))
        let wednesday = try XCTUnwrap(calendar.date(byAdding: .day, value: 2, to: monday))
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 3, to: monday))
        let lastMonday = try XCTUnwrap(calendar.date(byAdding: .day, value: -7, to: monday))
        let lastThursday = try XCTUnwrap(calendar.date(byAdding: .day, value: -4, to: monday))
        let comparison = ReportRules.weekComparison([monday: 20, wednesday: 30, tomorrow: 300,
                                                      lastMonday: 40, lastThursday: 400],
                                                     today: wednesday, calendar: calendar)
        XCTAssertEqual(comparison.current, 50)
        XCTAssertEqual(comparison.prior, 40)
        XCTAssertEqual([0, 1, 29, 30, 59, 60, 119, 120].map(ReportRules.heatLevel), [0, 1, 1, 2, 2, 3, 3, 4])
    }

    func testLeavePreviewMatchesSavedDatesAndSkipsAnExistingDay() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let log = StudyLog(url: url)
        let today = try XCTUnwrap(log.calendar.date(from: DateComponents(year: 2026, month: 11, day: 28)))
        let tomorrow = try XCTUnwrap(log.calendar.date(byAdding: .day, value: 1, to: today))
        let afterTomorrow = try XCTUnwrap(log.calendar.date(byAdding: .day, value: 2, to: today))
        try log.save(StudyRecord(subject: "行测", completedAt: today, seconds: 108_000, reminders: 0))
        XCTAssertTrue(try log.requestLeave(start: tomorrow, days: 1, now: today))
        XCTAssertEqual(log.plannedLeave(start: today, days: 2, now: today), [today, afterTomorrow])
        XCTAssertEqual(log.practice.leave, [tomorrow])
        XCTAssertTrue(try log.requestLeave(start: today, days: 2, now: today))
        XCTAssertEqual(log.practice.leave, [today, tomorrow, afterTomorrow])
        XCTAssertEqual(log.availableLeave, 0)
    }

    func testTailThresholdsAndBonuses() {
        XCTAssertEqual(PracticeRules.thresholds(320), [0, 20, 50, 80, 120, 160, 210, 260, 320])
        XCTAssertEqual(PracticeRules.tails(hours: 80, goal: 320), 4)
        XCTAssertEqual(PracticeRules.gain(minutes: 4, goalReached: true, streak: 14), 0)
        XCTAssertEqual(PracticeRules.gain(minutes: 25, goalReached: true, streak: 7), 29)
        XCTAssertEqual(PracticeRules.gain(minutes: 25, goalReached: true, streak: 14), 30)
    }

    func testLegacyRecordSurvivesUpgradeAndSettlementDoesNotRepeatRewards() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let old = StudyRecord(subject: "数学", completedAt: .now, seconds: 300, reminders: 1)
        let originalFields: Set<String> = ["id", "subject", "completedAt", "seconds", "reminders"]
        let data = try JSONEncoder().encode([old])
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        XCTAssertEqual(Set(try XCTUnwrap(payload.first).keys), originalFields)
        try data.write(to: url)

        let log = StudyLog(url: url)
        XCTAssertEqual(log.todayMinutes, 5)
        let record = StudyRecord(subject: "英语", completedAt: .now, seconds: 600, reminders: 0)
        XCTAssertEqual(try log.save(record, dailyGoal: 0.25).stones, 20)
        _ = try log.save(record, dailyGoal: 0.25)
        let reloaded = StudyLog(url: url)
        XCTAssertEqual(reloaded.records.map(\.id), [record.id, old.id])
        XCTAssertEqual(reloaded.practice.minutes, 11)
        XCTAssertEqual(reloaded.practice.stones, 320)
        XCTAssertTrue(try reloaded.purchase("蒲团:bamboo", cost: 300))
        XCTAssertFalse(try reloaded.purchase("蒲团:bamboo", cost: 300))
        XCTAssertEqual(StudyLog(url: url).practice.stones, 20)
    }

    func testLeaveSkipsIdleDaysAndCanBeCancelledOrRefunded() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let log = StudyLog(url: url)
        let noon = try XCTUnwrap(log.calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12)))
        _ = try log.save(StudyRecord(subject: "行测", completedAt: noon, seconds: 36_000, reminders: 0))
        XCTAssertEqual(log.availableLeave, 1)
        let tomorrow = try XCTUnwrap(log.calendar.date(byAdding: .day, value: 1, to: noon))
        XCTAssertTrue(try log.requestLeave(start: tomorrow, days: 1, now: noon))
        XCTAssertEqual(log.availableLeave, 0)
        try log.cancelLeave(log.calendar.startOfDay(for: tomorrow), now: noon)
        XCTAssertEqual(log.availableLeave, 1)
        XCTAssertTrue(try log.requestLeave(start: tomorrow, days: 1, now: noon))
        _ = try log.save(StudyRecord(subject: "行测", completedAt: tomorrow, seconds: 300, reminders: 0))
        XCTAssertTrue(log.practice.leave.isEmpty)
        XCTAssertEqual(log.availableLeave, 1)
    }

    func testUnverifiedSamplesResumeTimerWithoutFalsePositive() {
        var clock = FocusClock(targetSeconds: 0)
        clock.update(at: 0, presence: .present)
        for time in 1...12 { clock.update(at: Double(time), presence: .absent) }
        XCTAssertTrue(clock.waiting)
        for time in 13...50 { clock.update(at: Double(time), presence: .unverified) }
        XCTAssertFalse(clock.waiting)
        XCTAssertFalse(clock.finished)
        XCTAssertEqual(clock.displayedSeconds, 48)
        XCTAssertEqual(clock.reminders, 0)
    }

    func testFalseAlarmAndBackgroundDoNotDoubleCountTime() {
        var clock = FocusClock(targetSeconds: 120)
        clock.update(at: 0, presence: .present)
        for time in 1...31 { clock.update(at: Double(time), presence: .absent) }
        XCTAssertTrue(clock.showReminder)
        clock.markFalseAlarm()
        XCTAssertEqual(clock.focused, 31)
        XCTAssertEqual(clock.reminders, 0)
        clock.pause()
        clock.recordSwitch()
        clock.update(at: 120, presence: .present)
        clock.update(at: 121, presence: .present)
        XCTAssertEqual(clock.focused, 32)
        XCTAssertEqual(clock.switches, 1)
    }

    func testReminderCooldownUsesActiveTimeAndStillRecordsSuppressedEpisodes() {
        var clock = FocusClock(targetSeconds: 0)
        clock.update(at: 0, presence: .present)
        for time in 1...31 { clock.update(at: Double(time), presence: .absent) }
        XCTAssertTrue(clock.showReminder)
        clock.update(at: 32, presence: .present)
        clock.pause()
        clock.recordSwitch()

        clock.update(at: 400, presence: .present)
        for time in 401...441 { clock.update(at: Double(time), presence: .turned) }
        XCTAssertTrue(clock.waiting)
        XCTAssertFalse(clock.showReminder)
        clock.update(at: 442, presence: .present)
        XCTAssertEqual(clock.reminders, 2)
        XCTAssertEqual(clock.distractionSeconds, 72)
        XCTAssertEqual(clock.switches, 1)

        for time in 443...488 { clock.update(at: Double(time), presence: .present) }
        for time in 489...519 { clock.update(at: Double(time), presence: .absent) }
        XCTAssertTrue(clock.showReminder)
        clock.update(at: 520, presence: .present)
        XCTAssertEqual(clock.reminders, 3)
        XCTAssertEqual(clock.distractionSeconds, 103)
    }

    func testPresenceQualityAndYaw() {
        var quality = PresenceQuality()
        for _ in 0..<7 { XCTAssertEqual(quality.update(nil), .good) }
        XCTAssertEqual(quality.update(nil), .stalled)
        XCTAssertEqual(quality.update(true), .good)
        var yaw = YawBaseline()
        for _ in 0..<15 { XCTAssertFalse(yaw.turned(yaw: 12)) }
        XCTAssertFalse(yaw.turned(yaw: 52))
        XCTAssertTrue(yaw.turned(yaw: 53))
    }

    func testDecayOnlyLosesEachTailOnceAndArchivePreservesStudyHistory() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let log = StudyLog(url: url)
        let day = try XCTUnwrap(log.calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12)))
        let record = StudyRecord(subject: "数学", completedAt: day, seconds: 36_000, reminders: 0)
        _ = try log.save(record, goalHours: 160)
        XCTAssertEqual(PracticeRules.tails(hours: Double(log.practice.minutes) / 60, goal: 160), 2)
        let future = try XCTUnwrap(log.calendar.date(byAdding: .day, value: 8, to: day))
        try log.checkDecay(goalHours: 160, now: future)
        try log.checkDecay(goalHours: 160, now: future)
        XCTAssertEqual(log.practice.tailsLost, 1)
        XCTAssertTrue(log.practice.dimmed)
        XCTAssertEqual(log.practice.minutes, 0)
        let stones = log.practice.stones
        try log.archive(name: "阿凝", goal: "考公", goalHours: 160, now: future)
        let reopened = StudyLog(url: url)
        XCTAssertEqual(reopened.records.map(\.id), [record.id])
        XCTAssertEqual(reopened.practice.chapters.first?.goal, "考公")
        XCTAssertEqual(reopened.practice.stones, stones)
        XCTAssertFalse(reopened.practice.dimmed)
    }

    func testUnseenAndFlickerAreUntrusted() {
        var unseen = PresenceQuality()
        for _ in 0..<19 { XCTAssertEqual(unseen.update(false), .good) }
        XCTAssertEqual(unseen.update(false), .unseen)
        XCTAssertEqual(unseen.update(true), .good)
        var flicker = PresenceQuality()
        for index in 0..<29 { XCTAssertEqual(flicker.update(index.isMultiple(of: 2)), .good) }
        XCTAssertEqual(flicker.update(false), .flicker)
    }

    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
    }
}
