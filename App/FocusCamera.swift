import AVFoundation
import CoreVideo
import SwiftUI
import UIKit
import Vision

@MainActor
final class CameraWindowOrientation {
    fileprivate weak var view: UIView?

    var current: AVCaptureVideoOrientation? {
        switch view?.window?.windowScene?.interfaceOrientation {
        case .portrait: return .portrait
        case .landscapeLeft: return .landscapeLeft
        case .landscapeRight: return .landscapeRight
        case .portraitUpsideDown: return .portraitUpsideDown
        default: return nil
        }
    }
}

struct CameraWindowReader: UIViewRepresentable {
    let windowOrientation: CameraWindowOrientation

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        windowOrientation.view = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        windowOrientation.view = view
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
    private var attemptedRecovery = false
    private var watchdog: CameraFrameWatchdog?
    private var watchdogTimer: DispatchSourceTimer?

    override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(captureInterrupted(_:)),
                           name: AVCaptureSession.wasInterruptedNotification, object: session)
        center.addObserver(self, selector: #selector(captureResumed(_:)),
                           name: AVCaptureSession.interruptionEndedNotification, object: session)
        center.addObserver(self, selector: #selector(captureFailed(_:)),
                           name: AVCaptureSession.runtimeErrorNotification, object: session)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @MainActor
    func connectPreview(_ layer: AVCaptureVideoPreviewLayer) {
        if layer.session !== session { layer.session = session }
    }

    static func requestPermissionIfNeeded() async {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined else { return }
        _ = await AVCaptureDevice.requestAccess(for: .video)
    }

    func start(id: UUID, orientation: AVCaptureVideoOrientation, receive: @escaping (Observation) -> Void) {
        queue.async {
            self.runID = id
            self.receive = receive
            self.stopFrameWatchdog()
            self.resetAssessment()
            self.attemptedRecovery = false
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
            self.resetAssessment()
            self.applyOrientation()
            self.publish(self.session.isInterrupted ? .interrupted : .starting)
        }
    }

    func stop(onStopped: ((Bool, Bool) -> Void)? = nil) {
        queue.async {
            self.stopCapture()
            if let onStopped {
                self.queue.asyncAfter(deadline: .now() + .seconds(1)) {
                    let running = self.session.isRunning
                    let interrupted = self.session.isInterrupted
                    DispatchQueue.main.async { onStopped(running, interrupted) }
                }
            }
        }
    }

    private func stopCapture() {
        runID = nil
        receive = nil
        stopFrameWatchdog()
        if session.isRunning || session.isInterrupted { session.stopRunning() }
    }

    @objc private func captureInterrupted(_ notification: Notification) {
        queue.async { [weak self] in
            guard let self, self.runID != nil else { return }
            self.stopFrameWatchdog()
            self.resetAssessment()
            self.publish(.interrupted)
        }
    }

    @objc private func captureResumed(_ notification: Notification) {
        queue.async { [weak self] in
            guard let self, self.runID != nil, !self.session.isInterrupted else { return }
            self.resetAssessment()
            self.publish(.starting)
            self.startCapture()
        }
    }

    @objc private func captureFailed(_ notification: Notification) {
        let reset = (notification.userInfo?[AVCaptureSessionErrorKey] as? AVError)?.code == .mediaServicesWereReset
        queue.async { [weak self] in
            guard let self, self.runID != nil else { return }
            self.stopFrameWatchdog()
            self.resetAssessment()
            if reset && !self.attemptedRecovery {
                self.attemptedRecovery = true
                self.publish(.starting)
                self.startCapture()
            } else {
                self.publish(Observation(reading: .unavailable, reason: .unavailable))
                self.stopCapture()
            }
        }
    }

    private func resetAssessment() {
        assessor = CameraFrameAssessment()
        lastFrame = -.infinity
    }

    private func startCapture() {
        if !configured { configured = configure() }
        guard configured else {
            publish(Observation(reading: .unavailable, reason: .unavailable))
            return
        }
        applyOrientation()
        if !session.isRunning && !session.isInterrupted { session.startRunning() }
        if session.isInterrupted { publish(.interrupted) }
        else if !session.isRunning { publish(Observation(reading: .unavailable, reason: .unavailable)) }
        else { startFrameWatchdog() }
    }

    private func startFrameWatchdog() {
        stopFrameWatchdog()
        watchdog = CameraFrameWatchdog(startedAt: ProcessInfo.processInfo.systemUptime)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + CameraFrameWatchdog.timeout, repeating: .seconds(1), leeway: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            guard let self, self.runID != nil, !self.session.isInterrupted,
                  self.watchdog?.hasTimedOut(at: ProcessInfo.processInfo.systemUptime) == true else { return }
            self.publish(Observation(reading: .unavailable, reason: .noFrames))
            self.stopCapture()
        }
        watchdogTimer = timer
        timer.resume()
    }

    private func stopFrameWatchdog() {
        watchdogTimer?.cancel()
        watchdogTimer = nil
        watchdog = nil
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
        guard runID != nil, !session.isInterrupted, now - lastFrame >= 0.4 else { return }
        watchdog?.receiveFrame(at: now)
        lastFrame = now
        attemptedRecovery = false
        let pixels = CMSampleBufferGetImageBuffer(sampleBuffer)
        let luminance = pixels.flatMap(sampleLuminance)
        let light = luminance?.average
        let contrast = luminance?.contrast
        guard let pixels, let light, CameraFrameAssessment.canAnalyze(light) else {
            publish(assessor.assess(at: now, light: light, contrast: contrast, faces: nil))
            return
        }
        do {
            let handler = VNImageRequestHandler(cvPixelBuffer: pixels,
                                                orientation: connection.isVideoOrientationSupported ? .up : .leftMirrored)
            let faces = try detection.detect(using: handler)
            publish(assessor.assess(at: now, light: light, contrast: contrast, faces: faces))
        } catch {
            publish(assessor.assess(at: now, light: light, contrast: contrast, faces: nil))
        }
    }

    private func publish(_ observation: Observation) {
        guard let receive else { return }
        DispatchQueue.main.async { receive(observation) }
    }

    private func sampleLuminance(_ pixels: CVPixelBuffer) -> CameraFrameAssessment.LuminanceSamples? {
        guard CVPixelBufferGetPlaneCount(pixels) > 0,
              CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pixels, 0) else { return nil }
        let width = CVPixelBufferGetWidthOfPlane(pixels, 0)
        let height = CVPixelBufferGetHeightOfPlane(pixels, 0)
        let strideBytes = CVPixelBufferGetBytesPerRowOfPlane(pixels, 0)
        let luminance = base.assumingMemoryBound(to: UInt8.self)
        var samples = CameraFrameAssessment.LuminanceSamples()
        for row in 1...8 {
            for column in 1...8 {
                samples.add(luminance[(height * row / 9) * strideBytes + (width * column / 9)])
            }
        }
        return samples
    }
}
