import UIKit
import XCTest

final class AccessibilityFlowTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private let ax5 = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    func testOnboardingPolicyLinksHaveLargeTouchTargets() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "NO"]
        app.launch()
        XCTAssertTrue(app.staticTexts["第一次见面"].waitForExistence(timeout: 8))
        let privacy = app.descendants(matching: .any)["onboardingPrivacyLink"].firstMatch
        for _ in 0..<4 where !privacy.isHittable { app.swipeUp() }
        let terms = app.descendants(matching: .any)["onboardingTermsLink"].firstMatch
        XCTAssertTrue(privacy.exists)
        XCTAssertTrue(terms.exists)
        XCTAssertGreaterThanOrEqual(privacy.frame.height, 44)
        XCTAssertGreaterThanOrEqual(terms.frame.height, 44)
    }

    func testStartFocusExposesCurrentSubjectAndDuration() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-minutes", "25", "-cameraEnabled", "NO"]
        app.launch()
        let start = app.buttons["startFocus"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertEqual(start.value as? String, "行测，25 分钟")
        if UIDevice.current.userInterfaceIdiom == .phone {
            let picker = app.buttons["focusPicker"]
            XCTAssertTrue(picker.exists)
            XCTAssertEqual(picker.value as? String, "行测，25 分钟")
        }
    }

    func testMonthCalendarTouchTargetsAndLegend() {
        let tablet = UIDevice.current.userInterfaceIdiom == .pad
        if tablet { XCUIDevice.shared.orientation = .portrait }
        defer { if tablet { XCUIDevice.shared.orientation = .portrait } }
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES"]
        app.launch()
        app.buttons["tab-修行"].tap()
        app.buttons["practice-学习报告"].tap()
        app.buttons["本月"].tap()
        let day = app.buttons["reportDay-1"]
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(day.frame.height, 44)
        XCTAssertGreaterThanOrEqual(day.frame.width, 44)
        let legend = app.descendants(matching: .any)["reportHeatLegend"].firstMatch
        XCTAssertTrue(legend.exists)
        XCTAssertTrue(legend.label.contains("120"))
    }

    func testSettingsMenusShowAllOptionsInOneTap() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES"]
        app.launch()
        app.buttons["tab-我的"].tap()

        let tone = app.buttons["reminderTone"]
        XCTAssertTrue(tone.waitForExistence(timeout: 5))
        for _ in 0..<3 where !tone.isHittable { app.swipeUp() }
        tone.tap()
        for option in ["温柔", "严格", "幽默"] {
            XCTAssertTrue(app.buttons[option].waitForExistence(timeout: 5), "missing tone option: \(option)")
        }
        app.buttons["温柔"].tap()

        let breakMenu = app.buttons["breakMinutes"]
        for _ in 0..<3 where !breakMenu.isHittable { app.swipeUp() }
        XCTAssertTrue(breakMenu.exists)
        breakMenu.tap()
        for option in ["不休息", "5 分钟", "10 分钟"] {
            XCTAssertTrue(app.buttons[option].waitForExistence(timeout: 5), "missing break option: \(option)")
        }
        app.buttons["5 分钟"].tap()

        let noise = app.buttons["noisePicker"]
        for _ in 0..<3 where !noise.isHittable { app.swipeUp() }
        XCTAssertTrue(noise.exists)
        noise.tap()
        for option in ["关", "细雨", "风铃", "山间溪流", "夜海潮汐", "围炉柴火", "温润棕噪"] {
            XCTAssertTrue(app.buttons[option].waitForExistence(timeout: 5), "missing noise option: \(option)")
        }
        app.buttons["温润棕噪"].tap()
        XCTAssertEqual(noise.value as? String, "温润棕噪")
    }

    func testTappableEndFocusButtonAsksForConfirmation() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "NO", "-minutes", "0", "-breakMinutes", "0"]
        app.launchEnvironment["NINGSHEN_UI_DISABLE_AUTO_DIM"] = "1"
        app.launch()
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.buttons["holdToStop"].waitForExistence(timeout: 15))
        let end = app.buttons["endFocusButton"]
        XCTAssertTrue(end.exists)
        for _ in 0..<3 where !end.isHittable { app.swipeUp() }
        XCTAssertTrue(end.isHittable)
        end.tap()
        XCTAssertTrue(app.buttons["再坚持一下"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["现在就结束吗？"].exists)
        app.buttons["结束本次"].tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 8))
    }

    func testFeedbackDialogHasVisibleCloseButton() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES"]
        app.launchEnvironment["NINGSHEN_UI_FEEDBACK_CONFIGURED"] = "1"
        app.launch()
        app.buttons["tab-我的"].tap()
        let feedback = app.buttons["openFeedback"]
        for _ in 0..<3 where !feedback.isHittable { app.swipeUp() }
        feedback.tap()
        XCTAssertTrue(app.buttons["提交反馈"].waitForExistence(timeout: 5))
        let close = app.buttons["closeFeedback"]
        XCTAssertTrue(close.exists)
        close.tap()
        XCTAssertTrue(feedback.waitForExistence(timeout: 5))
    }

    func testDynamicTypeAccessibilityHomeAndSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "NO", "-minutes", "25", "-breakMinutes", "0"] + ax5
        app.launch()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 8))
        capture("ax5-home", app)
        app.buttons["tab-我的"].tap()
        XCTAssertTrue(app.staticTexts["我的"].waitForExistence(timeout: 5))
        capture("ax5-settings", app)
        app.swipeUp()
        capture("ax5-settings-scrolled", app)
    }

    func testDynamicTypeAccessibilityReport() {
        let tablet = UIDevice.current.userInterfaceIdiom == .pad
        if tablet { XCUIDevice.shared.orientation = .portrait }
        defer { if tablet { XCUIDevice.shared.orientation = .portrait } }
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES"] + ax5
        app.launch()
        app.buttons["tab-修行"].tap()
        let report = app.buttons["practice-学习报告"]
        for _ in 0..<4 where !report.isHittable { app.swipeUp() }
        XCTAssertTrue(report.isHittable)
        report.tap()
        XCTAssertTrue(app.buttons["本月"].waitForExistence(timeout: 5))
        app.buttons["本月"].tap()
        capture("ax5-report-month", app)
        app.swipeUp()
        capture("ax5-report-month-scrolled", app)
    }

    func testDynamicTypeAccessibilityFocusAndEnd() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "NO", "-minutes", "0", "-breakMinutes", "0"] + ax5
        app.launchEnvironment["NINGSHEN_UI_DISABLE_AUTO_DIM"] = "1"
        app.launch()
        let start = app.buttons["startFocus"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        for _ in 0..<5 where !start.isHittable { app.swipeUp() }
        XCTAssertTrue(start.isHittable)
        start.tap()
        XCTAssertTrue(app.buttons["holdToStop"].waitForExistence(timeout: 15))
        capture("ax5-focus", app)
        var end = app.buttons["endFocusButton"]
        for _ in 0..<3 where !end.isHittable { app.swipeUp() }
        XCTAssertTrue(end.exists)
        end.tap()
        XCTAssertTrue(app.buttons["再坚持一下"].waitForExistence(timeout: 5))
        capture("ax5-focus-confirm", app)
        app.buttons["再坚持一下"].tap()
        XCTAssertTrue(app.buttons["holdToStop"].waitForExistence(timeout: 5))
        end = app.buttons["endFocusButton"]
        for _ in 0..<3 where !end.isHittable { app.swipeUp() }
        end.tap()
        app.buttons["结束本次"].tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 8))
    }

    func testDynamicTypeAccessibilityOnboarding() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "NO"] + ax5
        app.launch()
        XCTAssertTrue(app.staticTexts["第一次见面"].waitForExistence(timeout: 8))
        capture("ax5-onboarding", app)
        app.swipeUp()
        capture("ax5-onboarding-scrolled", app)
    }

    func testDynamicTypeAccessibilitySettlement() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "NO", "-minutes", "1", "-breakMinutes", "5",
                               "-examName", "模拟考试", "-examDay", "2099-01-01"] + ax5
        app.launchEnvironment["NINGSHEN_UI_DISABLE_AUTO_DIM"] = "1"
        app.launch()
        let start = app.buttons["startFocus"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        for _ in 0..<5 where !start.isHittable { app.swipeUp() }
        start.tap()
        XCTAssertTrue(app.buttons["holdToStop"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.descendants(matching: .any)["focusResult"].firstMatch.waitForExistence(timeout: 120))
        capture("ax5-settlement", app)
        app.swipeUp()
        capture("ax5-settlement-scrolled", app)
    }

    func testReminderDeniedInSettingsExplainsAndOffersSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-reminderEnabled", "NO"]
        app.launchEnvironment["NINGSHEN_UI_REMINDER_DENIED"] = "1"
        app.launch()
        app.buttons["tab-我的"].tap()
        let reminder = app.buttons["editDailyReminder"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 5))
        if !reminder.isHittable { app.swipeUp() }
        reminder.tap()
        let toggle = app.switches["dailyReminderSwitch"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.tap()
        app.buttons["保存"].tap()
        XCTAssertTrue(app.staticTexts["请在 iOS 设置中允许凝神发送通知。"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["openReminderSettings"].firstMatch.exists)
        XCTAssertEqual(toggle.value as? String, "0")
        app.buttons["取消"].tap()
    }

    func testReminderDeniedDuringOnboardingShowsNoticeAndRecovery() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "NO"]
        app.launchEnvironment["NINGSHEN_UI_REMINDER_DENIED"] = "1"
        app.launch()
        XCTAssertTrue(app.staticTexts["第一次见面"].waitForExistence(timeout: 8))
        let consent = app.switches["我已阅读并同意隐私政策和用户协议"]
        for _ in 0..<4 where !consent.isHittable { app.swipeUp() }
        consent.tap()
        let next = app.buttons["goalSetupNext"]
        if !next.isHittable { app.swipeUp() }
        next.tap()
        XCTAssertTrue(app.staticTexts["定一个修行目标"].waitForExistence(timeout: 5))
        let finish = app.buttons["开始修行"]
        for _ in 0..<4 where !finish.isHittable { app.swipeUp() }
        finish.tap()
        XCTAssertTrue(app.staticTexts["onboardingReminderNotice"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["openReminderSettings"].firstMatch.exists)
        XCTAssertEqual(app.switches["每天提醒我"].value as? String, "0")
        finish.tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 8))
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
