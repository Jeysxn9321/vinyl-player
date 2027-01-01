import SwiftUI
import AppIntents

/// Small flat record used on the widgets (they cannot animate).
struct RecordGlyph: View {
    var tint: Color
    var cover: UIImage? = nil
    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            ZStack {
                Circle().fill(Color(white: 0.06))
                Circle().stroke(tint.opacity(0.55), lineWidth: max(1, s * 0.03))
                Circle().inset(by: s * 0.06).stroke(Color.white.opacity(0.07), lineWidth: 0.7)
                Circle().inset(by: s * 0.12).stroke(Color.white.opacity(0.08), lineWidth: 0.7)
                Circle().inset(by: s * 0.2).stroke(Color.white.opacity(0.06), lineWidth: 0.7)
                label(s * 0.36)
                Circle().fill(.black).frame(width: s * 0.06, height: s * 0.06)
            }.frame(width: s, height: s)
        }.aspectRatio(1, contentMode: .fit)
    }

    /// Widgets refuse oversized images, so the cover is scaled to the label first.
    @ViewBuilder private func label(_ d: CGFloat) -> some View {
        let px = max(1, (d * 3).rounded(.up))
        if let thumb = cover?.preparingThumbnail(of: CGSize(width: px, height: px)) {
            Image(uiImage: thumb).resizable().scaledToFill().frame(width: d, height: d).clipShape(Circle())
        } else {
            Circle().fill(tint.opacity(0.9)).frame(width: d, height: d)
        }
    }
}

/// Play/pause and next, on the widget.
struct TransportButtons: View {
    var isPlaying: Bool
    var body: some View {
        HStack(spacing: 10) {
            Button(intent: LunaraToggleIntent()) { icon(isPlaying ? "pause.fill" : "play.fill") }
                .accessibilityLabel(isPlaying ? String(localized: "Pause") : String(localized: "Play"))
            Button(intent: LunaraNextIntent()) { icon("forward.fill") }
                .accessibilityLabel("Next")
        }.buttonStyle(.plain)
    }
    private func icon(_ n: String) -> some View {
        Image(systemName: n).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 44, height: 30)
            .background(Color.white.opacity(0.14), in: Capsule())
    }
}
