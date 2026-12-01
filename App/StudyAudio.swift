import AVFoundation
import Foundation

/// Real-time stereo procedural ambient synthesizer.
/// Runs continuously inside `AVAudioSourceNode` with zero loop seams, zero MP3 gaps, and zero allocations per render call.
final class AmbientSoundSynthesizer {
    private struct PRNG {
        var state: UInt64
        mutating func nextDouble() -> Double {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            z = z ^ (z >> 31)
            return Double(z >> 11) * (1.0 / 9007199254740992.0)
        }
        mutating func nextSigned() -> Double { nextDouble() * 2.0 - 1.0 }
        mutating func range(_ lo: Double, _ hi: Double) -> Double { lo + nextDouble() * (hi - lo) }
    }

    private struct PinkFilter {
        var b0 = 0.0, b1 = 0.0, b2 = 0.0, b3 = 0.0, b4 = 0.0, b5 = 0.0, b6 = 0.0
        mutating func process(_ white: Double) -> Double {
            b0 = 0.99886 * b0 + white * 0.0555179
            b1 = 0.99332 * b1 + white * 0.0750759
            b2 = 0.96900 * b2 + white * 0.1538520
            b3 = 0.86650 * b3 + white * 0.3104856
            b4 = 0.55000 * b4 + white * 0.5329522
            b5 = -0.7616 * b5 - white * 0.0168980
            let out = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362) * 0.11
            b6 = white * 0.115926
            return out
        }
    }

    private struct RaindropVoice {
        var active = false
        var phase = 0.0
        var freq = 420.0
        var amp = 0.0
        var decay = 0.999
        var pan = 0.5
    }

    private struct ChimeVoice {
        var active = false
        var phase1 = 0.0
        var phase2 = 0.0
        var phase3 = 0.0
        var freq = 523.25
        var age = 0.0
        var attack = 0.02
        var decay = 0.9999
        var amp = 0.0
        var peak = 0.15
        var pan = 0.5
    }

    private let sound: AmbientSound
    private let sampleRate: Double
    private let invSampleRate: Double
    private var rng = PRNG(state: 0x5EED_CAFE_1234_5678)
    private var renderedFrames: UInt64 = 0

    // Shared stereo pink + tone filters
    private var pinkL = PinkFilter()
    private var pinkR = PinkFilter()
    private var lpL = 0.0, lpR = 0.0
    private var hpL = 0.0, hpR = 0.0
    private var prevInL = 0.0, prevInR = 0.0
    private var lfoPhase1 = 0.0
    private var lfoPhase2 = 1.7

    // Raindrop pool (6 voices)
    private var drops = Array(repeating: RaindropVoice(), count: 6)
    private var nextDropIn = 0.12

    // Page-turn state
    private var nextPageIn = 2.8
    private var pageAge = -1.0
    private var pageDuration = 0.85
    private var pagePan = 0.5
    private var pageBp1 = 0.0, pageBp2 = 0.0

    // Wind chime pool (6 voices)
    private static let pentatonic: [Double] = [523.25, 587.33, 659.25, 783.99, 880.00, 1046.50, 1174.66]
    private var chimes = Array(repeating: ChimeVoice(), count: 6)
    private var nextChimeIn = 0.9
    private var clusterRemaining = 0

    init(sound: AmbientSound, sampleRate: Double) {
        self.sound = sound
        let sr = max(8000, sampleRate)
        self.sampleRate = sr
        self.invSampleRate = 1.0 / sr
    }

    func nextStereoFrame() -> (Float, Float) {
        let fadeSeconds = 0.8
        let t = Double(renderedFrames) * invSampleRate
        renderedFrames &+= 1
        let fade = t < fadeSeconds ? 0.5 * (1.0 - cos(.pi * t / fadeSeconds)) : 1.0

        let raw: (Double, Double)
        switch sound {
        case .off:
            raw = (0, 0)
        case .rain:
            raw = renderRain()
        case .pages:
            raw = renderPages()
        case .wind:
            raw = renderWind()
        }

        let left = Float(tanh(raw.0 * fade))
        let right = Float(tanh(raw.1 * fade))
        return (left, right)
    }

    private func renderRain() -> (Double, Double) {
        let wL = rng.nextSigned()
        let wR = rng.nextSigned()
        let pL = pinkL.process(wL)
        let pR = pinkR.process(wR)

        // Warm low-pass (~1150 Hz) + gentle high-pass (~85 Hz) for cozy rain bed
        let lpAlpha = min(0.95, (2.0 * .pi * 1150.0) / (2.0 * .pi * 1150.0 + sampleRate))
        lpL += lpAlpha * (pL - lpL)
        lpR += lpAlpha * (pR - lpR)

        let hpAlpha = sampleRate / (sampleRate + 2.0 * .pi * 85.0)
        hpL = hpAlpha * (hpL + lpL - prevInL)
        hpR = hpAlpha * (hpR + lpR - prevInR)
        prevInL = lpL
        prevInR = lpR

        // Slow stereo breeze swell
        lfoPhase1 += 2.0 * .pi * 0.07 * invSampleRate
        lfoPhase2 += 2.0 * .pi * 0.11 * invSampleRate
        if lfoPhase1 > 2.0 * .pi { lfoPhase1 -= 2.0 * .pi }
        if lfoPhase2 > 2.0 * .pi { lfoPhase2 -= 2.0 * .pi }
        let bedL = hpL * (0.42 + 0.06 * sin(lfoPhase1))
        let bedR = hpR * (0.42 + 0.06 * sin(lfoPhase2))

        // Soft banana-leaf raindrop plinks
        nextDropIn -= invSampleRate
        if nextDropIn <= 0 {
            nextDropIn = rng.range(0.11, 0.38)
            for i in 0..<drops.count where !drops[i].active {
                drops[i].active = true
                drops[i].phase = 0
                drops[i].freq = rng.range(260, 620)
                drops[i].amp = rng.range(0.025, 0.075)
                let tau = rng.range(0.035, 0.095)
                drops[i].decay = exp(-invSampleRate / tau)
                drops[i].pan = rng.range(0.15, 0.85)
                break
            }
        }

        var dropL = 0.0
        var dropR = 0.0
        for i in 0..<drops.count where drops[i].active {
            let s = sin(drops[i].phase) * drops[i].amp
            drops[i].phase += 2.0 * .pi * drops[i].freq * invSampleRate
            drops[i].freq *= (1.0 - 0.18 * invSampleRate)
            drops[i].amp *= drops[i].decay
            if drops[i].amp < 0.0002 { drops[i].active = false }
            dropL += s * (1.0 - drops[i].pan)
            dropR += s * drops[i].pan
        }

        // Cross-blend slightly for natural stereo width
        let outL = bedL * 0.85 + bedR * 0.15 + dropL
        let outR = bedR * 0.85 + bedL * 0.15 + dropR
        return (outL * 0.9, outR * 0.9)
    }

    private func renderPages() -> (Double, Double) {
        let pL = pinkL.process(rng.nextSigned())
        let pR = pinkR.process(rng.nextSigned())

        // Very warm, quiet study-room tone (~360 Hz low-pass) so it is always calm & continuous
        let lpAlpha = min(0.95, (2.0 * .pi * 360.0) / (2.0 * .pi * 360.0 + sampleRate))
        lpL += lpAlpha * (pL - lpL)
        lpR += lpAlpha * (pR - lpR)
        let bedL = lpL * 0.24
        let bedR = lpR * 0.24

        // Occasional gentle paper-turn rustle
        if pageAge < 0 {
            nextPageIn -= invSampleRate
            if nextPageIn <= 0 {
                pageAge = 0
                pageDuration = rng.range(0.68, 1.05)
                pagePan = rng.range(0.32, 0.68)
                nextPageIn = rng.range(5.5, 10.5)
            }
        }

        var rustleL = 0.0
        var rustleR = 0.0
        if pageAge >= 0 {
            let u = pageAge / pageDuration
            pageAge += invSampleRate
            if u >= 1.0 {
                pageAge = -1.0
            } else {
                // Smooth dual-swell paper brush envelope (lift + turn)
                let env1 = sin(.pi * u)
                let env2 = 0.55 + 0.45 * sin(.pi * min(1.0, u * 2.1))
                let env = env1 * env1 * env2
                // Bandpass-shaped soft paper brush
                let w = rng.nextSigned() * 0.45 + pL * 0.55
                let aHigh = min(0.95, (2.0 * .pi * 1950.0) / (2.0 * .pi * 1950.0 + sampleRate))
                let aLow = min(0.95, (2.0 * .pi * 700.0) / (2.0 * .pi * 700.0 + sampleRate))
                pageBp1 += aHigh * (w - pageBp1)
                pageBp2 += aLow * (pageBp1 - pageBp2)
                let paper = (pageBp1 - pageBp2) * env * 0.30
                rustleL = paper * (1.0 - pagePan)
                rustleR = paper * pagePan
            }
        }

        return (bedL + rustleL, bedR + rustleR)
    }

    private func renderWind() -> (Double, Double) {
        let pL = pinkL.process(rng.nextSigned())
        let pR = pinkR.process(rng.nextSigned())

        // Slowly breathing evening mountain breeze
        lfoPhase1 += 2.0 * .pi * 0.09 * invSampleRate
        lfoPhase2 += 2.0 * .pi * 0.06 * invSampleRate
        if lfoPhase1 > 2.0 * .pi { lfoPhase1 -= 2.0 * .pi }
        if lfoPhase2 > 2.0 * .pi { lfoPhase2 -= 2.0 * .pi }

        let cutoff = 320.0 + 180.0 * (0.5 + 0.5 * sin(lfoPhase1))
        let lpAlpha = min(0.95, (2.0 * .pi * cutoff) / (2.0 * .pi * cutoff + sampleRate))
        lpL += lpAlpha * (pL - lpL)
        lpR += lpAlpha * (pR - lpR)

        let breezeGain = 0.24 + 0.12 * (0.5 + 0.5 * sin(lfoPhase2))
        let breezeL = (lpL * 0.8 + lpR * 0.2) * breezeGain
        let breezeR = (lpR * 0.8 + lpL * 0.2) * breezeGain

        // Soft pentatonic wind chimes in gentle airy clusters
        nextChimeIn -= invSampleRate
        if nextChimeIn <= 0 {
            if clusterRemaining <= 0 {
                clusterRemaining = Int(rng.range(1, 3.6))
            }
            for i in 0..<chimes.count where !chimes[i].active {
                let idx = min(Self.pentatonic.count - 1, Int(rng.nextDouble() * Double(Self.pentatonic.count)))
                chimes[i].active = true
                chimes[i].freq = Self.pentatonic[idx]
                chimes[i].phase1 = 0
                chimes[i].phase2 = 0
                chimes[i].phase3 = 0
                chimes[i].age = 0
                chimes[i].attack = rng.range(0.015, 0.032)
                let tau = rng.range(2.6, 4.2)
                chimes[i].decay = exp(-invSampleRate / tau)
                chimes[i].peak = rng.range(0.065, 0.13)
                chimes[i].amp = chimes[i].peak
                chimes[i].pan = rng.range(0.2, 0.8)
                break
            }
            clusterRemaining -= 1
            nextChimeIn = clusterRemaining > 0 ? rng.range(0.22, 0.65) : rng.range(2.2, 5.2)
        }

        var chimeL = 0.0
        var chimeR = 0.0
        for i in 0..<chimes.count where chimes[i].active {
            let f = chimes[i].freq
            chimes[i].phase1 += 2.0 * .pi * f * invSampleRate
            chimes[i].phase2 += 2.0 * .pi * (f * 2.0) * invSampleRate
            chimes[i].phase3 += 2.0 * .pi * (f * 2.756) * invSampleRate
            let attackEnv = chimes[i].age < chimes[i].attack ? (chimes[i].age / chimes[i].attack) : 1.0
            chimes[i].age += invSampleRate
            let tone = (sin(chimes[i].phase1) + 0.14 * sin(chimes[i].phase2) + 0.05 * sin(chimes[i].phase3))
                * chimes[i].amp * attackEnv
            chimes[i].amp *= chimes[i].decay
            if chimes[i].amp < 0.00015 { chimes[i].active = false }
            chimeL += tone * (1.0 - chimes[i].pan)
            chimeR += tone * chimes[i].pan
        }

        return (breezeL + chimeL, breezeR + chimeR)
    }
}

