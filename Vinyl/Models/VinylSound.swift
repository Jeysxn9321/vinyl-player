import AVFoundation

/// The needle and the surface noise, made from numbers: no audio file ships with the app. Pure, so it can be tested.
enum SoundSynth {
    static let rate = 22_050.0

    /// Soft surface noise with sparse pops. The end is cross-faded into the start, so it loops without a seam.
    static func crackle(seconds: Double = 12, rate: Double = SoundSynth.rate) -> [Float] {
        let n = Int(seconds * rate), fade = Int(0.25 * rate)
        guard n > fade * 4 else { return [] }
        var rng = SeededRNG(state: 11)
        let noise = hiss(n + fade, rate: rate, level: 0.07, rng: &rng)
        var out = Array(noise[0..<n])
        for i in 0..<fade {
            let w = Float(i) / Float(fade)
            out[i] = noise[i] * w + noise[n + i] * (1 - w)   // sample 0 is the one that follows the last
        }
        for _ in 0..<Int(seconds * 7) {
            let at = Int.random(in: fade..<(n - fade), using: &rng)
            let u = Float.random(in: 0...1, using: &rng)
            let decay = Double.random(in: 0.0002...0.0012, using: &rng)
            pop(&out, at: at, level: 0.05 + 0.55 * u * u * u, decay: decay * rate, rng: &rng)   // mostly quiet ones
        }
        return clamped(out)
    }

    /// The needle landing: a low thump, a short scratch, a few pops.
    static func needleDrop(rate: Double = SoundSynth.rate) -> [Float] {
        let n = Int(0.9 * rate)
        var rng = SeededRNG(state: 23)
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i) / rate
            let attack = min(1, t / 0.004)
            out[i] = Float(0.7 * attack * exp(-t / 0.07) * sin(2 * Double.pi * 68 * t))
        }
        let from = Int(0.04 * rate), length = Int(0.2 * rate)
        let scratch = hiss(length, rate: rate, level: 0.4, rng: &rng)
        for i in 0..<length { out[from + i] += scratch[i] * Float(sin(Double.pi * Double(i) / Double(length))) }
        for t in [0.28, 0.37, 0.52, 0.61, 0.76] {
            pop(&out, at: Int(t * rate), level: Float.random(in: 0.12...0.4, using: &rng), decay: 0.0006 * rate, rng: &rng)
        }
        return clamped(faded(out, samples: Int(0.03 * rate)))
    }

    /// The needle leaving: one short soft click.
    static func needleLift(rate: Double = SoundSynth.rate) -> [Float] {
        let n = Int(0.25 * rate)
        var rng = SeededRNG(state: 31)
        var out = hiss(n, rate: rate, level: 0.35, rng: &rng)
        for i in 0..<n {
            let t = Double(i) / rate
            let envelope: Double = 0.2 * min(1, t / 0.002) * exp(-t / 0.025)
            let thud = Float(envelope * sin(2 * Double.pi * 170 * t))
            out[i] = out[i] * Float(exp(-t / 0.008)) + thud
        }
        return clamped(faded(out, samples: Int(0.02 * rate)))
    }

    /// 16-bit mono WAV in memory, which AVAudioPlayer reads as it would a file.
    static func wav(_ samples: [Float], rate: Double = SoundSynth.rate) -> Data {
        var d = Data(capacity: 44 + samples.count * 2)
        func text(_ s: String) { d.append(contentsOf: Array(s.utf8)) }
        func u16(_ v: UInt16) { d.append(UInt8(v & 0xFF)); d.append(UInt8(v >> 8)) }
        func u32(_ v: UInt32) { u16(UInt16(v & 0xFFFF)); u16(UInt16(v >> 16)) }
        let bytes = UInt32(samples.count * 2), hz = UInt32(rate)
        text("RIFF"); u32(36 + bytes); text("WAVE")
        text("fmt "); u32(16); u16(1); u16(1); u32(hz); u32(hz * 2); u16(2); u16(16)
        text("data"); u32(bytes)
        for s in samples { u16(UInt16(bitPattern: Int16(max(-1, min(1, s)) * 32_767))) }
        return d
    }

    /// Noise kept between about 300 Hz and 4 kHz: neither rumble nor tape hiss.
    private static func hiss(_ count: Int, rate: Double, level: Float, rng: inout SeededRNG) -> [Float] {
        let high = Float(1 - exp(-2 * Double.pi * 4_000 / rate)), low = Float(1 - exp(-2 * Double.pi * 300 / rate))
        var a: Float = 0, b: Float = 0
        var out = [Float](repeating: 0, count: count)
        for i in 0..<count {
            a += high * (Float.random(in: -1...1, using: &rng) - a)
            b += low * (a - b)
            out[i] = (a - b) * level
        }
        return out
    }

    private static func pop(_ out: inout [Float], at: Int, level: Float, decay: Double, rng: inout SeededRNG) {
        let length = Int(decay * 6)
        for i in 0..<length where at + i < out.count {
            let body: Float = i == 0 ? 1 : Float.random(in: -1...1, using: &rng)
            out[at + i] += level * body * Float(exp(-Double(i) / decay))
        }
    }

    private static func faded(_ x: [Float], samples: Int) -> [Float] {
        var out = x
        let n = min(samples, x.count)
        for i in 0..<n { out[x.count - 1 - i] *= Float(i) / Float(n) }
        return out
    }

    private static func clamped(_ x: [Float]) -> [Float] { x.map { max(-1, min(1, $0)) } }
}

