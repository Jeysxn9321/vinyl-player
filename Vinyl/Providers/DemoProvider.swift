import UIKit

/// Which song comes after which in the demo. Pure, so it can be tested.
enum DemoQueue {
    /// The order songs are played in. Shuffled, the current song stays first and the others follow.
    static func order(count: Int, current: Int, shuffle: Bool) -> [Int] {
        let all = Array(0..<count)
        guard shuffle else { return all }
        return [current] + all.filter { $0 != current }.shuffled()
    }

    /// `ended` is true when the song finished by itself; only then does repeat-one replay it.
    static func step(order: [Int], current: Int, forward: Bool, ended: Bool,
                     repeatMode: RepeatMode) -> (index: Int, playing: Bool) {
        if ended && repeatMode == .one { return (current, true) }
        guard let at = order.firstIndex(of: current) else { return (order.first ?? 0, false) }
        let to = at + (forward ? 1 : -1)
        if order.indices.contains(to) { return (order[to], true) }
        if repeatMode == .all { return (order[(to + order.count) % order.count], true) }
        // Past the last song: back to the first, stopped. Before the first: start it again.
        return forward ? (order[0], false) : (current, true)
    }
}

/// "Try it without Apple Music": invented songs and a clock that moves the progress bar. It makes no sound,
/// asks for nothing and stores nothing but the covers it draws.
@MainActor final class DemoProvider: MusicProvider {
    let kind = ProviderKind.demo
    var onState: ((MusicState) -> Void)?
    private var tracks: [Track] = []
    private var order: [Int] = []
    private var index = 0
    private var shuffle = false            // kept here: the demo must not change the person's own choices
    private var repeatMode = RepeatMode.off
    private var base: TimeInterval = 0     // position when the current run started
    private var since: Date?               // nil while paused
    private var timer: Timer?

    private var position: TimeInterval { base + (since.map { Date().timeIntervalSince($0) } ?? 0) }

    func authorize() async throws {
        tracks = Self.songs()
        order = DemoQueue.order(count: tracks.count, current: 0, shuffle: false)
        index = 0; base = 0; since = Date()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        publish()
    }

    func disconnect() {
        timer?.invalidate(); timer = nil
        base = 0; since = nil
    }

    func play() async { if since == nil { since = Date() }; publish() }
    func pause() async { base = position; since = nil; publish() }
    func next() async { move(forward: true, ended: false) }
    func previous() async {
        if position > 3 { await seek(to: 0) } else { move(forward: false, ended: false) }
    }
    func seek(to t: TimeInterval) async {
        base = max(0, t)
        if since != nil { since = Date() }
        publish()
    }
    func setShuffle(_ on: Bool) async {
        shuffle = on
        order = DemoQueue.order(count: tracks.count, current: index, shuffle: on)
        publish()
    }
    func setRepeat(_ mode: RepeatMode) async { repeatMode = mode; publish() }

    private func tick() {
        guard since != nil, tracks.indices.contains(index) else { return }
        if position >= tracks[index].duration { move(forward: true, ended: true) } else { publish() }
    }

    private func move(forward: Bool, ended: Bool) {
        let r = DemoQueue.step(order: order, current: index, forward: forward, ended: ended, repeatMode: repeatMode)
        let playing = since != nil && r.playing   // skipping while paused stays paused
        index = r.index
        base = 0
        since = playing ? Date() : nil
        publish()
    }

    private func publish() {
        guard tracks.indices.contains(index) else { return }
        let t = tracks[index]
        onState?(MusicState(shuffle: shuffle, repeatMode: repeatMode, track: t, isPlaying: since != nil,
                            progress: min(position, t.duration), provider: .demo))
    }

    private static func songs() -> [Track] {
        let list: [(title: String, album: String, duration: TimeInterval, top: UIColor, bottom: UIColor)] = [
            ("Paper Moon Harbor", "Night Tides", 184, .systemIndigo, .systemTeal),
            ("Slow Orbit", "Night Tides", 212, .systemPurple, .systemPink),
            ("Porch Light", "Small Hours", 196, .systemOrange, .systemRed),
        ]
        return list.enumerated().map { n, s in
            Track(id: "demo-\(n)", title: s.title, artist: "Lunara", album: s.album,
                  artworkURL: cover(n, top: s.top, bottom: s.bottom), duration: s.duration)
        }
    }

    /// Draws a cover and writes it to Caches: a track's artwork is an address.
    private static func cover(_ n: Int, top: UIColor, bottom: UIColor) -> URL? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 600), format: format)
        let data = renderer.pngData { c in
            let cg = c.cgContext
            let colors = [top.cgColor, bottom.cgColor] as CFArray
            if let g = CGGradient(colorsSpace: nil, colors: colors, locations: [0, 1]) {
                cg.drawLinearGradient(g, start: .zero, end: CGPoint(x: 600, y: 600), options: [])
            }
            UIColor.white.withAlphaComponent(0.8).setFill()
            cg.fillEllipse(in: CGRect(x: 120 + n * 90, y: 110 + n * 40, width: 180, height: 180))
        }
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("demo-cover-\(n).png")
        do { try data.write(to: url, options: .atomic) } catch { return nil }
        return url
    }
}
