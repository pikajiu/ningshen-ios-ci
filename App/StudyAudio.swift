import AVFoundation

@MainActor
final class StudyAudio: NSObject {
    static let shared = StudyAudio()
    private var loop: AVAudioPlayer?
    private var chime: AVAudioPlayer?

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(audioInterrupted(_:)),
                                               name: AVAudioSession.interruptionNotification,
                                               object: AVAudioSession.sharedInstance())
    }

    func play(_ sound: AmbientSound) {
        stop()
        guard sound != .off else { return }
        loop = player(sound.rawValue)
        loop?.numberOfLoops = -1
        loop?.volume = 0.35
        loop?.play()
    }

    func ring(if enabled: Bool) {
        guard enabled else { return }
        chime?.stop()
        chime = player("chime")
        chime?.volume = 0.6
        chime?.play()
    }

    func stop() {
        loop?.stop()
        loop = nil
    }

    @objc private func audioInterrupted(_ notification: Notification) {
        guard let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              type == AVAudioSession.InterruptionType.began.rawValue,
              notification.userInfo?[AVAudioSessionInterruptionWasSuspendedKey] as? Bool != true else { return }
        stop()
        chime?.stop()
        chime = nil
    }

    private func player(_ name: String) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "mp3") else { return nil }
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        return try? AVAudioPlayer(contentsOf: url)
    }
}
