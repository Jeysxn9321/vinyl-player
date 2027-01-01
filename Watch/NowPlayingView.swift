import SwiftUI
import UIKit

struct NowPlayingView: View {
    @ObservedObject var phone: PhoneLink

    private var state: WatchState { phone.state ?? WatchState() }
    private var tint: Color { Color(red: state.tintR, green: state.tintG, blue: state.tintB) }

    var body: some View {
        VStack(spacing: 4) {
            RecordView(cover: state.cover.flatMap { UIImage(data: $0) }, tint: tint, playing: state.isPlaying && !phone.needsPhone)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if phone.needsPhone {
                Text("Open Lunara on your iPhone.")
                    .font(.footnote).multilineTextAlignment(.center)
            } else {
                titles
                controls
            }
        }
        .padding(.horizontal, 4)
        .foregroundStyle(.white)
    }

    private var titles: some View {
        VStack(spacing: 0) {
            Text(state.title.isEmpty ? String(localized: "Nothing playing") : state.title).font(.headline).lineLimit(1)
            Text(phone.note ?? state.artist).font(.caption2).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
        }
    }

    private var controls: some View {
        HStack(spacing: 6) {
            button("backward.fill", String(localized: "Previous")) { phone.command(.previous) }
            button(state.isPlaying ? "pause.fill" : "play.fill", state.isPlaying ? String(localized: "Pause") : String(localized: "Play")) {
                phone.command(state.isPlaying ? .pause : .play)
            }
            button("forward.fill", String(localized: "Next")) { phone.command(.next) }
        }
    }

    private func button(_ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(Color.white.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }
}
