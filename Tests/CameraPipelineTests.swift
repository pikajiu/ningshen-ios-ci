import XCTest
import UIKit
import Vision
@testable import NingShen

final class CameraPipelineTests: XCTestCase {
    func testFrameTimeoutRestartsAfterCameraDeliversAFrame() {
        let initial = CameraFrameWatchdog(startedAt: 10)
        XCTAssertFalse(initial.hasTimedOut(at: 17.9))
        XCTAssertTrue(initial.hasTimedOut(at: 18))

        var watchdog = CameraFrameWatchdog(startedAt: 10)
        XCTAssertFalse(watchdog.hasTimedOut(at: 17.9))
        watchdog.receiveFrame(at: 17.9)
        XCTAssertFalse(watchdog.hasTimedOut(at: 25))
        XCTAssertTrue(watchdog.hasTimedOut(at: 26))
    }

    private let centered = CameraFrameAssessment.Face(confidence: 0.95,
        bounds: CGRect(x: 0.29, y: 0.29, width: 0.42, height: 0.42), yaw: 12)

    func testNoFaceBeforeCalibrationCannotPauseOrCountAReminder() {
        var assessor = CameraFrameAssessment()
        var monitor = PresenceMonitor()
        var clock = FocusClock(targetSeconds: 0)
        for second in 0...45 {
            let time = Double(second)
            let sample = assessor.assess(at: time, light: 120, faces: [])
            XCTAssertEqual(sample.reason, .noBaseline)
            clock.update(at: time, presence: monitor.evaluate(sample, at: time))
        }
        XCTAssertEqual(monitor.status, .unseen)
        XCTAssertEqual(clock.focused, 45)
        XCTAssertEqual(clock.reminders, 0)
        XCTAssertFalse(clock.showReminder)
    }

    func testStableFaceThenDeparturePausesRemindsAndResumes() {
        var assessor = CameraFrameAssessment()
        var monitor = PresenceMonitor()
        var clock = FocusClock(targetSeconds: 0)
        for second in 0...48 {
            let time = Double(second)
            let sample = assessor.assess(at: time, light: 120, faces: second <= 15 ? [centered] : [])
            clock.update(at: time, presence: monitor.evaluate(sample, at: time))
            if second == 25 { XCTAssertFalse(clock.waiting) }
            if second == 26 { XCTAssertTrue(clock.waiting) }
            if second == 46 { XCTAssertTrue(clock.showReminder) }
        }
        XCTAssertEqual(clock.focused, 25)
        let returnSample = assessor.assess(at: 49, light: 120, faces: [centered])
        XCTAssertEqual(clock.update(at: 49, presence: monitor.evaluate(returnSample, at: 49)),
                       .init(kind: .absent, seconds: 33))
        XCTAssertFalse(clock.waiting)
        XCTAssertFalse(clock.showReminder)
        XCTAssertEqual(clock.reminders, 1)
        XCTAssertEqual(clock.focused, 26)
    }

    func testUntrustedFrameResumesWithoutAnnouncingAConfirmedReturn() {
        var clock = FocusClock(targetSeconds: 0)
        for second in 0...12 {
            XCTAssertNil(clock.update(at: Double(second), presence: .absent))
        }
        XCTAssertTrue(clock.waiting)
        XCTAssertNil(clock.update(at: 13, presence: .unverified))
        XCTAssertFalse(clock.waiting)
        XCTAssertEqual(clock.focused, 11)
        XCTAssertEqual(clock.reminders, 0)
    }

    func testSystemInterruptionInvalidatesPreviewAndCannotTurnIntoAnAbsence() {
        var monitor = PresenceMonitor()
        var clock = FocusClock(targetSeconds: 0)
        let lastFrame = CameraFrameAssessment.Observation(reading: .present(0), reason: .present,
                                                          capturedAt: 0, calibrated: true)
        XCTAssertTrue(lastFrame.isFresh(at: 1.9))
        XCTAssertFalse(lastFrame.isFresh(at: 2))
        XCTAssertFalse(CameraFrameAssessment.Observation.interrupted.isFresh(at: 1))
        clock.update(at: 0, presence: monitor.evaluate(lastFrame, at: 0))
        for second in 1...45 {
            let time = Double(second)
            XCTAssertNil(clock.update(at: time, presence: monitor.evaluate(.interrupted, at: time)))
        }
        XCTAssertFalse(clock.waiting)
        XCTAssertFalse(clock.showReminder)
        XCTAssertEqual(clock.reminders, 0)
        XCTAssertEqual(clock.focused, 45)
    }

