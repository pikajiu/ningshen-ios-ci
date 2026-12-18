import AVFoundation
import Foundation

/// Plays seamless, gapless ambient loops via `AVAudioEngine` + `AVAudioPlayerNode`
/// scheduling a pre-decoded `AVAudioPCMBuffer` with `.loops` so there are zero
/// codec priming gaps or file-boundary clicks.
@MainActor
final class StudyAudio: NSObject {
    static let shared = StudyAudio()
    private var engine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var activeSound: AmbientSound = .off
    private var backgroundPlayback = false
    private var autoStopTask: Task<Void, Never>?
    private var chime: AVAudioPlayer?

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(audioInterrupted(_:)),
            name: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance()
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(engineConfigurationChanged(_:)),
            name: .AVAudioEngineConfigurationChange,
            object: nil
        )
    }

    nonisolated static func loadLoopBuffer(for sound: AmbientSound, bundle: Bundle = .main) -> AVAudioPCMBuffer? {
        guard let name = sound.resourceName,
              let url = bundle.url(forResource: name, withExtension: sound.resourceExtension),
              let file = try? AVAudioFile(forReading: url) else {
            return nil
        }
        let frameCount = AVAudioFrameCount(file.length)
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frameCount) else {
            return nil
        }
        do {
            try file.read(into: buffer)
            guard buffer.frameLength > 0 else { return nil }
            return buffer
        } catch {
            return nil
        }
    }

    func play(_ sound: AmbientSound, allowBackground: Bool = false) {
        stop()
        guard sound != .off else { return }
        activeSound = sound
        backgroundPlayback = allowBackground
        startEngine(for: sound)
    }

    func scheduleBackgroundStop(after seconds: TimeInterval) {
        cancelBackgroundStop()
        guard seconds > 0, activeSound != .off else { return }
        autoStopTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(seconds))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    func cancelBackgroundStop() {
        autoStopTask?.cancel()
        autoStopTask = nil
    }

    func ring(if enabled: Bool) {
        guard enabled else { return }
        chime?.stop()
        chime = player("chime")
        chime?.volume = 0.6
        chime?.play()
    }

    func stop() {
        cancelBackgroundStop()
        let wasBackground = backgroundPlayback
        activeSound = .off
        backgroundPlayback = false
        tearDownEngine()
        if wasBackground {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func startEngine(for sound: AmbientSound) {
        tearDownEngine()
        guard let buffer = Self.loadLoopBuffer(for: sound) else { return }

        let session = AVAudioSession.sharedInstance()
        if backgroundPlayback {
            try? session.setCategory(.playback, mode: .default, options: [])
        } else {
            try? session.setCategory(.ambient, options: [.mixWithOthers])
        }
        try? session.setActive(true)

        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: buffer.format)
        engine.mainMixerNode.outputVolume = sound.defaultVolume

        do {
            try engine.start()
            node.scheduleBuffer(buffer, at: nil, options: .loops)
            node.play()
            self.engine = engine
            self.playerNode = node
        } catch {
            node.stop()
            engine.stop()
        }
    }

    private func tearDownEngine() {
        playerNode?.stop()
        if let engine {
            engine.stop()
            if let playerNode { engine.detach(playerNode) }
        }
        playerNode = nil
        engine = nil
    }

    @objc private func audioInterrupted(_ notification: Notification) {
        guard let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
        if type == AVAudioSession.InterruptionType.began.rawValue {
            guard notification.userInfo?[AVAudioSessionInterruptionWasSuspendedKey] as? Bool != true else { return }
            tearDownEngine()
            chime?.stop()
            chime = nil
        } else if type == AVAudioSession.InterruptionType.ended.rawValue,
                  let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt,
                  AVAudioSession.InterruptionOptions(rawValue: optionsRaw).contains(.shouldResume),
                  activeSound != .off {
            startEngine(for: activeSound)
        }
    }

    @objc private func engineConfigurationChanged(_ notification: Notification) {
        guard let changedEngine = notification.object as? AVAudioEngine,
              changedEngine === engine,
              activeSound != .off else { return }
        startEngine(for: activeSound)
    }

    private func player(_ name: String) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "mp3") else { return nil }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        return try? AVAudioPlayer(contentsOf: url)
    }
}
