import UIKit
import XCTest

final class NingShenFlowTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testExamDayKeepsTailProgressAndShowsEncouragement() throws {
        let tablet = UIDevice.current.userInterfaceIdiom == .pad
        if tablet { XCUIDevice.shared.orientation = .portrait }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let today = Date()
        let tomorrow = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: today))
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-examName", "模拟考试", "-examDay", formatter.string(from: today)]
        app.launch()

        let progress = app.descendants(matching: .any)["examTailProgress"].firstMatch
        XCTAssertTrue(app.staticTexts["今天考试"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["阿凝陪你，稳稳发挥"].exists)
        XCTAssertTrue(progress.exists)
        XCTAssertTrue(progress.label.hasPrefix("当前"))
        capture("home-exam-day", app)
        app.terminate()

        app.launchArguments = ["-onboarded", "YES", "-examName", "模拟考试", "-examDay", formatter.string(from: tomorrow)]
        app.launch()
        XCTAssertTrue(progress.waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["今天考试"].exists)
        XCTAssertFalse(app.staticTexts["阿凝陪你，稳稳发挥"].exists)
        if tablet {
            XCTAssertTrue(app.staticTexts[formatter.string(from: tomorrow)].exists)
        }
        capture("home-exam-countdown", app)
    }

    func testCameraReplayShowsReminderAndTrustedRecovery() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "YES", "-minutes", "0", "-breakMinutes", "0"]
        app.launchEnvironment["NINGSHEN_UI_PRESENCE_REPLAY"] = "departure"
        app.launch()
        let start = app.buttons["startFocus"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        XCTAssertTrue(app.buttons["holdToStop"].waitForExistence(timeout: 12))
        let reminder = app.staticTexts["focusDistractionReminder"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 45))
        XCTAssertTrue(reminder.label.contains("你离开了"))
        capture("camera-replay-reminder", app)
        app.buttons["advanceFocusCameraReplay"].tap()
        let recovery = app.staticTexts.matching(identifier: "focusRecoveryNotice")
            .matching(NSPredicate(format: "label CONTAINS %@", "欢迎回来")).firstMatch
        XCTAssertTrue(recovery.waitForExistence(timeout: 18))
        XCTAssertFalse(reminder.exists)
        capture("camera-replay-recovery", app)
    }

    func testCameraFallbackOffersSettingsOnlyForMissingPermission() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "YES", "-minutes", "0"]
        app.launchEnvironment["NINGSHEN_UI_DISABLE_AUTO_DIM"] = "1"
        for (scenario, expectedText, offersSettings) in [
            ("permission-denied", "摄像头没开", true),
            ("camera-unavailable", "阿凝暂时看不清", false),
            ("stalled-then-unavailable", "阿凝暂时看不清", false)
        ] {
            app.launchEnvironment["NINGSHEN_UI_PRESENCE_REPLAY"] = scenario
            app.launch()
            app.buttons["startFocus"].tap()
            let placementHint = app.staticTexts["focusCameraPlacementHint"]
            if scenario == "stalled-then-unavailable" {
                XCTAssertTrue(placementHint.waitForExistence(timeout: 25))
                app.buttons["advanceFocusCameraReplay"].tap()
            }
            let fallback = app.staticTexts["focusCameraFallback"]
            XCTAssertTrue(fallback.waitForExistence(timeout: 12))
            XCTAssertFalse(placementHint.exists)
            XCTAssertTrue(fallback.label.contains(expectedText))
            XCTAssertTrue(app.staticTexts["仅计时模式"].exists)
            XCTAssertEqual(app.descendants(matching: .any)["openFocusCameraSettings"].firstMatch.exists, offersSettings)
            app.terminate()
        }
    }

    func testCameraReplayDoesNotAnnounceATrustedReturnWhenLensIsCovered() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "YES", "-minutes", "0", "-breakMinutes", "0"]
        app.launchEnvironment["NINGSHEN_UI_PRESENCE_REPLAY"] = "obscured-after-turn"
        app.launch()
        app.buttons["startFocus"].tap()
        let reminder = app.staticTexts["focusDistractionReminder"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 60))
        XCTAssertTrue(reminder.label.contains("你离开了"))
        capture("camera-replay-turn-reminder", app)
        app.buttons["advanceFocusCameraReplay"].tap()
        let cleared = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: reminder)
        XCTAssertEqual(XCTWaiter.wait(for: [cleared], timeout: 10), .completed)
        XCTAssertFalse(app.staticTexts["focusRecoveryNotice"].exists)
    }

    func testCameraCheckPreviewStopsManuallyAndInBackground() {
        let app = launchCameraCheck(replay: "departure")
        let start = app.buttons["开始自检"]
        let stop = app.buttons["停止自检"]
        let preview = app.staticTexts["cameraCheckPreviewTitle"]
        let frame = app.staticTexts["cameraCheckReplayFrame"]
        XCTAssertFalse(preview.exists)

        start.tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertTrue(frame.waitForExistence(timeout: 5))
        capture("camera-self-check-preview-replay", app)
        stop.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(preview.exists)
        XCTAssertFalse(frame.exists)
        let transitions = app.staticTexts.matching(identifier: "cameraCheckTransition")
        XCTAssertTrue(transitions.matching(NSPredicate(format: "label ENDSWITH %@", "已手动停止自检"))
            .firstMatch.exists)

        start.tap()
        XCTAssertTrue(frame.waitForExistence(timeout: 5))
        XCTAssertFalse(transitions.matching(NSPredicate(format: "label ENDSWITH %@", "已手动停止自检"))
            .firstMatch.exists)
        XCUIDevice.shared.press(.home)
        // The recorded stop below verifies that the app actually entered the background.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 15))
        app.activate()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(preview.exists)
        XCTAssertFalse(frame.exists)
        XCTAssertTrue(transitions.matching(NSPredicate(format: "label ENDSWITH %@", "切至后台，已停止自检"))
            .firstMatch.exists)

        start.tap()
        XCTAssertTrue(frame.waitForExistence(timeout: 5))
        app.buttons["studyPageBack"].tap()
        let cameraCheck = app.buttons["openCameraCheck"]
        XCTAssertTrue(cameraCheck.waitForExistence(timeout: 5))
        if !cameraCheck.isHittable { app.swipeUp() }
        cameraCheck.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(preview.exists)
    }

    func testCameraCheckHidesStalePreviewDuringInterruptionAndRecovers() {
        let app = launchCameraCheck(replay: "system-interruption")
        app.buttons["开始自检"].tap()
        let advance = app.buttons["advanceCameraCheckInterruption"]
        let frame = app.staticTexts["cameraCheckReplayFrame"]
        let decision = app.staticTexts["cameraCheckDecision"]
        let reason = app.staticTexts["cameraCheckReason"]
        XCTAssertTrue(frame.waitForExistence(timeout: 5))
        XCTAssertEqual(decision.label, "在座")

        advance.tap()
        let interrupted = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "摄像头暂时被系统中断"), object: reason)
        XCTAssertEqual(XCTWaiter.wait(for: [interrupted], timeout: 20), .completed)
        XCTAssertFalse(frame.exists)
        XCTAssertTrue(app.buttons["停止自检"].exists)
        XCTAssertEqual(decision.label, "不可信，继续计时")

        advance.tap()
        XCTAssertTrue(frame.waitForExistence(timeout: 8))
        XCTAssertEqual(decision.label, "在座")
        let interruptionEvent = app.staticTexts.matching(identifier: "cameraCheckTransition")
            .matching(NSPredicate(format: "label ENDSWITH %@", "摄像头暂时被系统中断")).firstMatch
        XCTAssertTrue(interruptionEvent.exists)
    }

    func testCameraCheckTracksRotationBetweenLandscapeDirections() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launchCameraCheck(replay: "system-interruption")
        app.buttons["开始自检"].tap()
        let direction = app.descendants(matching: .any)["cameraCheckOrientation"].firstMatch
        XCTAssertTrue(direction.waitForExistence(timeout: 8))
        XCTAssertEqual(direction.value as? String, "竖屏")

        XCUIDevice.shared.orientation = .landscapeLeft
        let landscapeValues = ["左横屏", "右横屏"]
        let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (direction.value as? String).map(landscapeValues.contains) == true
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 12), .completed)
        let first = try XCTUnwrap(direction.value as? String)
        let size = app.frame.size
        XCTAssertGreaterThan(size.width, size.height)

        XCUIDevice.shared.orientation = .landscapeRight
        let flipped = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let current = direction.value as? String
            return current != first && current.map(landscapeValues.contains) == true
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [flipped], timeout: 12), .completed)
        XCTAssertEqual(app.frame.size, size)
    }

    func testCameraCheckFailuresRemovePreviewAndOfferSettingsOnlyForPermission() {
        for (replay, expectedReason, offersSettings) in [
            ("permission-denied", "相机权限未开启", true),
            ("camera-unavailable", "前置摄像头无法启动", false),
            ("camera-no-frames", "摄像头已启动，但未收到画面", false)
        ] {
            let app = launchCameraCheck(replay: replay)
            let start = app.buttons["开始自检"]
            start.tap()
            let reason = app.staticTexts["cameraCheckReason"]
            XCTAssertTrue(reason.waitForExistence(timeout: 5))
            XCTAssertEqual(reason.label, expectedReason)
            XCTAssertTrue(start.exists)
            XCTAssertFalse(app.staticTexts["cameraCheckPreviewTitle"].exists)
            XCTAssertEqual(app.descendants(matching: .any)["openCameraCheckSettings"].firstMatch.exists, offersSettings)
            let transition = app.staticTexts.matching(identifier: "cameraCheckTransition")
                .matching(NSPredicate(format: "label ENDSWITH %@", expectedReason)).firstMatch
            XCTAssertTrue(transition.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["分享状态记录"].exists)
            app.terminate()
        }
    }

    private func launchCameraCheck(replay: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES"]
        app.launchEnvironment["NINGSHEN_UI_PRESENCE_REPLAY"] = replay
        app.launch()
        app.buttons["tab-我的"].tap()
        let cameraCheck = app.buttons["openCameraCheck"]
        if !cameraCheck.isHittable { app.swipeUp() }
        cameraCheck.tap()
        XCTAssertTrue(app.buttons["开始自检"].waitForExistence(timeout: 5))
        return app
    }

    func testFirstRunCreatesGoal() {
        let app = XCUIApplication()
        app.launchEnvironment["NINGSHEN_UI_RESET_ONBOARDING"] = "1"
        app.launch()
        let heading = app.staticTexts["第一次见面"]
        XCTAssertTrue(heading.waitForExistence(timeout: 8))
        capture("00-onboarding", app)
        let consent = app.switches["我已阅读并同意隐私政策和用户协议"]
        for _ in 0..<3 where !consent.isHittable { app.swipeUp() }
        consent.tap()
        let next = app.buttons["goalSetupNext"]
        if !next.isHittable { app.swipeUp() }
        next.tap()
        XCTAssertTrue(app.staticTexts["定一个修行目标"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["考公"].exists)
        let reminder = app.switches["每天提醒我"]
        for _ in 0..<3 where !reminder.isHittable { app.swipeUp() }
        XCTAssertEqual(reminder.value as? String, "1")
        let reminderTime = app.descendants(matching: .any)["onboardingReminderTime"].firstMatch
        XCTAssertTrue(reminderTime.exists)
        XCTAssertTrue(reminderTime.isEnabled)
        reminder.tap()
        XCTAssertFalse(reminderTime.isEnabled)
        XCTAssertEqual(app.staticTexts["九条尾巴的时间表"].exists, UIDevice.current.userInterfaceIdiom == .pad)
        let finish = app.buttons["开始修行"]
        for _ in 0..<3 where !finish.isHittable { app.swipeUp() }
        finish.tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 8))
    }

    func testStartUnlimitedFocusAndDiscardShortSession() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "NO", "-minutes", "0", "-breakMinutes", "0"]
        app.launchEnvironment["NINGSHEN_UI_DISABLE_AUTO_DIM"] = "1"
        app.launch()
        let start = app.buttons["startFocus"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        capture("01-study", app)
        start.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        let stop = app.buttons["holdToStop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["仅计时模式"].waitForExistence(timeout: 8))
        capture("02-focus", app)
        pressHoldToStop(app)
        let keepGoing = app.buttons["再坚持一下"]
        XCTAssertTrue(keepGoing.waitForExistence(timeout: 5))
        capture("02-focus-end-confirmation", app)
        keepGoing.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        pressHoldToStop(app)
        app.buttons["结束本次"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 8))
    }

    func testDimmedFocusHidesUnderlyingControlsUntilWake() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "NO", "-minutes", "0"]
        app.launch()
        app.buttons["startFocus"].tap()
        let wake = app.buttons["wakeFocusScreen"]
        let stop = app.buttons["holdToStop"]
        XCTAssertTrue(wake.waitForExistence(timeout: 25))
        XCTAssertFalse(stop.exists)
        wake.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
    }

    func testWidgetLinkStartsFocusFromFocusConfiguration() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "NO", "-minutes", "0"]
        app.launchEnvironment["NINGSHEN_UI_TEST_WIDGET_LINK"] = "1"
        app.launch()
        let picker = app.buttons["focusPicker"]
        let tablet = UIDevice.current.userInterfaceIdiom == .pad
        if tablet {
            XCTAssertFalse(picker.exists)
        } else {
            picker.tap()
        }
        XCTAssertTrue(app.staticTexts["学什么"].waitForExistence(timeout: 5))
        app.buttons[tablet ? "widgetLinkFromApp" : "widgetLinkFromPicker"].tap()
        XCTAssertTrue(app.buttons["holdToStop"].waitForExistence(timeout: 8))
        let configuration = tablet ? app.buttons["startFocus"] : app.buttons["好了"]
        let covered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == false"), object: configuration)
        XCTAssertEqual(XCTWaiter.wait(for: [covered], timeout: 5), .completed)
        XCTAssertTrue(app.staticTexts["仅计时模式"].waitForExistence(timeout: 8))
    }

    func testWidgetLinkReturnsToThePreviouslyOpenReport() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "NO", "-minutes", "0"]
        app.launchEnvironment["NINGSHEN_UI_DISABLE_AUTO_DIM"] = "1"
        app.launchEnvironment["NINGSHEN_UI_TEST_WIDGET_LINK"] = "1"
        app.launch()
        app.buttons["tab-修行"].tap()
        app.buttons["practice-学习报告"].tap()
        app.buttons["本周"].tap()
        XCTAssertTrue(app.staticTexts["这一周"].waitForExistence(timeout: 5))

        app.buttons["widgetLinkFromApp"].tap()
        pressHoldToStop(app)
        app.buttons["结束本次"].tap()

        XCTAssertTrue(app.staticTexts["这一周"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["studyPageBack"].exists)
    }

    func testWidgetURLCanLaunchAColdApp() throws {
        guard #available(iOS 16.4, *) else { throw XCTSkip("Requires XCTest URL activation") }
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "NO", "-minutes", "0"]
        app.launch()
        app.terminate()
        app.open(try XCTUnwrap(URL(string: "ningshen://focus")))
        XCTAssertTrue(app.buttons["holdToStop"].waitForExistence(timeout: 12))
    }

    func testTimerCompletesAndReturnsToStudy() {
        let tablet = UIDevice.current.userInterfaceIdiom == .pad
        if tablet { XCUIDevice.shared.orientation = .portrait }
        defer { if tablet { XCUIDevice.shared.orientation = .portrait } }
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "NO", "-minutes", "1", "-breakMinutes", "5",
                               "-examName", "模拟考试", "-examDay", "2099-01-01"]
        app.launchEnvironment["NINGSHEN_UI_DISABLE_AUTO_DIM"] = "1"
        app.launch()
        let start = app.buttons["startFocus"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        let stop = app.buttons["holdToStop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["仅计时模式"].waitForExistence(timeout: 8))
        pressHoldToStop(app)
        let keepGoing = app.buttons["再坚持一下"]
        XCTAssertTrue(keepGoing.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["focusResult"].firstMatch.waitForExistence(timeout: 120))
        XCTAssertFalse(keepGoing.exists)
        capture("03-settlement", app)
        if tablet {
            XCTAssertTrue(app.staticTexts["功课已毕"].exists)
            let shop = app.buttons["openSettlementShop"]
            if !shop.isHittable { app.swipeUp() }
            shop.tap()
            XCTAssertTrue(app.staticTexts["书斋商店"].waitForExistence(timeout: 5))
            app.buttons["studyPageBack"].tap()
            XCTAssertTrue(shop.waitForExistence(timeout: 5))
        }
        let rest = app.buttons["休息 5 分钟"]
        if !rest.isHittable { app.swipeUp() }
        rest.tap()
        let endRest = app.buttons["提前结束"]
        XCTAssertTrue(endRest.waitForExistence(timeout: 5))
        let nextRound = app.buttons["再学一轮"]
        if tablet {
            XCTAssertTrue(nextRound.exists)
            XCTAssertFalse(nextRound.isEnabled)
            capture("rest-tablet-portrait", app)
            XCUIDevice.shared.orientation = .landscapeLeft
            let landscape = NSPredicate { _, _ in app.frame.width > app.frame.height }
            let rotated = XCTNSPredicateExpectation(predicate: landscape, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 5), .completed)
            XCTAssertTrue(app.staticTexts["休息一下"].exists)
            XCTAssertTrue(endRest.isEnabled)
            capture("rest-tablet-landscape", app)
        } else {
            XCTAssertFalse(nextRound.exists)
        }
        capture("rest-countdown", app)
        if !endRest.isHittable { app.swipeUp() }
        endRest.tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["focusResult"].firstMatch.exists)
    }

    func testReportPeriodsAndSettings() {
        let tablet = UIDevice.current.userInterfaceIdiom == .pad
        if tablet { XCUIDevice.shared.orientation = .portrait }
        defer { if tablet { XCUIDevice.shared.orientation = .portrait } }
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES"]
        app.launch()
        app.buttons["tab-修行"].tap()
        if tablet {
            XCTAssertTrue(app.descendants(matching: .any)["practiceTabletTails"].firstMatch.exists)
        }
        capture("04-practice", app)
        app.buttons["practice-假期"].tap()
        let leaveRequest = app.buttons["请 1 天假"]
        XCTAssertTrue(leaveRequest.waitForExistence(timeout: 5))
        XCTAssertFalse(leaveRequest.isEnabled)
        XCTAssertTrue(app.staticTexts["已请的假期"].exists)
        capture("leave-empty-balance", app)
        app.buttons["studyPageBack"].tap()
        app.buttons["practice-学习报告"].tap()
        app.buttons["本周"].tap()
        XCTAssertTrue(app.staticTexts["这一周"].exists)
        app.buttons["本月"].tap()
        XCTAssertTrue(app.buttons["上个月"].exists)
        XCTAssertTrue(app.staticTexts["科目时长"].exists)
        let monthTitle = app.staticTexts["reportMonthTitle"]
        let currentMonthTitle = monthTitle.label
        let nextMonth = app.buttons["下个月"]
        XCTAssertFalse(nextMonth.isEnabled)
        app.buttons["上个月"].tap()
        XCTAssertNotEqual(monthTitle.label, currentMonthTitle)
        XCTAssertTrue(nextMonth.isEnabled)
        XCTAssertFalse(app.staticTexts["reportSelectedDay"].exists)
        app.buttons["reportDay-1"].tap()
        XCTAssertEqual(app.staticTexts["reportSelectedDay"].label.suffix(2), "1日")
        if !nextMonth.isHittable { app.swipeDown() }
        if nextMonth.isHittable {
            nextMonth.tap()
        } else {
            XCTAssertTrue(app.frame.contains(nextMonth.frame))
            nextMonth.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertEqual(monthTitle.label, currentMonthTitle)
        capture("05-report", app)
        if tablet {
            XCUIDevice.shared.orientation = .landscapeLeft
            let landscape = NSPredicate { _, _ in app.frame.width > app.frame.height }
            let rotated = XCTNSPredicateExpectation(predicate: landscape, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 5), .completed)
            let monthly = app.staticTexts["本月有效学习"]
            let calendar = app.buttons["上个月"]
            XCTAssertTrue(monthly.exists)
            XCTAssertTrue(calendar.exists)
            XCTAssertLessThan(monthly.frame.midX, calendar.frame.midX)
            let title = app.staticTexts["学习报告"]
            let monthTab = app.buttons["本月"]
            XCTAssertEqual(title.frame.midY, monthTab.frame.midY, accuracy: 6)
            let pinnedTitle = title.frame
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.73))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.38))
            from.press(forDuration: 0.05, thenDragTo: to)
            XCTAssertEqual(title.frame.midY, pinnedTitle.midY, accuracy: 2)
            XCTAssertEqual(title.frame.midY, monthTab.frame.midY, accuracy: 6)
            capture("report-tablet-landscape", app)
        }
        let settingsTab = app.buttons["tab-我的"]
        XCTAssertFalse(settingsTab.exists)
        let back = app.buttons["studyPageBack"]
        XCTAssertTrue(back.exists)
        if !back.isHittable { app.swipeDown() }
        back.tap()
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 8))
        settingsTab.tap()
        if tablet {
            XCTAssertTrue(app.staticTexts["学习天数"].exists)
            XCTAssertTrue(app.staticTexts["灵石"].exists)
            XCTAssertLessThan(app.staticTexts["学习天数"].frame.midX, app.buttons["openCameraCheck"].frame.midX)
            capture("settings-tablet-landscape", app)
        }
        XCTAssertTrue(app.switches["在座提醒"].exists)
        let tone = app.buttons["reminderTone"]
        if !tone.isHittable { app.swipeUp() }
        let originalTone = tone.value as? String
        tone.tap()
        for option in ["温柔", "严格", "幽默"] {
            XCTAssertTrue(app.buttons[option].waitForExistence(timeout: 5), "missing tone option: \(option)")
        }
        let currentTone: String = originalTone ?? "温柔"
        let nextTone: String = ["温柔", "严格", "幽默"].first(where: { $0 != currentTone }) ?? "严格"
        app.buttons[nextTone].tap()
        XCTAssertEqual(tone.value as? String, nextTone)
        tone.tap()
        XCTAssertTrue(app.buttons[currentTone].waitForExistence(timeout: 5))
        app.buttons[currentTone].tap()
        XCTAssertEqual(tone.value as? String, originalTone)
        capture("06-settings", app)
        let cameraCheck = app.buttons["openCameraCheck"]
        if !cameraCheck.isHittable { app.swipeUp() }
        cameraCheck.tap()
        XCTAssertTrue(app.buttons["开始自检"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["cameraCheckPreviewTitle"].exists)
    }

    func testSettingsEditorKeepsDraftsUntilSavedAndLetsYouSetAnInactiveReminderTime() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-reminderEnabled", "NO"]
        app.launch()
        app.buttons["tab-我的"].tap()

        let dailyGoal = app.buttons["editDailyGoal"]
        XCTAssertTrue(dailyGoal.waitForExistence(timeout: 5))
        let originalGoal = dailyGoal.value as? String
        dailyGoal.tap()
        let amount = app.staticTexts["dailyGoalDraft"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        let increase = app.buttons["增加半小时"]
        let decrease = app.buttons["减少半小时"]
        let adjustment = increase.isEnabled ? increase : decrease
        let undo = increase.isEnabled ? decrease : increase
        adjustment.tap()
        XCTAssertNotEqual(amount.label, originalGoal)
        app.buttons["取消"].tap()
        XCTAssertTrue(dailyGoal.waitForExistence(timeout: 5))
        XCTAssertEqual(dailyGoal.value as? String, originalGoal)

        dailyGoal.tap()
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        adjustment.tap()
        let newGoal = amount.label
        app.buttons["保存"].tap()
        XCTAssertTrue(dailyGoal.waitForExistence(timeout: 5))
        XCTAssertEqual(dailyGoal.value as? String, newGoal)

        dailyGoal.tap()
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        undo.tap()
        app.buttons["保存"].tap()
        let reminder = app.buttons["editDailyReminder"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 5))
        if !reminder.isHittable { app.swipeUp() }
        reminder.tap()
        let toggle = app.switches["dailyReminderSwitch"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
        let time = app.descendants(matching: .any)["dailyReminderTime"].firstMatch
        XCTAssertTrue(time.exists)
        XCTAssertTrue(time.isEnabled)
        app.buttons["取消"].tap()
    }

    func testTabletPrivacyPolicyContentsJumpToTheReadingPane() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("Tablet policy layout") }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES"]
        app.launch()
        let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            app.frame.width > app.frame.height
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 5), .completed)

        app.buttons["tab-我的"].tap()
        let policy = app.buttons["隐私政策"]
        XCTAssertTrue(policy.waitForExistence(timeout: 5))
        if !policy.isHittable { app.swipeUp() }
        policy.tap()
        let section = "五、你的权利"
        let entry = app.buttons[section]
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        if !entry.isHittable { app.swipeUp() }
        entry.tap()

        let heading = app.staticTexts["policyDocumentHeading-\(section)"]
        let scrolled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in heading.isHittable }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [scrolled], timeout: 5), .completed)
        XCTAssertLessThan(entry.frame.maxX, heading.frame.minX)
        XCTAssertTrue(app.buttons["studyPageBack"].isHittable)
        capture("privacy-policy-tablet-landscape", app)
    }

    func testUnconfiguredFeedbackOpensAndClosesOverSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES"]
        app.launch()
        app.buttons["tab-我的"].tap()
        let feedback = app.buttons["openFeedback"]
        for _ in 0..<3 where !feedback.isHittable { app.swipeUp() }
        feedback.tap()

        XCTAssertTrue(app.staticTexts["在线反馈暂未开放。"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["提交反馈"].exists)
        app.buttons["关闭"].tap()
        XCTAssertTrue(feedback.waitForExistence(timeout: 5))
    }

    func testShopPreservesPreviewsAndEquipsAnItemAfterPurchase() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES"]
        app.launch()
        app.buttons["tab-修行"].tap()
        app.buttons["practice-书斋商店"].tap()
        XCTAssertTrue(app.staticTexts["300 颗灵石"].waitForExistence(timeout: 5))
        let apply = app.buttons["shopApply"]
        app.buttons["decor-maple"].tap()
        XCTAssertFalse(apply.isEnabled)
        XCTAssertEqual(apply.label, "还差 300 颗灵石")
        app.buttons["蒲团"].tap()
        app.buttons["decor-bamboo"].tap()
        app.buttons["毛色"].tap()
        XCTAssertEqual(app.staticTexts["shopPreviewTitle"].label, "丹枫")
        app.buttons["蒲团"].tap()
        XCTAssertEqual(app.staticTexts["shopPreviewTitle"].label, "竹席")
        XCTAssertEqual(apply.label, "用 300 颗灵石兑换")
        if !apply.isHittable { app.swipeDown() }
        apply.tap()
        XCTAssertTrue(app.staticTexts["0 颗灵石"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["使用中"].exists)
        capture("07-shop", app)
    }

    func testSubjectManagementAndCustomDuration() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES"]
        app.launch()
        let picker = app.buttons["focusPicker"]
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCTAssertFalse(picker.exists)
            XCTAssertTrue(app.buttons["startFocus"].exists)
            XCTAssertTrue(app.staticTexts["今天已专注"].exists)
            capture("study-tablet-inline-picker", app)
        } else {
            picker.tap()
        }
        XCTAssertTrue(app.staticTexts["学什么"].waitForExistence(timeout: 5))
        app.buttons["+ 新科目"].tap()
        let input = app.textFields["输入新科目"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        for _ in 0..<2 where !input.isHittable { app.swipeUp() }
        if input.isHittable {
            input.tap()
        } else {
            XCTAssertTrue(app.frame.contains(input.frame))
            input.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        if UIDevice.current.userInterfaceIdiom == .pad {
            input.typeText("ReadingNotes\n")
        } else {
            input.typeText("ReadingNotes")
            app.buttons["添加"].tap()
        }
        let subject = app.buttons["subject-ReadingNotes"]
        XCTAssertTrue(subject.waitForExistence(timeout: 5))
        subject.press(forDuration: 1.2)
        app.buttons["删除科目"].tap()
        let deletion = app.alerts.buttons["删除"]
        XCTAssertTrue(deletion.waitForExistence(timeout: 5))
        deletion.tap()
        XCTAssertFalse(subject.exists)
        let custom = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "自定义")).firstMatch
        if !custom.isHittable { app.swipeUp() }
        custom.tap()
        let slider = app.sliders["customFocusDuration"]
        if !slider.isHittable { app.swipeUp() }
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        let initialDuration = slider.value as? String
        slider.adjust(toNormalizedSliderPosition: 0.5)
        capture("08-focus-picker", app)
        let newValue = slider.value as? String ?? ""
        XCTAssertNotEqual(newValue, initialDuration)
        let duration = Int(newValue.prefix(while: \.isNumber)) ?? 0
        XCTAssertTrue((10...120).contains(duration) && duration.isMultiple(of: 5), "Unexpected duration: \(newValue)")
        if !custom.isHittable { app.swipeDown() }
        custom.tap()
        XCTAssertEqual(slider.exists, UIDevice.current.userInterfaceIdiom != .pad)
    }

    private func pressHoldToStop(_ app: XCUIApplication) {
        let stop = app.buttons["holdToStop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 8))
        if !stop.isHittable { app.swipeUp() }
        XCTAssertTrue(stop.isHittable)
        stop.press(forDuration: 1.7)
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
