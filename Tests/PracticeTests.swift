import AVFoundation
#if canImport(SwiftUI)
import SwiftUI
#endif
import UIKit
import XCTest
@testable import NingShen

final class PracticeTests: XCTestCase {
    func testStudySoundsAreBundledAndDecodable() throws {
        let chimeURL = try XCTUnwrap(Bundle.main.url(forResource: "chime", withExtension: "mp3"))
        let chimePlayer = try AVAudioPlayer(contentsOf: chimeURL)
        XCTAssertGreaterThan(chimePlayer.duration, 0, "chime")

        let ambientSounds = AmbientSound.allCases.filter { $0 != .off }
        XCTAssertEqual(ambientSounds.count, 6)
        for sound in ambientSounds {
            let buffer = try XCTUnwrap(StudyAudio.loadLoopBuffer(for: sound), "\(sound.rawValue) buffer should load")
            XCTAssertGreaterThan(buffer.frameLength, 44_100, "\(sound.rawValue) should be longer than 1s")
            XCTAssertEqual(buffer.format.channelCount, 2, "\(sound.rawValue) should be stereo")
            let channels = try XCTUnwrap(buffer.floatChannelData)
            let frameCount = Int(buffer.frameLength)
            var peak: Float = 0
            var seamDelta: Float = 0
            for ch in 0..<2 {
                let data = channels[ch]
                seamDelta = max(seamDelta, abs(data[0] - data[frameCount - 1]))
                for i in stride(from: 0, to: frameCount, by: 64) {
                    peak = max(peak, abs(data[i]))
                }
            }
            XCTAssertGreaterThan(peak, 0.05, "\(sound.rawValue) should be audible")
            XCTAssertLessThan(peak, 0.99, "\(sound.rawValue) should not clip")
            XCTAssertLessThan(seamDelta, 0.05, "\(sound.rawValue) loop seam should be seamless")
        }
    }

