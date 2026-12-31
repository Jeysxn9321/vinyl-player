import SwiftUI

/// Home-screen widget: remembers the last track and its cover (both kept when playback stops).
/// The lock screen and Dynamic Island show the system's own Apple Music player.
@MainActor enum WidgetSync {
    static func save(_ s: MusicState, tint: Color, cover: UIImage?) {
        guard let t = s.track else { return }
        var r: CGFloat = 0.1, g: CGFloat = 0.1, b: CGFloat = 0.1, a: CGFloat = 0
        UIColor(tint).getRed(&r, green: &g, blue: &b, alpha: &a)
        let coverChanged = LastPlayed.writeCover(cover)
        LastPlayed.save(WidgetSnapshot(title: t.title, artist: t.artist, isPlaying: s.isPlaying,
            tintR: Double(min(1, r * 3.5)), tintG: Double(min(1, g * 3.5)), tintB: Double(min(1, b * 3.5)),
            trackID: t.id), coverChanged: coverChanged)
    }
}