    func testLowLightObstructionAndStaleFramesCannotBecomeAbsence() {
        var assessor = CameraFrameAssessment()
        for second in 0...4 { _ = assessor.assess(at: Double(second), light: 120, faces: [centered]) }
        XCTAssertEqual(assessor.assess(at: 5, light: 155, faces: []).reason, .lightChanged)
        XCTAssertEqual(assessor.assess(at: 6, light: 20, faces: nil).reason, .poorLighting)
        XCTAssertEqual(assessor.assess(at: 7, light: 120, faces: []).reading, .noFace)
        for second in 8...12 { _ = assessor.assess(at: Double(second), light: 120, faces: [centered]) }
        let away = assessor.assess(at: 13, light: 120, faces: [])
        XCTAssertEqual(away.reading(at: 14.9), .absent)
        XCTAssertEqual(away.reading(at: 15), .unverified)
        XCTAssertEqual(assessor.assess(at: 17, light: 120, faces: []).reading, .noFace)
    }

    func testLightingChangeRequiresAnotherVisibleFaceEvenAfterBrightnessReturns() {
        var assessor = CameraFrameAssessment()
        var monitor = PresenceMonitor()
        var clock = FocusClock(targetSeconds: 0)
        for second in 0...50 {
            let time = Double(second)
            let light: Double = second == 5 ? 155 : 120
            let sample = assessor.assess(at: time, light: light, faces: second < 5 ? [centered] : [])
            if second == 5 { XCTAssertEqual(sample.reason, .lightChanged) }
            if second > 5 { XCTAssertEqual(sample.reason, .noBaseline) }
            clock.update(at: time, presence: monitor.evaluate(sample, at: time))
        }
        XCTAssertEqual(clock.focused, 50)
        XCTAssertFalse(clock.waiting)
        XCTAssertEqual(clock.reminders, 0)

        for second in 51...55 {
            _ = assessor.assess(at: Double(second), light: 120, faces: [centered])
        }
        XCTAssertEqual(assessor.assess(at: 56, light: 120, faces: []).reading, .absent)
        XCTAssertEqual(assessor.assess(at: 58, light: 120, faces: []).reason, .noBaseline)
    }

    func testCoveredLensWithNormalAverageBrightnessCannotBeCountedAsAbsence() {
        var clear = CameraFrameAssessment.LuminanceSamples()
        var covered = CameraFrameAssessment.LuminanceSamples()
        for index in 0..<64 {
            clear.add(index.isMultiple(of: 2) ? 95 : 145)
            covered.add(index.isMultiple(of: 2) ? 118 : 122)
        }
        XCTAssertEqual(clear.average, covered.average)
        XCTAssertEqual(clear.contrast, 25)
        XCTAssertEqual(covered.contrast, 2)

        var assessor = CameraFrameAssessment()
        var monitor = PresenceMonitor()
        var clock = FocusClock(targetSeconds: 0)
        for second in 0...45 {
            let time = Double(second)
            let visible = second < 5
            let frame = visible ? clear : covered
            let sample = assessor.assess(at: time, light: frame.average, contrast: frame.contrast,
                                         faces: visible ? [centered] : [])
            if !visible {
                XCTAssertEqual(sample.reason, .lowContrast)
                XCTAssertEqual(sample.faceCount, 0)
                XCTAssertFalse(sample.calibrated)
            }
            clock.update(at: time, presence: monitor.evaluate(sample, at: time))
        }
        XCTAssertEqual(clock.focused, 45)
        XCTAssertFalse(clock.waiting)
        XCTAssertEqual(clock.reminders, 0)
        let uncovered = assessor.assess(at: 46, light: clear.average, contrast: clear.contrast, faces: [])
        XCTAssertEqual(uncovered.reason, .noBaseline)
        let face = assessor.assess(at: 47, light: covered.average, contrast: covered.contrast, faces: [centered])
        XCTAssertEqual(face.reading, .present(centered.yaw))
    }

    func testInvalidFacesAndVisionFailureExposeDistinctReasons() {
        var assessor = CameraFrameAssessment()
        let small = CameraFrameAssessment.Face(confidence: 0.92,
            bounds: CGRect(x: 0.4, y: 0.4, width: 0.08, height: 0.08), yaw: nil)
        XCTAssertEqual(assessor.assess(at: 0, light: 120, faces: [small]).reason, .facePosition)
        XCTAssertEqual(assessor.assess(at: 1, light: 120, faces: [centered, small]).reason, .multipleFaces)
        XCTAssertEqual(assessor.assess(at: 2, light: 120, faces: nil).reason, .processingFailed)
        XCTAssertEqual(assessor.assess(at: 3, light: nil, faces: nil).reason, .invalidFrame)
    }

