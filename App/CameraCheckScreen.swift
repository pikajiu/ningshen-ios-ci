import AVFoundation
import SwiftUI
import UIKit
#if DEBUG || NINGSHEN_USB_CAMERA_TEST
import OSLog

enum DeviceCameraCheck {
    static let requested = ProcessInfo.processInfo.environment["NINGSHEN_DEVICE_CAMERA_CHECK"] == "1"
    static let log = Logger(subsystem: "NingShen", category: "device-camera-check")
}
#endif

struct CameraCheckScreen: View {
    @Environment(\.scenePhase) private var phase
    @State private var camera = FocusCamera()
    @State private var cameraWindow = CameraWindowOrientation()
    @State private var captureOrientation = AVCaptureVideoOrientation.portrait
    @State private var run: UUID?
    @State private var observation = FocusCamera.Observation.starting
    @State private var monitor = PresenceMonitor()
    @State private var clock = FocusClock(targetSeconds: 0)
    @State private var processedFrames = 0
    @State private var now: TimeInterval = 0
    @State private var decision = FocusClock.Presence.unverified
    @State private var startedAt: TimeInterval = 0
    @State private var transitions: [Transition] = []
    #if DEBUG
    @State private var replay = FocusPresenceReplay.configured
    #endif
    #if DEBUG || NINGSHEN_USB_CAMERA_TEST
    @State private var startedDeviceCheck = false
    #endif

    private struct Transition: Identifiable {
        let id = UUID()
        let seconds: Int
        let label: String
    }

