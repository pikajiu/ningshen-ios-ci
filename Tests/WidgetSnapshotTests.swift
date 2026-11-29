import XCTest
@testable import NingShen

final class WidgetSnapshotTests: XCTestCase {
    func testSnapshotRoundTripsThroughTheEntitledAppGroup() throws {
        let group = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "NingShenAppGroup") as? String)
        XCTAssertTrue(group.hasPrefix("group."))
        let container = try XCTUnwrap(FocusWidgetSnapshot.containerURL)
        let path = container.appendingPathComponent("focus-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: path) }
        let snapshot = FocusWidgetSnapshot(minutes: 65, tails: 3, name: "白狐", date: .now)
        XCTAssertTrue(snapshot.publish(to: path))
        XCTAssertEqual(FocusWidgetSnapshot.load(from: path), snapshot)
        XCTAssertFalse(snapshot.publish(to: path))
    }

    func testWidgetStartsFreshAtMidnightWithoutResettingFox() throws {
        let calendar = Calendar(identifier: .gregorian)
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 23)))
        let midnight = try XCTUnwrap(calendar.dateInterval(of: .day, for: today)?.end)
        let snapshot = FocusWidgetSnapshot(minutes: 65, tails: 3, name: "白狐", date: today)
        XCTAssertEqual(snapshot.studyTime(on: today, calendar: calendar), "1小时5分")
        XCTAssertEqual(snapshot.studyTime(on: midnight, calendar: calendar), "还没开始")
        XCTAssertEqual(snapshot.tails, 3)
        XCTAssertEqual(FocusWidgetSnapshot.launchURL?.absoluteString, "ningshen://focus")
    }

    func testWidgetDoesNotReassignYesterdayAfterATimeZoneChange() throws {
        var east = Calendar(identifier: .gregorian)
        east.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        var west = east
        west.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let day = DateComponents(year: 2026, month: 12, day: 1)
        let recorded = try XCTUnwrap(east.date(from: day))
        let destination = try XCTUnwrap(west.date(from: day))
        let snapshot = FocusWidgetSnapshot(minutes: 30, date: recorded, studyDay: day)
        XCTAssertEqual(snapshot.studyTime(on: destination.addingTimeInterval(-3600), calendar: west), "还没开始")
        XCTAssertEqual(snapshot.studyTime(on: destination, calendar: west), "30分")
    }
}