@MainActor
final class StudyAudio: NSObject {
    static let shared = StudyAudio()
    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var activeSound: AmbientSound = .off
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
        activeSound = sound
        startEngine(for: sound)
    }

    func ring(if enabled: Bool) {
        guard enabled else { return }
        chime?.stop()
        chime = player("chime")
        chime?.volume = 0.6
        chime?.play()
    }

    func stop() {
        activeSound = .off
        tearDownEngine()
    }

    private func startEngine(for sound: AmbientSound) {
        tearDownEngine()
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        try? session.setActive(true)

        let engine = AVAudioEngine()
        let outputFormat = engine.outputNode.outputFormat(forBus: 0)
        let sampleRate = outputFormat.sampleRate > 0 ? outputFormat.sampleRate : 44_100
        guard let renderFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return }
        let synth = AmbientSoundSynthesizer(sound: sound, sampleRate: sampleRate)

        let node = AVAudioSourceNode(format: renderFormat) { _, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard buffers.count >= 2,
                  let leftData = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let rightData = buffers[1].mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }
            let count = Int(frameCount)
            for frame in 0..<count {
                let (l, r) = synth.nextStereoFrame()
                leftData[frame] = l
                rightData[frame] = r
            }
            return noErr
        }

        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: renderFormat)
        engine.mainMixerNode.outputVolume = 0.85
        do {
            try engine.start()
            self.engine = engine
            self.sourceNode = node
        } catch {
            engine.stop()
        }
    }

    private func tearDownEngine() {
        if let engine {
            engine.stop()
            if let sourceNode { engine.detach(sourceNode) }
        }
        sourceNode = nil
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

    private func player(_ name: String) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "mp3") else { return nil }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        return try? AVAudioPlayer(contentsOf: url)
    }
}
