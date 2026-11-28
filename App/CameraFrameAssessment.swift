import Foundation

struct CameraFrameAssessment {
    enum Reading: Equatable {
        case unverified, noFace, present(Double?), absent, unavailable
    }

    enum Reason: String {
        case starting = "等待取帧"
        case permission = "相机权限未开启"
        case unavailable = "前置摄像头无法启动"
        case invalidFrame = "无法读取画面亮度"
        case poorLighting = "画面过暗或过亮"
        case processingFailed = "Vision 暂时无法分析画面"
        case multipleFaces = "画面中有多张脸"
        case facePosition = "脸偏远、偏边或识别置信度不足"
        case calibrating = "已识别人脸，正在建立亮度基准"
        case present = "已识别人脸"
        case noBaseline = "未看到脸，缺少可信亮度基准"
        case lightChanged = "未看到脸，画面亮度变化较大"
        case absent = "未看到脸，亮度与基准相近"
    }

    struct Observation: Equatable {
        var reading: Reading
        var reason: Reason
        var capturedAt: TimeInterval? = nil
        var light: Double? = nil
        var faceCount: Int? = nil
        var calibrated = false

        static let starting = Self(reading: .unverified, reason: .starting)

        func reading(at now: TimeInterval) -> Reading {
            if reading == .unavailable { return .unavailable }
            guard let capturedAt, (0..<2).contains(now - capturedAt) else { return .unverified }
            return reading
        }
    }

    struct Face {
        let confidence: Double
        let bounds: CGRect
        let yaw: Double?
    }

    private var lastFrame: TimeInterval?
    private var clearFrames = 0
    private var referenceLight: Double?

    static func canAnalyze(_ light: Double) -> Bool { (45...220).contains(light) }

    mutating func assess(at time: TimeInterval, light: Double?, faces: [Face]?) -> Observation {
        if let lastFrame, time - lastFrame > 2 { resetCalibration() }
        lastFrame = time
        guard let light else { return invalid(.invalidFrame, at: time) }
        guard Self.canAnalyze(light) else { return invalid(.poorLighting, at: time, light: light) }
        guard let faces else { return invalid(.processingFailed, at: time, light: light) }
        if faces.isEmpty {
            clearFrames = 0
            let stable = referenceLight.map { abs($0 - light) <= 24 } ?? false
            let reason: Reason = stable ? .absent : referenceLight == nil ? .noBaseline : .lightChanged
            return Observation(reading: stable ? .absent : .noFace, reason: reason, capturedAt: time,
                               light: light, faceCount: 0, calibrated: referenceLight != nil)
        }
        guard faces.count == 1, let face = faces.first else {
            return invalid(.multipleFaces, at: time, light: light, faceCount: faces.count)
        }
        let bounds = face.bounds
        guard face.confidence >= 0.7, bounds.width >= 0.13, bounds.height >= 0.13,
              (0.16...0.84).contains(bounds.midX), (0.16...0.84).contains(bounds.midY) else {
            return invalid(.facePosition, at: time, light: light, faceCount: 1)
        }
        if clearFrames == 0 { referenceLight = nil }
        clearFrames = min(clearFrames + 1, 5)
        if clearFrames == 5 { referenceLight = light }
        return Observation(reading: .present(face.yaw), reason: clearFrames == 5 ? .present : .calibrating,
                           capturedAt: time, light: light, faceCount: 1, calibrated: referenceLight != nil)
    }

    private mutating func invalid(_ reason: Reason, at time: TimeInterval, light: Double? = nil,
                                  faceCount: Int? = nil) -> Observation {
        resetCalibration()
        return Observation(reading: .unverified, reason: reason, capturedAt: time, light: light, faceCount: faceCount)
    }

    private mutating func resetCalibration() {
        clearFrames = 0
        referenceLight = nil
    }
}
