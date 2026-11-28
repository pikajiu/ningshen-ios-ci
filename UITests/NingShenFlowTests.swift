import UIKit
import XCTest

final class NingShenFlowTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testCameraReplayShowsReminderAndTrustedRecovery() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "YES", "-minutes", "0", "-breakMinutes", "0"]
        app.launchEnvironment["NINGSHEN_UI_PRESENCE_REPLAY"] = "departure"
        app.launch()
        app.buttons["startFocus"].tap()
        let reminder = app.staticTexts["focusDistractionReminder"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 18))
        XCTAssertTrue(reminder.label.contains("你离开了"))
        capture("camera-replay-reminder", app)
        let recovery = app.staticTexts["focusRecoveryNotice"]
        XCTAssertTrue(recovery.waitForExistence(timeout: 12))
        XCTAssertTrue(recovery.label.contains("欢迎回来"))
        XCTAssertFalse(reminder.exists)
        capture("camera-replay-recovery", app)
    }

    func testCameraFallbackOffersSettingsOnlyForMissingPermission() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "YES", "-minutes", "0"]
        for (scenario, expectedText, offersSettings) in [
            ("permission-denied", "摄像头没开", true),
            ("camera-unavailable", "阿凝暂时看不清", false)
        ] {
            app.launchEnvironment["NINGSHEN_UI_PRESENCE_REPLAY"] = scenario
            app.launch()
            app.buttons["startFocus"].tap()
            let fallback = app.staticTexts["focusCameraFallback"]
            XCTAssertTrue(fallback.waitForExistence(timeout: 12))
            XCTAssertTrue(fallback.label.contains(expectedText))
            XCTAssertTrue(app.staticTexts["仅计时模式"].exists)
            XCTAssertEqual(app.descendants(matching: .any)["openFocusCameraSettings"].firstMatch.exists, offersSettings)
            app.terminate()
        }
    }

    func testFirstRunCreatesGoal() {
        let app = XCUIApplication()
        app.launch()
        let heading = app.staticTexts["第一次见面"]
        XCTAssertTrue(heading.waitForExistence(timeout: 8))
        capture("00-onboarding", app)
        app.switches["我已阅读并同意隐私政策和用户协议"].tap()
        app.buttons["继续"].tap()
        XCTAssertTrue(app.staticTexts["定一个修行目标"].waitForExistence(timeout: 5))
        app.buttons["继续"].tap()
        XCTAssertTrue(app.staticTexts["九条尾巴的时间表"].waitForExistence(timeout: 5))
        let finish = app.buttons["开始修行"]
        if !finish.isHittable { app.swipeUp() }
        finish.tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 8))
    }

    func testStartUnlimitedFocusAndDiscardShortSession() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "NO", "-minutes", "0", "-breakMinutes", "0"]
        app.launch()
        let start = app.buttons["startFocus"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        capture("01-study", app)
        start.tap()
        let stop = app.buttons["holdToStop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["仅计时模式"].waitForExistence(timeout: 8))
        capture("02-focus", app)
        stop.press(forDuration: 1.7)
        app.alerts.buttons["结束本次"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 8))
    }

    func testTimerCompletesAndReturnsToStudy() {
        let tablet = UIDevice.current.userInterfaceIdiom == .pad
        if tablet { XCUIDevice.shared.orientation = .portrait }
        defer { if tablet { XCUIDevice.shared.orientation = .portrait } }
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES", "-cameraEnabled", "NO", "-minutes", "1", "-breakMinutes", "5"]
        app.launch()
        app.buttons["startFocus"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["focusResult"].firstMatch.waitForExistence(timeout: 80))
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
        XCTAssertTrue(app.descendants(matching: .any)["focusResult"].firstMatch.waitForExistence(timeout: 5))
        if tablet { capture("settlement-tablet-landscape", app) }
        if !app.buttons["完成"].isHittable { app.swipeUp() }
        app.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["startFocus"].waitForExistence(timeout: 8))
    }

    func testReportPeriodsAndSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES"]
        app.launch()
        app.buttons["tab-修行"].tap()
        capture("04-practice", app)
        app.buttons["practice-学习报告"].tap()
        app.buttons["本周"].tap()
        XCTAssertTrue(app.staticTexts["这一周"].exists)
        app.buttons["本月"].tap()
        XCTAssertTrue(app.buttons["上个月"].exists)
        XCTAssertTrue(app.staticTexts["科目时长"].exists)
        capture("05-report", app)
        XCTAssertFalse(app.buttons["tab-我的"].exists)
        let back = app.buttons["studyPageBack"]
        XCTAssertTrue(back.exists)
        if !back.isHittable { app.swipeDown() }
        back.tap()
        app.buttons["tab-我的"].tap()
        XCTAssertTrue(app.switches["在座提醒"].exists)
        let tone = app.buttons["reminderTone"]
        if !tone.isHittable { app.swipeUp() }
        let originalTone = tone.value as? String
        tone.tap()
        XCTAssertNotEqual(tone.value as? String, originalTone)
        tone.tap()
        tone.tap()
        XCTAssertEqual(tone.value as? String, originalTone)
        capture("06-settings", app)
        let cameraCheck = app.buttons["openCameraCheck"]
        if !cameraCheck.isHittable { app.swipeUp() }
        cameraCheck.tap()
        XCTAssertTrue(app.buttons["开始自检"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["cameraCheckPreviewTitle"].exists)
    }

    func testShopConfirmsPurchaseAndUpdatesBalance() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES"]
        app.launch()
        app.buttons["tab-修行"].tap()
        app.buttons["practice-书斋商店"].tap()
        XCTAssertTrue(app.staticTexts["300 颗灵石"].waitForExistence(timeout: 5))
        app.buttons["蒲团"].tap()
        app.buttons["decor-bamboo"].tap()
        let buy = app.buttons["用 300 颗灵石兑换"]
        if !buy.isHittable { app.swipeUp() }
        buy.tap()
        app.alerts.buttons["兑换"].tap()
        XCTAssertTrue(app.staticTexts["0 颗灵石"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["使用中"].exists)
        capture("07-shop", app)
    }

    func testSubjectManagementAndCustomDuration() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboarded", "YES"]
        app.launch()
        app.buttons["选择科目和时长"].tap()
        app.buttons["+ 新科目"].tap()
        let input = app.textFields["输入新科目"]
        input.tap()
        input.typeText("Reading")
        app.buttons["添加"].tap()
        let subject = app.buttons["subject-Reading"]
        XCTAssertTrue(subject.waitForExistence(timeout: 5))
        subject.press(forDuration: 1.2)
        app.buttons["删除科目"].tap()
        app.alerts.buttons["删除"].tap()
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
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