    @MainActor
    func testMemoryCardRendersAtExportResolution() throws {
        let date = try XCTUnwrap(Calendar(identifier: .gregorian)
            .date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 12)))
        let card = MemoryCardArtwork(tails: 2, practiceMinutes: 120, date: date,
                                     coat: "snow", cushion: "plain", ornament: "none")
        XCTAssertEqual(card.dateLabel, "2026.11.28")
        XCTAssertEqual(card.caption, "与阿凝静坐2小时，修得第二尾。")
        let image = try XCTUnwrap(card.render())
        let data = try XCTUnwrap(image.pngData())
        let decoded = try XCTUnwrap(UIImage(data: data)?.cgImage)
        XCTAssertEqual(decoded.width, 990)
        XCTAssertGreaterThan(decoded.height, 900)
    }

    func testCheckInShareIncludesTheStreakStartingAtTwoDays() {
        XCTAssertEqual(PracticeRules.checkInShareText(foxName: "阿凝", minutes: 75, streak: 1),
                       "今天和白狐阿凝一起在凝神专注了 1 小时 15 分。")
        XCTAssertEqual(PracticeRules.checkInShareText(foxName: "阿凝", minutes: 75, streak: 2),
                       "今天和白狐阿凝一起在凝神专注了 1 小时 15 分，已连续打卡 2 天。")
    }

    func testProfileStudyDaysUseDailyTotalsAndExcludeFutureDates() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let log = StudyLog(url: url)
        let today = try XCTUnwrap(log.calendar.date(from: DateComponents(year: 2026, month: 11, day: 28)))
        let yesterday = try XCTUnwrap(log.calendar.date(byAdding: .day, value: -1, to: today))
        let tomorrow = try XCTUnwrap(log.calendar.date(byAdding: .day, value: 1, to: today))
        for (day, minutes) in [(today, 2), (today, 3), (yesterday, 4), (tomorrow, 10)] {
            try log.save(StudyRecord(subject: "行测", completedAt: day, seconds: minutes * 60, reminders: 0))
        }
        XCTAssertEqual(log.studyDays(through: today), 1)
        XCTAssertEqual(log.studyDays(through: tomorrow), 2)
    }

    func testReportStreakCountsOnlyConsecutiveStudyDays() throws {
        let calendar = Calendar(identifier: .gregorian)
        let first = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 26)))
        let leave = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: first))
        let today = try XCTUnwrap(calendar.date(byAdding: .day, value: 2, to: first))
        let totals = [first: 30, leave: 4, today: 5]
        XCTAssertEqual(ReportRules.streak(totals, today: today, calendar: calendar), 1)
        XCTAssertEqual(PracticeRules.streak(on: today, dailyMinutes: totals, leave: [leave], calendar: calendar), 2)
    }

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

    func testChangingTimeZonePreservesStudyDateLeaveAndGoalReward() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let shanghai = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let losAngeles = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let before = StudyLog(url: url, timeZone: shanghai)
        let studyDate = DateComponents(year: 2026, month: 12, day: 1)
        let start = try XCTUnwrap(before.calendar.date(from: studyDate))
        let initial = StudyRecord(subject: "行测", completedAt: start.addingTimeInterval(1800),
                                  seconds: 36_000, reminders: 0)
        XCTAssertEqual(try before.save(initial, dailyGoal: 1).goalStones, 10)
        let leaveDate = try XCTUnwrap(before.calendar.date(byAdding: .day, value: 1, to: start))
        XCTAssertTrue(try before.requestLeave(start: leaveDate, days: 1, now: start))

        let after = StudyLog(url: url, timeZone: losAngeles)
        let day = try XCTUnwrap(after.calendar.date(from: studyDate))
        let leave = try XCTUnwrap(after.calendar.date(byAdding: .day, value: 1, to: day))
        XCTAssertEqual(after.calendar.component(.month, from: initial.completedAt), 11)
        XCTAssertEqual(after.dailyMinutes, [day: 600])
        XCTAssertEqual(after.practice.leave, [leave])
        let second = StudyRecord(subject: "行测", completedAt: day.addingTimeInterval(3600),
                                 seconds: 300, reminders: 0)
        XCTAssertEqual(try after.save(second, dailyGoal: 1).goalStones, 0)
        XCTAssertEqual(StudyLog(url: url, timeZone: shanghai).practice.leave, [leaveDate])
    }

    func testLeavePreviewMatchesSavedDatesAndSkipsAnExistingDay() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let log = StudyLog(url: url)
        let today = try XCTUnwrap(log.calendar.date(from: DateComponents(year: 2026, month: 11, day: 28)))
        let tomorrow = try XCTUnwrap(log.calendar.date(byAdding: .day, value: 1, to: today))
        let afterTomorrow = try XCTUnwrap(log.calendar.date(byAdding: .day, value: 2, to: today))
        let yesterday = try XCTUnwrap(log.calendar.date(byAdding: .day, value: -1, to: today))
        try log.save(StudyRecord(subject: "行测", completedAt: yesterday, seconds: 108_000, reminders: 0))
        XCTAssertTrue(try log.requestLeave(start: tomorrow, days: 1, now: today))
        XCTAssertEqual(log.plannedLeave(start: today, days: 2, now: today), [today, afterTomorrow])
        XCTAssertEqual(log.practice.leave, [tomorrow])
        XCTAssertTrue(try log.requestLeave(start: today, days: 2, now: today))
        XCTAssertEqual(log.practice.leave, [today, tomorrow, afterTomorrow])
        XCTAssertEqual(log.availableLeave, 0)
    }

    func testLeaveOnAnAlreadyStudiedDayIsRefundedImmediately() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let log = StudyLog(url: url)
        let today = log.calendar.startOfDay(for: .now)
        let tomorrow = try XCTUnwrap(log.calendar.date(byAdding: .day, value: 1, to: today))
        try log.save(StudyRecord(subject: "行测", completedAt: today, seconds: 36_000, reminders: 0))

        XCTAssertTrue(try log.requestLeave(start: today, days: 1, now: today))
        XCTAssertTrue(log.practice.leave.isEmpty)
        XCTAssertEqual(log.availableLeave, 1)
        XCTAssertFalse(try log.requestLeave(start: today, days: 2, now: today))
        XCTAssertEqual(log.plannedLeave(start: today, days: 2, now: today), [today, tomorrow])

        try log.save(StudyRecord(subject: "英语", completedAt: tomorrow, seconds: 300, reminders: 0))
        XCTAssertTrue(try log.requestLeave(start: tomorrow, days: 1, now: today))
        try log.refundStudiedLeave(through: today)
        XCTAssertEqual(log.practice.leave, [tomorrow])
        try log.refundStudiedLeave(through: tomorrow)
        try log.refundStudiedLeave(through: tomorrow)
        XCTAssertTrue(StudyLog(url: url).practice.leave.isEmpty)
        XCTAssertEqual(log.availableLeave, 1)
    }

    func testTailThresholdsAndBonuses() {
        XCTAssertEqual(PracticeRules.thresholds(320), [0, 20, 50, 80, 120, 160, 210, 260, 320])
        XCTAssertEqual(PracticeRules.tails(hours: 80, goal: 320), 4)
        XCTAssertEqual(PracticeRules.gain(minutes: 4, goalReached: true, streak: 14), 0)
        XCTAssertEqual(PracticeRules.gain(minutes: 25, goalReached: true, streak: 7), 29)
        XCTAssertEqual(PracticeRules.gain(minutes: 25, goalReached: true, streak: 14), 30)
    }

    func testNextTailEstimateUsesWholeCalendarDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 20)))
        let expected = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9)))
        XCTAssertEqual(PracticeRules.nextTailDate(hours: 15.1, goal: 320, dailyGoal: 3,
                                                  from: start, calendar: calendar), expected)
        XCTAssertNil(PracticeRules.nextTailDate(hours: 15.1, goal: 320, dailyGoal: 0,
                                               from: start, calendar: calendar))
        XCTAssertNil(PracticeRules.nextTailDate(hours: 320, goal: 320, dailyGoal: 3,
                                               from: start, calendar: calendar))
    }

    func testExamDaySurvivesATimeZoneChangeAndArchiveStartsTheDayAfter() throws {
        var east = Calendar(identifier: .gregorian)
        east.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        var west = east
        west.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let exam = try XCTUnwrap(east.date(from: DateComponents(year: 2026, month: 12, day: 1)))
        let key = PracticeRules.dayKey(for: exam, calendar: east)
        XCTAssertEqual(key, "2026-12-01")
        let localExam = try XCTUnwrap(PracticeRules.date(forDayKey: key, calendar: west))
        XCTAssertEqual(west.component(.day, from: localExam), 1)
        XCTAssertFalse(PracticeRules.canArchive(tails: 8, examDate: localExam,
                                                on: localExam.addingTimeInterval(3600), calendar: west))
        let followingDay = try XCTUnwrap(west.date(byAdding: .day, value: 1, to: localExam))
        XCTAssertTrue(PracticeRules.canArchive(tails: 8, examDate: localExam, on: followingDay, calendar: west))
        XCTAssertTrue(PracticeRules.canArchive(tails: 9, examDate: nil, on: localExam, calendar: west))
        XCTAssertNil(PracticeRules.date(forDayKey: "2026-02-31", calendar: west))
    }

    func testExamGoalUsesLocalCalendarDaysAndAtLeastOneDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let beforeTimeChange = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 23)))
        let afterTimeChange = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9)))
        XCTAssertEqual(PracticeRules.examGoalHours(on: beforeTimeChange, examDate: afterTimeChange,
                                                    dailyHours: 3.5, calendar: calendar), 7)
        XCTAssertEqual(PracticeRules.examGoalHours(on: beforeTimeChange, examDate: beforeTimeChange,
                                                    dailyHours: 3.5, calendar: calendar), 3.5)
    }

    func testNewPracticeStartUsesTheDayTheGoalIsConfirmedAndPreservesArchive() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let log = StudyLog(url: url)
        let previous = try XCTUnwrap(log.calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        let confirmed = try XCTUnwrap(log.calendar.date(byAdding: .day, value: 2, to: previous))
        try log.setPracticeStart(on: previous)
        _ = try log.save(StudyRecord(subject: "数学", completedAt: previous, seconds: 600, reminders: 0))
        try log.archive(name: "阿凝", goal: "数学", goalHours: 10, now: previous)
        try log.setPracticeStart(on: confirmed)

        let reloaded = StudyLog(url: url)
        XCTAssertEqual(reloaded.practice.startedDay, "2026-11-03")
        XCTAssertEqual(reloaded.practice.chapters.first?.startDay, "2026-11-01")
        XCTAssertEqual(reloaded.practice.chapters.first?.endDay, "2026-11-01")
        XCTAssertEqual(reloaded.records.count, 1)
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

    func testLegacySnapshotMigrationUsesTheTimeZoneInWhichItWasSaved() throws {
        struct LegacySnapshot: Encodable {
            let records: [StudyRecord]
            let practice = PracticeProgress()
            let timeZoneIdentifier: String
        }
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let east = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let west = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = east
        let completed = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 1)))
        let record = StudyRecord(subject: "数学", completedAt: completed, seconds: 600, reminders: 0)
        try JSONEncoder().encode(LegacySnapshot(records: [record], timeZoneIdentifier: east.identifier)).write(to: url)

        let migrated = StudyLog(url: url, timeZone: west)
        let migratedDay = try XCTUnwrap(migrated.records.first?.studyDay)
        XCTAssertEqual(migratedDay.year, 2026)
        XCTAssertEqual(migratedDay.month, 12)
        XCTAssertEqual(migratedDay.day, 1)
        let reloaded = StudyLog(url: url, timeZone: east)
        XCTAssertEqual(reloaded.records.first?.studyDay, migratedDay)
    }

    func testSettlementKeepsTheStreakAndAwardsTheDailyBonusesOnce() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let log = StudyLog(url: url)
        let first = try XCTUnwrap(log.calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        let second = try XCTUnwrap(log.calendar.date(byAdding: .day, value: 1, to: first))
        func record(on date: Date) -> StudyRecord {
            StudyRecord(subject: "数学", completedAt: date, seconds: 600, reminders: 0)
        }
        let firstSettlement = try log.save(record(on: first), dailyGoal: 0.15)
        XCTAssertEqual(firstSettlement.streakDays, 1)
        XCTAssertEqual(firstSettlement.streakStones, 0)
        let secondSettlement = try log.save(record(on: second), dailyGoal: 0.15)
        XCTAssertEqual(secondSettlement.streakDays, 2)
        XCTAssertEqual(secondSettlement.goalStones, 10)
        XCTAssertEqual(secondSettlement.streakStones, 5)
        let laterSettlement = try StudyLog(url: url).save(record(on: second), dailyGoal: 0.15)
        XCTAssertEqual(laterSettlement.streakDays, 2)
        XCTAssertEqual(laterSettlement.goalStones, 0)
        XCTAssertEqual(laterSettlement.streakStones, 0)
    }

    func testShortCompletedSessionWakesFoxWithoutAddingPracticeOrStudyDay() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let log = StudyLog(url: url)
        let first = try XCTUnwrap(log.calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        let today = try XCTUnwrap(log.calendar.date(byAdding: .day, value: 4, to: first))
        _ = try log.save(StudyRecord(subject: "数学", completedAt: first, seconds: 600, reminders: 0))
        try log.checkDecay(goalHours: 500, now: today)
        XCTAssertTrue(log.practice.dimmed)
        let before = log.practice.minutes
        let short = try log.save(StudyRecord(subject: "数学", completedAt: today, seconds: 60, reminders: 0))
        XCTAssertEqual(short.gain, 0)
        XCTAssertEqual(short.stones, 0)
        XCTAssertFalse(log.practice.dimmed)
        XCTAssertEqual(log.practice.minutes, before)
        XCTAssertEqual(log.studyDays(through: today), 1)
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

    func testClearingStudyDataResetsRecordsLeaveDecorAndArchivesAfterReload() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let log = StudyLog(url: url)
        let now = Date()
        let record = StudyRecord(subject: "数学", completedAt: now, seconds: 36_000, reminders: 1)
        _ = try log.save(record, dailyGoal: 1)
        XCTAssertTrue(try log.purchase("蒲团:bamboo", cost: 300))
        let tomorrow = try XCTUnwrap(log.calendar.date(byAdding: .day, value: 1, to: now))
        XCTAssertTrue(try log.requestLeave(start: tomorrow, days: 1, now: now))
        try log.archive(name: "阿凝", goal: "数学", goalHours: 10, now: now)
        XCTAssertEqual(log.records.count, 1)
        XCTAssertEqual(log.practice.chapters.count, 1)
        XCTAssertEqual(log.practice.leave.count, 1)
        XCTAssertEqual(log.practice.owned.count, 1)

        try log.clear()
        let reloaded = StudyLog(url: url)
        XCTAssertFalse(reloaded.loadFailed)
        XCTAssertTrue(reloaded.records.isEmpty)
        XCTAssertTrue(reloaded.practice.chapters.isEmpty)
        XCTAssertTrue(reloaded.practice.leave.isEmpty)
        XCTAssertTrue(reloaded.practice.owned.isEmpty)
        XCTAssertEqual(reloaded.practice.minutes, 0)
        XCTAssertEqual(reloaded.practice.stones, PracticeProgress().stones)
        XCTAssertNil(reloaded.practice.goalRewardDay)
        XCTAssertNil(reloaded.practice.streakRewardDay)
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
        for time in 401...431 { clock.update(at: Double(time), presence: .absent) }
        XCTAssertTrue(clock.waiting)
        XCTAssertFalse(clock.showReminder)
        clock.update(at: 432, presence: .present)
        XCTAssertEqual(clock.reminders, 2)
        XCTAssertEqual(clock.distractionSeconds, 62)
        XCTAssertEqual(clock.switches, 1)

        for time in 433...488 { clock.update(at: Double(time), presence: .present) }
        for time in 489...519 { clock.update(at: Double(time), presence: .absent) }
        XCTAssertTrue(clock.showReminder)
        clock.update(at: 520, presence: .present)
        XCTAssertEqual(clock.reminders, 3)
        XCTAssertEqual(clock.distractionSeconds, 93)
    }

    func testBackgroundAdvanceCreditsTimeWithoutRecordingSwitch() {
        var clock = FocusClock(targetSeconds: 1500)
        clock.update(at: 0, presence: .present)
        for time in 1...10 { clock.update(at: Double(time), presence: .present) }
        clock.pause()
        clock.advanceInBackground(seconds: 120)
        XCTAssertEqual(clock.focused, 130)
        XCTAssertEqual(clock.remainingSeconds, 1370)
        XCTAssertEqual(clock.switches, 0)
        XCTAssertFalse(clock.finished)
    }

    func testBackgroundAdvanceCapsAtTargetAndMarksFinished() {
        var clock = FocusClock(targetSeconds: 120)
        clock.update(at: 0, presence: .present)
        for time in 1...30 { clock.update(at: Double(time), presence: .present) }
        clock.pause()
        clock.advanceInBackground(seconds: 200)
        XCTAssertEqual(clock.focused, 120)
        XCTAssertEqual(clock.remainingSeconds, 0)
        XCTAssertEqual(clock.switches, 0)
        XCTAssertTrue(clock.finished)
    }

    func testBackgroundAdvanceUnlimitedAccumulatesWithoutFinishing() {
        var clock = FocusClock(targetSeconds: 0)
        clock.update(at: 0, presence: .present)
        for time in 1...10 { clock.update(at: Double(time), presence: .present) }
        clock.pause()
        clock.advanceInBackground(seconds: 300)
        XCTAssertEqual(clock.focused, 310)
        XCTAssertEqual(clock.switches, 0)
        XCTAssertFalse(clock.finished)
    }

    func testBackgroundAdvanceClearsPendingInterruptionWithoutFalseReminder() {
        var clock = FocusClock(targetSeconds: 300)
        clock.update(at: 0, presence: .present)
        for time in 1...15 { clock.update(at: Double(time), presence: .absent) }
        XCTAssertTrue(clock.waiting)
        clock.advanceInBackground(seconds: 60)
        XCTAssertFalse(clock.waiting)
        XCTAssertFalse(clock.showReminder)
        XCTAssertEqual(clock.reminders, 0)
        XCTAssertEqual(clock.switches, 0)
    }

    func testPresenceQualityAndYaw() {
        var quality = PresenceQuality()
        for _ in 0..<7 { XCTAssertEqual(quality.update(nil), .good) }
        XCTAssertEqual(quality.update(nil), .stalled)
        XCTAssertEqual(quality.update(true), .good)
        var yaw = YawBaseline()
        for _ in 0..<14 { yaw.record(12) }
        XCTAssertFalse(yaw.ready)
        yaw.record(.nan)
        XCTAssertFalse(yaw.ready)
        yaw.record(12)
        XCTAssertTrue(yaw.ready)
        XCTAssertFalse(yaw.isTurned(52))
        XCTAssertTrue(yaw.isTurned(53))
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

    func testDecorUnlockAndPurchaseRemainAvailableAfterArchiving() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let log = StudyLog(url: url)
        try log.save(StudyRecord(subject: "数学", completedAt: .now, seconds: 90_000, reminders: 0), goalHours: 160)
        XCTAssertEqual(log.unlockedTails(goalHours: 160), 3)
        XCTAssertTrue(try log.purchase("蒲团:bamboo", cost: 300))
        try log.archive(name: "阿凝", goal: "备考", goalHours: 160)
        let reopened = StudyLog(url: url)
        XCTAssertEqual(reopened.practice.minutes, 0)
        XCTAssertEqual(reopened.unlockedTails(goalHours: 160), 3)
        XCTAssertTrue(reopened.practice.owned.contains("蒲团:bamboo"))
        let chapter = try XCTUnwrap(reopened.practice.chapters.first)
        XCTAssertEqual(chapter.goalHours, 160)
        XCTAssertNotNil(chapter.startDay)
        XCTAssertEqual(chapter.endDay, PracticeRules.dayKey(for: chapter.endedAt, calendar: reopened.calendar))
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

    func testNextTailProgressCalculatesRemainingAndMaxBoundary() {
        let first = PracticeRules.nextTailProgress(practiceMinutes: 25, goalHours: 24)
        XCTAssertEqual(first.currentTails, 1)
        XCTAssertEqual(first.nextTail, 2)
        XCTAssertEqual(first.nextTailName, "二尾")
        XCTAssertEqual(first.remainingMinutes, 65)
        XCTAssertFalse(first.isMaxTail)
        XCTAssertEqual(first.displayText, "距二尾还差 1 小时 5 分")

        let boundary = PracticeRules.nextTailProgress(practiceMinutes: 59, goalHours: 24)
        XCTAssertEqual(boundary.currentTails, 1)
        XCTAssertEqual(boundary.remainingMinutes, 31)
        XCTAssertEqual(boundary.displayText, "距二尾还差 31 分钟")

        let rollover = PracticeRules.nextTailProgress(practiceMinutes: 90, goalHours: 24)
        XCTAssertEqual(rollover.currentTails, 2)
        XCTAssertEqual(rollover.nextTail, 3)
        XCTAssertEqual(rollover.nextTailName, "三尾")
        XCTAssertEqual(rollover.remainingMinutes, 138)
        XCTAssertEqual(rollover.displayText, "距三尾还差 2 小时 18 分")

        let maxTail = PracticeRules.nextTailProgress(practiceMinutes: 24 * 60, goalHours: 24)
        XCTAssertEqual(maxTail.currentTails, 9)
        XCTAssertNil(maxTail.nextTail)
        XCTAssertNil(maxTail.nextTailName)
        XCTAssertEqual(maxTail.remainingMinutes, 0)
        XCTAssertTrue(maxTail.isMaxTail)
        XCTAssertEqual(maxTail.displayText, "已修满九尾")

        let beyondMax = PracticeRules.nextTailProgress(practiceMinutes: 24 * 60 + 60, goalHours: 24)
        XCTAssertTrue(beyondMax.isMaxTail)
        XCTAssertEqual(beyondMax.remainingMinutes, 0)
        XCTAssertEqual(beyondMax.displayText, "已修满九尾")
    }

    func testNextCoatProgressCoversStonesTailsArchiveAndAllUnlocked() throws {
        let coats = DecorItem.catalog
            .filter { $0.category == .coat }
            .map { CoatRequirement(id: $0.id, key: $0.key, name: $0.title, cost: $0.cost, unlockTails: $0.tails) }

        let initial = PracticeRules.nextCoatProgress(
            coats: coats,
            ownedIDs: [],
            stoneBalance: 325,
            unlockedTails: 1,
            practiceHours: 25.0 / 60.0,
            goalHours: 24
        )
        XCTAssertEqual(initial.coatName, "桃夭")
        XCTAssertEqual(initial.coatKey, "apricot")
        XCTAssertEqual(initial.kind, .stones(needed: 75))
        XCTAssertFalse(initial.isMaxCoat)
        XCTAssertEqual(initial.displayText, "距「桃夭」毛色还差 75 颗灵石（约 75 分钟）")

        let affordable = PracticeRules.nextCoatProgress(
            coats: coats,
            ownedIDs: [],
            stoneBalance: 400,
            unlockedTails: 1,
            practiceHours: 25.0 / 60.0,
            goalHours: 24
        )
        XCTAssertEqual(affordable.coatName, "桃夭")
        XCTAssertEqual(affordable.kind, .stones(needed: 0))
        XCTAssertFalse(affordable.isMaxCoat)
        XCTAssertEqual(affordable.displayText, "已够兑换「桃夭」毛色（400 颗灵石）")

        let tailCloser = PracticeRules.nextCoatProgress(
            coats: coats,
            ownedIDs: [],
            stoneBalance: 100,
            unlockedTails: 1,
            practiceHours: 3.0,
            goalHours: 24
        )
        XCTAssertEqual(tailCloser.coatName, "紫藤")
        XCTAssertEqual(tailCloser.coatKey, "wisteria")
        XCTAssertEqual(tailCloser.kind, .tails(targetTails: 3, remainingMinutes: 48))
        XCTAssertEqual(tailCloser.displayText, "距「紫藤」毛色还差 48 分钟（修到三尾）")

        let tieFavorsStone = PracticeRules.nextCoatProgress(
            coats: coats,
            ownedIDs: [],
            stoneBalance: 352,
            unlockedTails: 1,
            practiceHours: 3.0,
            goalHours: 24
        )
        XCTAssertEqual(tieFavorsStone.coatName, "桃夭")
        XCTAssertEqual(tieFavorsStone.kind, .stones(needed: 48))

        let stoneOwned: Set<String> = ["毛色:apricot", "毛色:dai", "毛色:maple", "毛色:jade"]
        let nextTailCoat = PracticeRules.nextCoatProgress(
            coats: coats,
            ownedIDs: stoneOwned,
            stoneBalance: 1000,
            unlockedTails: 1,
            practiceHours: 25.0 / 60.0,
            goalHours: 24
        )
        XCTAssertEqual(nextTailCoat.coatName, "紫藤")
        XCTAssertEqual(nextTailCoat.coatKey, "wisteria")
        XCTAssertEqual(nextTailCoat.kind, .tails(targetTails: 3, remainingMinutes: 203))
        XCTAssertEqual(nextTailCoat.displayText, "距「紫藤」毛色还差 3 小时 23 分（修到三尾）")

        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let log = StudyLog(url: url)
        _ = try log.save(StudyRecord(subject: "数学", completedAt: .now, seconds: 228 * 60, reminders: 0), goalHours: 24)
        XCTAssertEqual(log.unlockedTails(goalHours: 24), 3)
        try log.archive(name: "阿凝", goal: "二周目", goalHours: 24)
        XCTAssertEqual(log.practice.minutes, 0)
        XCTAssertEqual(log.unlockedTails(goalHours: 24), 3)

        let afterArchive = PracticeRules.nextCoatProgress(
            coats: coats,
            ownedIDs: stoneOwned,
            stoneBalance: 0,
            unlockedTails: log.unlockedTails(goalHours: 24),
            practiceHours: Double(log.practice.minutes) / 60,
            goalHours: 24
        )
        XCTAssertEqual(afterArchive.coatName, "竹青")
        XCTAssertEqual(afterArchive.coatKey, "moon")
        XCTAssertEqual(afterArchive.kind, .tails(targetTails: 6, remainingMinutes: 720))
        XCTAssertEqual(afterArchive.displayText, "距「竹青」毛色还差 12 小时（修到六尾）")

        let allUnlocked = PracticeRules.nextCoatProgress(
            coats: coats,
            ownedIDs: stoneOwned,
            stoneBalance: 0,
            unlockedTails: 9,
            practiceHours: 24,
            goalHours: 24
        )
        XCTAssertNil(allUnlocked.coatName)
        XCTAssertNil(allUnlocked.coatKey)
        XCTAssertEqual(allUnlocked.kind, .max)
        XCTAssertTrue(allUnlocked.isMaxCoat)
        XCTAssertEqual(allUnlocked.displayText, "8 款毛色已全部解锁")
    }

    #if canImport(SwiftUI)
    @MainActor
    func testAppPreferencesDefaultsAndResetCoverNewFlags() {
        let defaults = UserDefaults.standard
        let keys = ["retentionHookDismissed", "allowBackgroundFocus", "bgFocusHintShown"]
        for key in keys { defaults.removeObject(forKey: key) }
        defer {
            for key in keys { defaults.removeObject(forKey: key) }
        }

        let prefs = AppPreferences()
        XCTAssertFalse(prefs.retentionHookDismissed)
        XCTAssertFalse(prefs.allowBackgroundFocus)
        XCTAssertFalse(prefs.bgFocusHintShown)

        prefs.retentionHookDismissed = true
        prefs.allowBackgroundFocus = true
        prefs.bgFocusHintShown = true
        XCTAssertTrue(prefs.retentionHookDismissed)
        XCTAssertTrue(prefs.allowBackgroundFocus)
        XCTAssertTrue(prefs.bgFocusHintShown)

        prefs.reset()
        XCTAssertFalse(prefs.retentionHookDismissed)
        XCTAssertFalse(prefs.allowBackgroundFocus)
        XCTAssertFalse(prefs.bgFocusHintShown)
    }
    #endif

    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
    }
}
