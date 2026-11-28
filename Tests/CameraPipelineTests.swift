import XCTest
import UIKit
import Vision
@testable import NingShen

final class CameraPipelineTests: XCTestCase {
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

    func testInvalidFacesAndVisionFailureExposeDistinctReasons() {
        var assessor = CameraFrameAssessment()
        let small = CameraFrameAssessment.Face(confidence: 0.92,
            bounds: CGRect(x: 0.4, y: 0.4, width: 0.08, height: 0.08), yaw: nil)
        XCTAssertEqual(assessor.assess(at: 0, light: 120, faces: [small]).reason, .facePosition)
        XCTAssertEqual(assessor.assess(at: 1, light: 120, faces: [centered, small]).reason, .multipleFaces)
        XCTAssertEqual(assessor.assess(at: 2, light: 120, faces: nil).reason, .processingFailed)
        XCTAssertEqual(assessor.assess(at: 3, light: nil, faces: nil).reason, .invalidFrame)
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
            _ = assessor.assess(at: Double(index), light: 128, faces: faces)
        }
        XCTAssertEqual(assessor.assess(at: 5, light: 128, faces: empty).reading, .absent)
    }

    func testSustainedTurnCannotLearnItselfIntoTheNeutralPose() {
        var assessor = CameraFrameAssessment()
        var monitor = PresenceMonitor()
        var clock = FocusClock(targetSeconds: 0)
        let turned = CameraFrameAssessment.Face(confidence: 0.95, bounds: centered.bounds, yaw: 65)
        for index in 0...56 {
            let time = Double(index)
            let face = index < 15 ? centered : turned
            let sample = assessor.assess(at: time, light: 120, faces: [face])
            clock.update(at: time, presence: monitor.evaluate(sample, at: time))
            if index == 35 { XCTAssertTrue(clock.waiting) }
        }
        XCTAssertEqual(monitor.yawReference, 12)
        XCTAssertTrue(clock.showReminder)
        XCTAssertEqual(clock.interruptionKind, .turned)
        clock.markFalseAlarm()
        monitor.resetYaw()
        XCTAssertFalse(clock.showReminder)
        XCTAssertFalse(monitor.yawReady)
        XCTAssertEqual(clock.reminders, 0)
    }
}
