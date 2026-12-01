#if DEBUG
import Foundation

struct FocusPresenceReplay {
    private enum Scenario {
        case departure, obscuredAfterTurn, stalledThenUnavailable, systemInterruption
        case unavailable(CameraFrameAssessment.Reason)
    }

    private let scenario: Scenario
    private var second = 0
    private var advances = 0

    static var configured: Self? {
        switch ProcessInfo.processInfo.environment["NINGSHEN_UI_PRESENCE_REPLAY"] {
        case "departure": return Self(scenario: .departure)
        case "obscured-after-turn": return Self(scenario: .obscuredAfterTurn)
        case "permission-denied": return Self(scenario: .unavailable(.permission))
        case "camera-unavailable": return Self(scenario: .unavailable(.unavailable))
        case "camera-no-frames": return Self(scenario: .unavailable(.noFrames))
        case "stalled-then-unavailable": return Self(scenario: .stalledThenUnavailable)
        case "system-interruption": return Self(scenario: .systemInterruption)
        default: return nil
        }
    }

    mutating func advance() { advances += 1 }

    var canAdvanceSystemInterruption: Bool {
        if case .systemInterruption = scenario { return advances < 2 }
        return false
    }

    var canAdvanceFromPlacementHint: Bool {
        if case .stalledThenUnavailable = scenario { return true }
        return false
    }

    mutating func next(waitForAdvance: Bool = false) -> CameraFrameAssessment.Observation {
        defer { second += 1 }
        let time = Double(second)
        let transition = waitForAdvance ? advances > 0 : second >= 78
        switch scenario {
        case .departure:
            let away = second >= 16 && !transition
            return .init(reading: away ? .absent : .present(0), reason: away ? .absent : .present,
                         capturedAt: time, light: 125, faceCount: away ? 0 : 1, calibrated: true)
        case .obscuredAfterTurn:
            if transition {
                return .init(reading: .unverified, reason: .poorLighting, capturedAt: time, light: 12)
            }
            let away = second >= 16
            return .init(reading: away ? .absent : .present(0), reason: away ? .absent : .present,
                         capturedAt: time, light: 125, faceCount: away ? 0 : 1, calibrated: true)
        case .stalledThenUnavailable:
            if transition { return .init(reading: .unavailable, reason: .noFrames, capturedAt: time) }
            return .init(reading: .unverified, reason: .starting, capturedAt: time)
        case .systemInterruption:
            if advances == 1 { return .interrupted }
            return .init(reading: .present(0), reason: .present, capturedAt: time,
                         light: 125, faceCount: 1, calibrated: true)
        case .unavailable(let reason):
            return .init(reading: .unavailable, reason: reason, capturedAt: time)
        }
    }
}
#endif
