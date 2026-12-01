import Foundation

struct PresenceQuality {
    enum Status: Hashable { case good, unseen, flicker, stalled }
    private var samples: [Bool?] = []
    private var freshCount = 0
    private var hasSeenFace = false
    private var staleSeconds = 0

    mutating func update(_ present: Bool?) -> Status {
        samples.append(present)
        if samples.count > 60 { samples.removeFirst() }
        if let present {
            freshCount += 1
            hasSeenFace = hasSeenFace || present
            staleSeconds = 0
        } else {
            staleSeconds += 1
        }
        if staleSeconds >= 8 { return .stalled }
        if freshCount >= 20 && !hasSeenFace { return .unseen }
        let fresh = samples.compactMap { $0 }
        guard fresh.count >= 30 else { return .good }
        let ratio = Double(fresh.filter { $0 }.count) / Double(fresh.count)
        let switches = zip(fresh, fresh.dropFirst()).filter { $0.0 != $0.1 }.count
        return (0.15...0.75).contains(ratio) && switches >= 8 ? .flicker : .good
    }
}

struct YawBaseline {
    private var samples: [Double] = []
    private(set) var reference: Double?
    var ready: Bool { reference != nil }

    mutating func record(_ yaw: Double) {
        guard yaw.isFinite else { return }
        samples.append(yaw)
        if samples.count > 180 { samples.removeFirst() }
        if samples.count >= 15 {
            let sorted = samples.sorted()
            reference = (sorted[sorted.count / 2] + sorted[(sorted.count - 1) / 2]) / 2
        }
    }

    func isTurned(_ yaw: Double) -> Bool {
        yaw.isFinite && (reference.map { abs(yaw - $0) > 40 } ?? false)
    }
}

struct PresenceMonitor {
    private var quality = PresenceQuality()
    private var yaw = YawBaseline()
    private var sampledAt = -Double.infinity
    private(set) var status = PresenceQuality.Status.good
    private(set) var since: TimeInterval = 0
    var yawReady: Bool { yaw.ready }
    var yawReference: Double? { yaw.reference }

    mutating func resetYaw() { yaw = YawBaseline() }

    mutating func evaluate(_ observation: CameraFrameAssessment.Observation, at now: TimeInterval) -> FocusClock.Presence {
        let reading = observation.reading(at: now)
        let turned: Bool
        if case .present(let pose) = reading, let pose {
            turned = yaw.isTurned(pose)
        } else {
            turned = false
        }
        if now - sampledAt >= 1, reading != .unavailable {
            sampledAt = now
            let next: PresenceQuality.Status
            switch reading {
            case .present(let pose):
                next = quality.update(true)
                if next == .good, let pose { yaw.record(pose) }
            case .absent, .noFace:
                next = quality.update(false)
            case .unverified, .unavailable:
                // 拍到了脸但位置或人数不可用：画面本身有效，按“没认出你”计入，提示挪屏幕而不是“看不到画面”。
                next = quality.update(observation.showsUnusableFace && observation.isFresh(at: now) ? false : nil)
            }
            if next != status {
                status = next
                since = now
            }
        }

        guard status == .good else { return .unverified }
        switch reading {
        case .present: return turned ? .turned : .present
        case .absent: return .absent
        case .unverified, .noFace, .unavailable: return .unverified
        }
    }
}
