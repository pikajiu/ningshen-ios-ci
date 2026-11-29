#if DEBUG
import Foundation

struct FocusPresenceReplay {
    private enum Scenario {
        case departure, obscuredAfterTurn, stalledThenUnavailable, unavailable(CameraFrameAssessment.Reason)
    }

    private let scenario: Scenario
    private var second = 0
    private var manuallyAdvanced = false

    static var configured: Self? {
        switch ProcessInfo.processInfo.environment["NINGSHEN_UI_PRESENCE_REPLAY"] {
        case "departure": return Self(scenario: .departure)
        case "obscured-after-turn": return Self(scenario: .obscuredAfterTurn)
        case "permission-denied": return Self(scenario: .unavailable(.permission))
        case "camera-unavailable": return Self(scenario: .unavailable(.unavailable))
        case "camera-no-frames": return Self(scenario: .unavailable(.noFrames))
        case "stalled-then-unavailable": return Self(scenario: .stalledThenUnavailable)
        default: return nil
        }
    }

    mutating func advance() { manuallyAdvanced = true }

    var canAdvanceFromPlacementHint: Bool {
        if case .stalledThenUnavailable = scenario { return true }
        return false
    }

    mutating func next(waitForAdvance: Bool = false) -> CameraFrameAssessment.Observation {
        defer { second += 1 }
        let time = Double(second)
        let transition = waitForAdvance ? manuallyAdvanced : second >= 78
        switch scenario {
        case .departure:
            let away = second >= 16 && !transition
            return .init(reading: away ? .absent : .present(0), reason: away ? .absent : .present,
                         capturedAt: time, light: 125, faceCount: away ? 0 : 1, calibrated: true)
        case .obscuredAfterTurn:
            if transition {
                return .init(reading: .unverified, reason: .poorLighting, capturedAt: time, light: 12)
            }
            return .init(reading: .present(second >= 16 ? 55 : 0), reason: .present,
                         capturedAt: time, light: 125, faceCount: 1, calibrated: true)
        case .stalledThenUnavailable:
            if transition { return .init(reading: .unavailable, reason: .noFrames, capturedAt: time) }
            return .init(reading: .unverified, reason: .starting, capturedAt: time)
        case .unavailable(let reason):
            return .init(reading: .unavailable, reason: reason, capturedAt: time)
        }
    }
}
#endif
