import AVFoundation
import CoreVideo
import UIKit
import Vision

enum CameraOrientation {
    @MainActor static var current: AVCaptureVideoOrientation {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        switch scene?.interfaceOrientation {
        case .landscapeLeft: return .landscapeLeft
        case .landscapeRight: return .landscapeRight
        case .portraitUpsideDown: return .portraitUpsideDown
        default: return .portrait
        }
    }
}

final class CameraFaceDetection {
    private let request = VNDetectFaceRectanglesRequest()

    func detect(using handler: VNImageRequestHandler) throws -> [CameraFrameAssessment.Face] {
        try handler.perform([request])
        return (request.results ?? []).map {
            CameraFrameAssessment.Face(confidence: Double($0.confidence), bounds: $0.boundingBox,
                                       yaw: $0.yaw.map { $0.doubleValue * 180 / .pi })
        }
    }
}

final class FocusCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    typealias Reading = CameraFrameAssessment.Reading
    typealias Observation = CameraFrameAssessment.Observation

    private let queue = DispatchQueue(label: "com.pikajiu.ningshen.camera")
    private let session = AVCaptureSession()
    private let detection = CameraFaceDetection()
    private var configured = false
    private var runID: UUID?
    private var receive: ((Observation) -> Void)?
    private var lastFrame: TimeInterval = 0
    private var assessor = CameraFrameAssessment()
    private var orientation = AVCaptureVideoOrientation.portrait
    private var connection: AVCaptureConnection?

    @MainActor
    func connectPreview(_ layer: AVCaptureVideoPreviewLayer) {
        if layer.session !== session { layer.session = session }
    }

    func start(id: UUID, orientation: AVCaptureVideoOrientation, receive: @escaping (Observation) -> Void) {
        queue.async {
            self.runID = id
            self.receive = receive
            self.assessor = CameraFrameAssessment()
            self.lastFrame = 0
            self.orientation = orientation
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                self.startCapture()
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { allowed in
                    self.queue.async {
                        guard self.runID == id else { return }
                        if allowed {
                            self.startCapture()
                        } else {
                            self.publish(Observation(reading: .unavailable, reason: .permission))
                        }
                    }
                }
            default:
                self.publish(Observation(reading: .unavailable, reason: .permission))
            }
        }
    }

    func setOrientation(_ orientation: AVCaptureVideoOrientation) {
        queue.async {
            guard self.runID != nil, self.orientation != orientation else { return }
            self.orientation = orientation
            self.assessor = CameraFrameAssessment()
            self.applyOrientation()
            self.publish(.starting)
        }
    }

    func stop() {
        queue.async {
            self.runID = nil
            self.receive = nil
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func startCapture() {
        if !configured { configured = configure() }
        guard configured else {
            publish(Observation(reading: .unavailable, reason: .unavailable))
            return
        }
        applyOrientation()
        if !session.isRunning { session.startRunning() }
        if !session.isRunning { publish(Observation(reading: .unavailable, reason: .unavailable)) }
    }

    private func configure() -> Bool {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let input = try? AVCaptureDeviceInput(device: camera) else { return false }
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        output.alwaysDiscardsLateVideoFrames = true
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
        guard session.canAddInput(input) else { return false }
        session.addInput(input)
        guard session.canAddOutput(output) else {
            session.removeInput(input)
            return false
        }
        session.addOutput(output)
        connection = output.connection(with: .video)
        output.setSampleBufferDelegate(self, queue: queue)
        return true
    }

    private func applyOrientation() {
        guard let connection, connection.isVideoOrientationSupported else { return }
        connection.videoOrientation = orientation
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard runID != nil, now - lastFrame >= 0.4 else { return }
        lastFrame = now
        let pixels = CMSampleBufferGetImageBuffer(sampleBuffer)
        let light = pixels.flatMap(averageLight)
        guard let pixels, let light, CameraFrameAssessment.canAnalyze(light) else {
            publish(assessor.assess(at: now, light: light, faces: nil))
            return
        }
        do {
            let handler = VNImageRequestHandler(cvPixelBuffer: pixels,
                                                orientation: connection.isVideoOrientationSupported ? .up : .leftMirrored)
            let faces = try detection.detect(using: handler)
            publish(assessor.assess(at: now, light: light, faces: faces))
        } catch {
            publish(assessor.assess(at: now, light: light, faces: nil))
        }
    }

    private func publish(_ observation: Observation) {
        guard let receive else { return }
        DispatchQueue.main.async { receive(observation) }
    }

    private func averageLight(_ pixels: CVPixelBuffer) -> Double? {
        guard CVPixelBufferGetPlaneCount(pixels) > 0,
              CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pixels, 0) else { return nil }
        let width = CVPixelBufferGetWidthOfPlane(pixels, 0)
        let height = CVPixelBufferGetHeightOfPlane(pixels, 0)
        let strideBytes = CVPixelBufferGetBytesPerRowOfPlane(pixels, 0)
        let luminance = base.assumingMemoryBound(to: UInt8.self)
        var sum = 0
        for row in 1...8 {
            for column in 1...8 {
                sum += Int(luminance[(height * row / 9) * strideBytes + (width * column / 9)])
            }
        }
        return Double(sum) / 64
    }
}