    func testOffCenterOrExtraFacesAskToMoveTheScreenInsteadOfReportingNoPicture() {
        let offCenter = CameraFrameAssessment.Face(confidence: 0.95,
            bounds: CGRect(x: 0.82, y: 0.3, width: 0.16, height: 0.16), yaw: 0)
        var assessor = CameraFrameAssessment()
        var monitor = PresenceMonitor()
        var clock = FocusClock(targetSeconds: 0)
        for second in 0...45 {
            let time = Double(second)
            let faces = second.isMultiple(of: 2) ? [offCenter] : [centered, offCenter]
            let sample = assessor.assess(at: time, light: 120, faces: faces)
            XCTAssertEqual(sample.reading, .unverified)
            XCTAssertNotEqual(monitor.status, .stalled)
            clock.update(at: time, presence: monitor.evaluate(sample, at: time))
        }
        XCTAssertEqual(monitor.status, .unseen)
        XCTAssertEqual(clock.focused, 45)
        XCTAssertEqual(clock.reminders, 0)
        XCTAssertFalse(clock.waiting)

        var dark = PresenceMonitor()
        var darkAssessor = CameraFrameAssessment()
        for second in 0...10 {
            let time = Double(second)
            _ = dark.evaluate(darkAssessor.assess(at: time, light: 20, faces: nil), at: time)
        }
        XCTAssertEqual(dark.status, .stalled)
    }

    func testMissingYawNeverUsesThePreviousTurnDecision() {
        var assessor = CameraFrameAssessment()
        var monitor = PresenceMonitor()
        for second in 0..<15 {
            let time = Double(second)
            XCTAssertEqual(monitor.evaluate(assessor.assess(at: time, light: 120, faces: [centered]), at: time), .present)
        }
        XCTAssertTrue(monitor.yawReady)
        let turned = CameraFrameAssessment.Face(confidence: 0.95, bounds: centered.bounds, yaw: 62)
        XCTAssertEqual(monitor.evaluate(assessor.assess(at: 15, light: 120, faces: [turned]), at: 15), .turned)
        let missingYaw = CameraFrameAssessment.Face(confidence: 0.95, bounds: centered.bounds, yaw: nil)
        XCTAssertEqual(monitor.evaluate(assessor.assess(at: 15.5, light: 120, faces: [missingYaw]), at: 15.5), .present)
    }

    func testAppleVisionRecognizesARealImageAndAnEmptyFrame() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "astronaut", withExtension: "png"))
        let fixture = try XCTUnwrap(UIImage(contentsOfFile: url.path)?.cgImage)
        let detection = CameraFaceDetection()
        let faces = try detection.detect(using: VNImageRequestHandler(cgImage: fixture, orientation: .up))
        XCTAssertEqual(faces.count, 1)
        let face = try XCTUnwrap(faces.first)
        XCTAssertGreaterThan(face.bounds.width, 0.13)
        XCTAssertNotNil(face.yaw)

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256))
        let blank = try XCTUnwrap(renderer.image { context in
            UIColor.gray.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
        }.cgImage)
        let empty = try detection.detect(using: VNImageRequestHandler(cgImage: blank, orientation: .up))
        XCTAssertTrue(empty.isEmpty)

        var assessor = CameraFrameAssessment()
        for index in 0..<5 {
            let sample = assessor.assess(at: Double(index), light: 128, contrast: 25, faces: faces)
            if index == 4 { XCTAssertTrue(sample.calibrated) }
        }
        let uniform = assessor.assess(at: 5, light: 128, contrast: 0, faces: empty)
        XCTAssertEqual(uniform.reading, .unverified)
        XCTAssertEqual(uniform.reason, .lowContrast)
    }

    func testTrustedTurnRemindsBeforeTheRollingBaselineAdapts() {
        var assessor = CameraFrameAssessment()
        var monitor = PresenceMonitor()
        var clock = FocusClock(targetSeconds: 0)
        let turned = CameraFrameAssessment.Face(confidence: 0.95, bounds: centered.bounds, yaw: 65)
        for index in 0...220 {
            let time = Double(index)
            let face = index < 180 ? centered : turned
            let sample = assessor.assess(at: time, light: 120, faces: [face])
            clock.update(at: time, presence: monitor.evaluate(sample, at: time))
            if index == 199 { XCTAssertFalse(clock.waiting) }
            if index == 200 { XCTAssertTrue(clock.waiting) }
        }
        XCTAssertEqual(monitor.yawReference, 12)
        XCTAssertTrue(clock.showReminder)
        XCTAssertEqual(clock.interruptionKind, .turned)
        for index in 221...269 {
            let time = Double(index)
            let sample = assessor.assess(at: time, light: 120, faces: [turned])
            XCTAssertNil(clock.update(at: time, presence: monitor.evaluate(sample, at: time)))
        }
        XCTAssertEqual(monitor.yawReference, 38.5)
        let sample = assessor.assess(at: 270, light: 120, faces: [turned])
        XCTAssertEqual(clock.update(at: 270, presence: monitor.evaluate(sample, at: 270)),
                       .init(kind: .turned, seconds: 90))
        XCTAssertEqual(monitor.yawReference, 65)
        XCTAssertFalse(clock.waiting)
        XCTAssertFalse(clock.showReminder)
        XCTAssertEqual(clock.reminders, 1)
        monitor.resetYaw()
        XCTAssertFalse(monitor.yawReady)
    }
}
