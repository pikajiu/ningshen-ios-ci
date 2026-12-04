import Foundation

struct CameraFrameAssessment {
    enum Reading: Equatable {
        case unverified, noFace, present(Double?), absent, unavailable
    }

    enum Reason: String {
        case starting = "等待取帧"
        case interrupted = "摄像头暂时被系统中断"
        case permission = "相机权限未开启"
        case unavailable = "前置摄像头无法启动"
        case noFrames = "摄像头已启动，但未收到画面"
        case invalidFrame = "无法读取画面亮度"
        case poorLighting = "画面过暗或过亮"
        case processingFailed = "Vision 暂时无法分析画面"
        case multipleFaces = "画面中有多张脸"
        case faceTooSmall = "脸在画面中太小，请靠近一点"
        case faceOffCenter = "脸偏离画面中央，请调整手机位置"
        case faceLowConfidence = "人脸识别置信度不足，请正对镜头并检查光线"
        case calibrating = "已识别人脸，正在建立亮度基准"
        case present = "已识别人脸"
        case noBaseline = "未看到脸，缺少可信亮度基准"
        case lightChanged = "未看到脸，画面亮度变化较大"
        case lowContrast = "未看到脸，画面明暗差过小，可能遮挡"
        case absent = "未看到脸，亮度与基准相近"
    }

    struct Observation: Equatable {
        var reading: Reading
        var reason: Reason
        var capturedAt: TimeInterval? = nil
        var light: Double? = nil
        var contrast: Double? = nil
        var faceCount: Int? = nil
        var calibrated = false

        static let starting = Self(reading: .unverified, reason: .starting)
        static let interrupted = Self(reading: .unverified, reason: .interrupted)
        static let freshnessDuration: TimeInterval = 2

        func isFresh(at now: TimeInterval) -> Bool {
            capturedAt.map { (0..<Self.freshnessDuration).contains(now - $0) } ?? false
        }

        var showsUnusableFace: Bool {
            switch reason {
            case .faceTooSmall, .faceOffCenter, .faceLowConfidence, .multipleFaces: return true
            default: return false
            }
        }

        func reading(at now: TimeInterval) -> Reading {
            if reading == .unavailable { return .unavailable }
            return isFresh(at: now) ? reading : .unverified
        }
    }

    struct Face {
        let confidence: Double
        let bounds: CGRect
        let yaw: Double?
    }

    struct LuminanceSamples {
        private var count = 0
        private var sum = 0
        private var squares = 0

        mutating func add(_ sample: UInt8) {
            let value = Int(sample)
            count += 1
            sum += value
            squares += value * value
        }

        var average: Double { Double(sum) / Double(max(1, count)) }
        var contrast: Double {
            let mean = average
            return sqrt(max(0, Double(squares) / Double(max(1, count)) - mean * mean))
        }
    }

    private static let minimumAbsenceContrast = 6.0
    private var lastFrame: TimeInterval?
    private var clearFrames = 0
    private var referenceLight: Double?

    static func canAnalyze(_ light: Double) -> Bool { (45...220).contains(light) }

    mutating func assess(at time: TimeInterval, light: Double?, contrast: Double? = nil, faces: [Face]?) -> Observation {
        if let lastFrame, time - lastFrame >= Observation.freshnessDuration { resetCalibration() }
        lastFrame = time
        guard let light else { return invalid(.invalidFrame, at: time) }
        guard Self.canAnalyze(light) else { return invalid(.poorLighting, at: time, light: light, contrast: contrast) }
        guard let faces else { return invalid(.processingFailed, at: time, light: light, contrast: contrast) }
        if faces.isEmpty {
            clearFrames = 0
            if let contrast, contrast < Self.minimumAbsenceContrast {
                return invalid(.lowContrast, at: time, light: light, contrast: contrast, faceCount: 0)
            }
            guard let referenceLight else {
                return Observation(reading: .noFace, reason: .noBaseline, capturedAt: time,
                                   light: light, contrast: contrast, faceCount: 0)
            }
            guard abs(referenceLight - light) <= 24 else {
                resetCalibration()
                return Observation(reading: .noFace, reason: .lightChanged, capturedAt: time,
                                   light: light, contrast: contrast, faceCount: 0)
            }
            return Observation(reading: .absent, reason: .absent, capturedAt: time,
                               light: light, contrast: contrast, faceCount: 0, calibrated: true)
        }
        guard faces.count == 1, let face = faces.first else {
            return invalid(.multipleFaces, at: time, light: light, contrast: contrast, faceCount: faces.count)
        }
        let bounds = face.bounds
        guard bounds.width >= 0.13, bounds.height >= 0.13 else {
            return invalid(.faceTooSmall, at: time, light: light, contrast: contrast, faceCount: 1)
        }
        guard (0.16...0.84).contains(bounds.midX), (0.16...0.84).contains(bounds.midY) else {
            return invalid(.faceOffCenter, at: time, light: light, contrast: contrast, faceCount: 1)
        }
        guard face.confidence >= 0.7 else {
            return invalid(.faceLowConfidence, at: time, light: light, contrast: contrast, faceCount: 1)
        }
        if clearFrames == 0 { referenceLight = nil }
        clearFrames = min(clearFrames + 1, 5)
        if clearFrames == 5 { referenceLight = light }
        return Observation(reading: .present(face.yaw), reason: clearFrames == 5 ? .present : .calibrating,
                           capturedAt: time, light: light, contrast: contrast, faceCount: 1, calibrated: referenceLight != nil)
    }

    private mutating func invalid(_ reason: Reason, at time: TimeInterval, light: Double? = nil,
                                  contrast: Double? = nil, faceCount: Int? = nil) -> Observation {
        resetCalibration()
        return Observation(reading: .unverified, reason: reason, capturedAt: time,
                           light: light, contrast: contrast, faceCount: faceCount)
    }

    private mutating func resetCalibration() {
        clearFrames = 0
        referenceLight = nil
    }
}

struct CameraFrameWatchdog {
    static let timeout: TimeInterval = 8
    private var latestActivity: TimeInterval

    init(startedAt: TimeInterval) { latestActivity = startedAt }

    mutating func receiveFrame(at instant: TimeInterval) { latestActivity = instant }

    func hasTimedOut(at instant: TimeInterval) -> Bool { instant - latestActivity >= Self.timeout }
}
