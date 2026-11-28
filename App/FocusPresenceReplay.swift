#if DEBUG
import Foundation

struct FocusPresenceReplay {
    private let unavailableReason: CameraFrameAssessment.Reason?
    private var second = 0

    static var configured: Self? {
        switch ProcessInfo.processInfo.environment["NINGSHEN_UI_PRESENCE_REPLAY"] {
        case "departure": return Self(unavailableReason: nil)
        case "permission-denied": return Self(unavailableReason: .permission)
        case "camera-unavailable": return Self(unavailableReason: .unavailable)
        default: return nil
        }
    }

    mutating func next() -> CameraFrameAssessment.Observation {
        defer { second += 1 }
        if let unavailableReason {
            return .init(reading: .unavailable, reason: unavailableReason, capturedAt: Double(second))
        }
        let away = (16..<78).contains(second)
        return .init(reading: away ? .absent : .present(0), reason: away ? .absent : .present,
                     capturedAt: Double(second), light: 125, faceCount: away ? 0 : 1, calibrated: true)
    }
}
#endif