/// Plays the needle and the crackle on this device, beside the music (which iOS plays in another process).
/// Everything is best-effort: a failure leaves silence, never a message.
@MainActor final class VinylSound {
    static let shared = VinylSound()
    nonisolated static let needleKey = "sound.needle"
    nonisolated static let crackleKey = "sound.crackle"
    nonisolated static let volumeKey = "sound.crackleVolume"
    nonisolated static let defaultVolume = 0.35

    private var playing = false
    private var drop: AVAudioPlayer?
    private var lift: AVAudioPlayer?
    private var crackle: AVAudioPlayer?
    private var preparing = false
    private var dropWanted = false
    private var liftTask: Task<Void, Never>?     // waits a moment: between two songs the player can blink to "paused"
    private var crackleTask: Task<Void, Never>?  // starts the crackle after the drop, or stops it after its fade

    private var needleOn: Bool { UserDefaults.standard.bool(forKey: Self.needleKey) }
    private var crackleOn: Bool { UserDefaults.standard.bool(forKey: Self.crackleKey) }
    private var volume: Float { Float(UserDefaults.standard.object(forKey: Self.volumeKey) as? Double ?? Self.defaultVolume) }

    private init() {
        // A call, or headphones pulled out, stops our players: look again at what should be heard.
        for name in [AVAudioSession.interruptionNotification, AVAudioSession.routeChangeNotification] {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in VinylSound.shared.refresh() }
            }
        }
    }

    /// The one entry point for playback changes. Calling it again with the same value changes nothing.
    func update(playing now: Bool) {
        guard now != playing else { return }
        playing = now
        if now {
            let blinked = liftTask != nil
            liftTask?.cancel(); liftTask = nil
            dropWanted = needleOn && !blinked
            refresh()
        } else {
            dropWanted = false
            fadeOutCrackle()
            guard needleOn else { return }
            liftTask = Task {
                try? await Task.sleep(nanoseconds: 600_000_000)
                guard !Task.isCancelled else { return }
                liftTask = nil
                lift?.currentTime = 0
                lift?.play()
            }
        }
    }

    /// Disconnected: silence, without the needle's click.
    func stop() {
        playing = false; dropWanted = false
        liftTask?.cancel(); liftTask = nil
        fadeOutCrackle()
    }

    /// Also called when a setting changes. With both sounds off, the audio session is never touched.
    func refresh() {
        if !crackleOn { fadeOutCrackle() }
        guard playing, needleOn || crackleOn else { return }
        guard crackle != nil else { prepare(); return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, options: [.mixWithOthers])   // never interrupts or lowers the music
            try session.setActive(true)
        } catch { return }
        let dropping = dropWanted
        if dropping {
            dropWanted = false
            drop?.currentTime = 0
            drop?.play()
        }
        let wait: UInt64 = dropping ? 500_000_000 : 0
        guard crackleOn else { return }
        if let c = crackle, c.isPlaying, crackleTask == nil { c.volume = volume; return }
        crackleTask?.cancel()
        crackleTask = Task {
            if wait > 0 { try? await Task.sleep(nanoseconds: wait) }
            guard !Task.isCancelled, playing, crackleOn, let c = crackle else { return }
            if !c.isPlaying { c.volume = 0; c.play() }
            c.setVolume(volume, fadeDuration: 0.6)
            crackleTask = nil
        }
    }

    /// The slider, live.
    func volumeChanged() {
        if playing && crackleOn { crackle?.volume = volume }
    }

    private func fadeOutCrackle() {
        crackleTask?.cancel(); crackleTask = nil
        guard let c = crackle, c.isPlaying else { return }
        c.setVolume(0, fadeDuration: 0.4)
        crackleTask = Task {
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            c.pause()
            crackleTask = nil
        }
    }

    /// Makes the three sounds once, off the main thread.
    private func prepare() {
        guard !preparing else { return }
        preparing = true
        Task {
            let data = await Task.detached(priority: .userInitiated) {
                (SoundSynth.wav(SoundSynth.needleDrop()), SoundSynth.wav(SoundSynth.needleLift()), SoundSynth.wav(SoundSynth.crackle()))
            }.value
            drop = try? AVAudioPlayer(data: data.0)
            lift = try? AVAudioPlayer(data: data.1)
            crackle = try? AVAudioPlayer(data: data.2)
            crackle?.numberOfLoops = -1
            if crackle != nil { refresh() }
        }
    }
}
