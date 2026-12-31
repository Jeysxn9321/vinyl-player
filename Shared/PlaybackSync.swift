import SwiftUI
import WidgetKit
import ActivityKit
import AppIntents
import MusicKit

/// The last-played record's cover and snapshot in the App Group, written by the app and the buttons.
enum LastPlayed {
    static let kind = "LunaraRecord"
    private static let coverFile = "cover.jpg"

    static func cover() -> UIImage? { SharedStore.read(coverFile).flatMap { UIImage(data: $0) } }
    static var coverStamp: Int? { SharedStore.read(coverFile)?.count }

    /// Stores (or removes) the cover. Returns true when the file changed.
    static func writeCover(_ image: UIImage?) -> Bool {
        let d = image.flatMap { jpeg($0) }
        guard d != SharedStore.read(coverFile) else { return false }
        return SharedStore.write(d, coverFile)
    }

    /// Stores the snapshot and reloads the widget only if it or the cover changed.
    static func save(_ s: WidgetSnapshot, coverChanged: Bool) {
        let changed = WidgetSnapshot.load() != s
        if changed { WidgetSnapshot.save(s) }
        if changed || coverChanged { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
    }

    /// Centre-cropped square, at most 400 px.
    private static func jpeg(_ i: UIImage) -> Data? {
        let w = i.size.width * i.scale, h = i.size.height * i.scale
        let short = min(w, h)
        guard short >= 1 else { return nil }
        let side = min(short, 400).rounded(.down)
        let k = side / short
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        let r = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: f)
        return r.jpegData(withCompressionQuality: 0.85) { _ in
            i.draw(in: CGRect(x: (side - w * k) / 2, y: (side - h * k) / 2, width: w * k, height: h * k))
        }
    }
}

/// What the widget and Live Activity buttons do. The intents run in the app's process.
@MainActor enum RemoteControl {
    /// Set by the provider while playback goes through the system-player fallback; the buttons then do nothing.
    nonisolated static let fallbackKey = "am.fallback"

    private static var allowed: Bool {
        let d = UserDefaults.standard
        return d.string(forKey: "lastProvider") == "appleMusic" && !d.bool(forKey: fallbackKey)
    }

    static func toggle() async {
        guard allowed else { return }
        let player = ApplicationMusicPlayer.shared
        let wasPlaying = player.state.playbackStatus == .playing
        if wasPlaying { player.pause() }
        else {
            do { try await player.play() } catch { return }
        }
        await refresh(playing: !wasPlaying)
    }

    static func next() async {
        guard allowed else { return }
        let player = ApplicationMusicPlayer.shared
        do { try await player.skipToNextEntry() } catch { return }
        try? await Task.sleep(nanoseconds: 400_000_000)   // the queue's current entry settles shortly after
        await refresh(playing: player.state.playbackStatus == .playing)
    }

    /// Brings the snapshot, cover, widget and Live Activity up to date.
    private static func refresh(playing: Bool) async {
        guard var snap = WidgetSnapshot.load() else { return }
        let player = ApplicationMusicPlayer.shared
        var duration: TimeInterval = 0
        var newTrack = false
        var coverChanged = false
        if let entry = player.queue.currentEntry {
            var key = entry.id, title = entry.title, artist = entry.subtitle ?? ""
            if case .song(let song)? = entry.item {
                key = song.id.rawValue
                title = song.title
                artist = song.artistName
                duration = song.duration ?? 0
            }
            newTrack = key != snap.trackID
            if newTrack {
                snap.trackID = key
                snap.title = title
                snap.artist = artist
            }
            if newTrack || LastPlayed.coverStamp == nil {
                coverChanged = await fetchCover(entry.artwork)
            }
        }
        snap.isPlaying = playing
        LastPlayed.save(snap, coverChanged: coverChanged)

        let time = player.playbackTime
        let began = Date().addingTimeInterval(-time)
        for activity in Activity<LunaraActivityAttributes>.activities {
            var s = activity.content.state
            s.title = snap.title
            s.artist = snap.artist
            s.isPlaying = playing
            var length = duration
            if length <= 0, !newTrack, let a = s.start, let b = s.end { length = b.timeIntervalSince(a) }
            s.start = playing ? began : nil
            s.end = length > 0 ? began.addingTimeInterval(length) : nil
            if length > 0 { s.progress = min(max(time / length, 0), 1) }
            else if newTrack { s.progress = 0 }
            s.cover = LastPlayed.coverStamp
            await activity.update(ActivityContent(state: s, staleDate: s.end))
        }
    }

    /// Library artwork has no web URL: the record then keeps its tint.
    private static func fetchCover(_ artwork: Artwork?) async -> Bool {
        guard let u = artwork?.url(width: 400, height: 400),
              let (d, _) = try? await URLSession.shared.data(from: u),
              let image = UIImage(data: d) else { return LastPlayed.writeCover(nil) }
        return LastPlayed.writeCover(image)
    }
}

struct LunaraToggleIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Play or pause"
    static var isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult {
        await RemoteControl.toggle()
        return .result()
    }
}

struct LunaraNextIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Next track"
    static var isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult {
        await RemoteControl.next()
        return .result()
    }
}