    var body: some View {
        StudyPage("摄像头自检", detail: true) {
            DisclosureGroup("怎么测试") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("正对前置摄像头，在稳定光线下坐约 15 秒。再试试转头、离座和遮住镜头，观察下方判定。")
                    Text("预览与分析都在本机进行，不保存画面，也不写入学习记录。")
                }
                .font(.footnote).foregroundStyle(Ink.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            }
            if run == nil {
                Button("开始自检", action: start).buttonStyle(StudyButton())
            } else {
                Button("停止自检") { stop(reason: "已手动停止自检") }.buttonStyle(StudyButton())
                #if DEBUG
                if replay?.canAdvanceSystemInterruption == true {
                    Button("推进摄像头中断回放") { replay?.advance() }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("advanceCameraCheckInterruption")
                }
                #endif
                if phase == .active { preview }
            }
            if observation.reason == .permission,
               let settings = URL(string: UIApplication.openSettingsURLString) {
                Link("去开启相机权限", destination: settings).frame(minHeight: 44)
                    .accessibilityIdentifier("openCameraCheckSettings")
            }
            if run != nil || processedFrames > 0 || observation.reading == .unavailable {
                VStack(alignment: .leading, spacing: 6) {
                    Text(run == nil && observation.reading != .unavailable ? "结束前判定" : "当前判定")
                        .font(.footnote).foregroundStyle(Ink.muted)
                    Text(decisionLabel).font(.headline)
                        .accessibilityIdentifier("cameraCheckDecision")
                    Text(observation.reason.rawValue)
                        .font(.footnote).foregroundStyle(Ink.muted)
                        .accessibilityIdentifier("cameraCheckReason")
                }
                .fixedSize(horizontal: false, vertical: true)
                .studyCard()
                VStack(spacing: 12) {
                    LabeledContent("取帧", value: "\(processedFrames) 张 · \(frameAge)")
                    LabeledContent("画面方向", value: orientationLabel)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("画面方向")
                        .accessibilityValue(orientationLabel)
                        .accessibilityIdentifier("cameraCheckOrientation")
                    LabeledContent("画面亮度", value: observation.light.map { String(format: "%.0f / 255", $0) } ?? "—")
                    LabeledContent("画面明暗差", value: observation.contrast.map { String(format: "%.1f", $0) } ?? "—")
                    LabeledContent("识别到的人脸", value: observation.faceCount.map { String($0) } ?? "—")
                    LabeledContent("亮度基准", value: observation.calibrated ? "已建立" : "未建立")
                    LabeledContent("姿态基准", value: monitor.yawReady ? "已建立" : "建立中")
                    LabeledContent("头部姿态偏离", value: yawDeviation)
                    LabeledContent("识别质量", value: qualityLabel)
                }
                .studyCard()
                VStack(spacing: 12) {
                    LabeledContent("计时", value: clock.waiting ? "已暂停" : run != nil ? "进行中" : "已停止")
                    LabeledContent("本次离座或转头", value: "\(Int(clock.interruption)) 秒")
                    LabeledContent("有效专注", value: "\(Int(clock.focused)) 秒")
                    LabeledContent("已结算提醒", value: "\(clock.reminders) 次")
                    if clock.showReminder {
                        Text("当前这一段已触发提醒").font(.subheadline).foregroundStyle(Ink.accent)
                        Button("模拟标记误报") {
                            if clock.interruptionKind == .turned { monitor.resetYaw() }
                            clock.markFalseAlarm()
                        }.frame(minHeight: 44)
                    }
                }
                .studyCard()
            }
            if !transitions.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("本次状态记录").font(.headline)
                    ForEach(transitions.reversed()) { event in
                        Text("+\(event.seconds) 秒  \(event.label)")
                            .font(.footnote).monospacedDigit()
                            .accessibilityIdentifier("cameraCheckTransition")
                    }
                    ShareLink(item: transitions.map { "+\($0.seconds) 秒  \($0.label)" }.joined(separator: "\n")) {
                        Label("分享状态记录", systemImage: "square.and.arrow.up")
                    }.frame(minHeight: 44)
                }
                .studyCard()
            }
        }
        .onChange(of: phase) { if $0 == .background { stop(reason: "切至后台，已停止自检") } }
        #if DEBUG || NINGSHEN_USB_CAMERA_TEST
        .task(id: phase) {
            guard DeviceCameraCheck.requested, phase == .active, !startedDeviceCheck else { return }
            startedDeviceCheck = true
            DeviceCameraCheck.log.notice("NingShen camera check started")
            start()
        }
        #endif
        .onDisappear { stop() }
        .background {
            CameraWindowReader(windowOrientation: cameraWindow).allowsHitTesting(false).accessibilityHidden(true)
        }
        .task(id: run) {
            guard let id = run else { return }
            #if DEBUG
            var nextReplayAt = 0.0
            #endif
            while run == id && !Task.isCancelled {
                now = ProcessInfo.processInfo.systemUptime
                if let orientation = cameraWindow.current, orientation != captureOrientation {
                    captureOrientation = orientation
                    camera.setOrientation(orientation)
                    observation = .starting
                }
                #if DEBUG || NINGSHEN_USB_CAMERA_TEST
                if DeviceCameraCheck.requested && now - startedAt >= 20 {
                    stop(reason: "取帧测试已结束")
                    return
                }
                #endif
                #if DEBUG
                if now >= nextReplayAt, var sample = replay?.next() {
                    nextReplayAt = now + 1
                    if sample.reading == .unavailable { sample.capturedAt = nil }
                    else if sample.capturedAt != nil { sample.capturedAt = now }
                    accept(sample, for: id)
                    guard run == id else { return }
                }
                #endif
                decision = monitor.evaluate(observation, at: now)
                clock.update(at: now, presence: decision)
                recordTransition()
                do { try await Task.sleep(for: .milliseconds(200)) }
                catch { break }
            }
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("前置摄像头实时画面").font(.subheadline).fontWeight(.medium)
                .accessibilityIdentifier("cameraCheckPreviewTitle")
            ZStack {
                Color.black
                if observation.isFresh(at: ProcessInfo.processInfo.systemUptime) {
                    previewContent
                } else {
                    Text(previewStatus)
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
            .frame(height: 224)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .privacySensitive()
        }
        .studyCard()
    }

    @ViewBuilder private var previewContent: some View {
        #if DEBUG
        if replay != nil {
            Text("模拟摄像头取帧")
                .foregroundStyle(.white)
                .accessibilityIdentifier("cameraCheckReplayFrame")
        } else {
            livePreview
        }
        #else
        livePreview
        #endif
    }

    private var livePreview: some View {
        CameraCheckPreview(camera: camera, orientation: captureOrientation)
            .accessibilityLabel("前置摄像头实时预览")
    }

    private var orientationLabel: String {
        switch captureOrientation {
        case .portrait: return "竖屏"
        case .portraitUpsideDown: return "倒置竖屏"
        case .landscapeLeft: return "左横屏"
        case .landscapeRight: return "右横屏"
        @unknown default: return "未知"
        }
    }

    private var previewStatus: String {
        if observation.reason == .interrupted { return observation.reason.rawValue }
        return observation.capturedAt == nil ? "等待摄像头画面" : "摄像头画面已过期"
    }

    private var frameAge: String {
        guard run != nil else { return "已停止" }
        guard let time = observation.capturedAt else { return "等待画面" }
        return String(format: "%.1f 秒前", max(0, now - time))
    }

    private var yawDeviation: String {
        guard case .present(let pose) = observation.reading(at: now), let pose, pose.isFinite,
              let reference = monitor.yawReference else { return "—" }
        return String(format: "%.0f°", abs(pose - reference))
    }

    private var qualityLabel: String {
        switch monitor.status {
        case .good: return decision == .unverified ? "当前画面不足以判定" : "正常"
        case .unseen: return "尚未稳定识别到脸"
        case .flicker: return "识别时有时无"
        case .stalled: return "缺少可信画面"
        }
    }

    private var decisionLabel: String {
        if observation.reading == .unavailable {
            return processedFrames > 0 || observation.reason == .noFrames ? "自检已停止" : "自检未启动"
        }
        switch decision {
        case .unverified: return "不可信，继续计时"
        case .present: return "在座"
        case .absent: return "离座候选"
        case .turned: return "转头候选"
        }
    }

    private func start() {
        let id = UUID()
        run = id
        observation = .starting
        monitor = PresenceMonitor()
        clock = FocusClock(targetSeconds: 0)
        decision = .unverified
        processedFrames = 0
        startedAt = ProcessInfo.processInfo.systemUptime
        transitions = []
        captureOrientation = cameraWindow.current ?? captureOrientation
        #if DEBUG
        replay = FocusPresenceReplay.configured
        if DeviceCameraCheck.requested { replay = nil }
        if replay != nil { return }
        #endif
        camera.start(id: id, orientation: captureOrientation) { sample in
            accept(sample, for: id)
        }
    }

    private func accept(_ sample: FocusCamera.Observation, for id: UUID) {
        guard run == id else { return }
        if sample == .starting || sample == .interrupted { monitor = PresenceMonitor() }
        if sample.capturedAt != nil {
            processedFrames += 1
            #if DEBUG || NINGSHEN_USB_CAMERA_TEST
            if DeviceCameraCheck.requested && processedFrames == 1 {
                DeviceCameraCheck.log.notice("NingShen camera check received first frame")
            }
            #endif
        }
        observation = sample
        if sample.reading == .unavailable { stop(reason: "\(decisionLabel) · \(sample.reason.rawValue)") }
    }

    private func recordTransition() {
        let timer = clock.showReminder ? "触发提醒" : clock.waiting ? "暂停" : "计时"
        let reason = observation.capturedAt.map({ now - $0 >= FocusCamera.Observation.freshnessDuration }) == true
            ? "画面已过期" : observation.reason.rawValue
        appendTransition("\(decisionLabel) · \(timer) · \(reason)", at: now)
    }

    private func appendTransition(_ label: String, at instant: TimeInterval) {
        guard transitions.last?.label != label else { return }
        transitions.append(Transition(seconds: Int(max(0, instant - startedAt)), label: label))
        if transitions.count > 24 { transitions.removeFirst() }
    }

    private func stop(reason: String? = nil) {
        guard run != nil else { return }
        run = nil
        clock.pause()
        #if DEBUG || NINGSHEN_USB_CAMERA_TEST
        if DeviceCameraCheck.requested {
            let frames = processedFrames
            let status = reason ?? "已离开自检页"
            camera.stop { running, interrupted in
                DeviceCameraCheck.log.notice("NingShen camera check finished frames=\(frames, privacy: .public) sessionRunning=\(running, privacy: .public) sessionInterrupted=\(interrupted, privacy: .public) status=\(status, privacy: .public)")
            }
        } else {
            camera.stop()
        }
        #else
        camera.stop()
        #endif
        if let reason { appendTransition(reason, at: ProcessInfo.processInfo.systemUptime) }
    }
}

private struct CameraCheckPreview: UIViewRepresentable {
    let camera: FocusCamera
    let orientation: AVCaptureVideoOrientation

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        let layer = view.previewLayer
        camera.connectPreview(layer)
        guard let connection = layer.connection else { return }
        if connection.isVideoOrientationSupported && connection.videoOrientation != orientation {
            connection.videoOrientation = orientation
        }
        if connection.isVideoMirroringSupported {
            if connection.automaticallyAdjustsVideoMirroring {
                connection.automaticallyAdjustsVideoMirroring = false
            }
            if !connection.isVideoMirrored { connection.isVideoMirrored = true }
        }
    }

    static func dismantleUIView(_ view: PreviewView, coordinator: ()) {
        view.previewLayer.session = nil
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
