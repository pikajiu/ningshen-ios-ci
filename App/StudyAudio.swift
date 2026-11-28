import AVFoundation

final class StudyAudio {
    static let shared = StudyAudio()
    private var loop: AVAudioPlayer?
    private var chime: AVAudioPlayer?

    func play(_ sound: AmbientSound) {
        stop()
        guard sound != .off else { return }
        loop = player(sound.rawValue)
        loop?.numberOfLoops = -1
        loop?.play()
    }

    func ring(if enabled: Bool) {
        guard enabled else { return }
        chime = player("chime")
        chime?.play()
    }

    func stop() {
        loop?.stop()
        loop = nil
    }

    private func player(_ name: String) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "mp3") else { return nil }
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        return try? AVAudioPlayer(contentsOf: url)
    }
}
