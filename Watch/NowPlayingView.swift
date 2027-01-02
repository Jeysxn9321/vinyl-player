import SwiftUI
import UIKit

struct NowPlayingView: View {
    @ObservedObject var phone: PhoneLink

    private var state: WatchState { phone.state ?? WatchState() }
    private var tint: Color { Color(red: state.tintR, green: state.tintG, blue: state.tintB) }

    @State private var showControls = true
    @State private var taps = 0              // each tap starts the wait again
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    /// The buttons stay while nothing plays: there is a choice to make, and no record turning to look at.
    private var controlsShown: Bool { !dimmed && (showControls || voiceOver || !state.isPlaying) }

    var body: some View {
        GeometryReader { g in
            ZStack {
                // the record takes the whole width of the screen; the text and buttons lie over its lower edge
                RecordView(cover: state.cover.flatMap { UIImage(data: $0) }, tint: tint, playing: state.isPlaying && !phone.needsPhone)
                    .frame(width: g.size.width, height: g.size.width)
                    .position(x: g.size.width / 2, y: min(g.size.width / 2 + 2, g.size.height / 2))
                VStack(spacing: 6) {
                    Spacer(minLength: 0)
                    if phone.needsPhone {
                        Text("Open Lunara on your iPhone.")
                            .font(.footnote).multilineTextAlignment(.center)
                    } else {
                        titles
                        if controlsShown { controls.transition(.move(edge: .bottom).combined(with: .opacity)) }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
                .frame(width: g.size.width, height: g.size.height)
                .background(alignment: .bottom) {
                    LinearGradient(colors: [.clear, .black.opacity(0.75), .black.opacity(0.95)], startPoint: .top, endPoint: .bottom)
                        .frame(height: g.size.height * (controlsShown ? 0.52 : 0.34))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                taps += 1
                showControls.toggle()
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.25), value: controlsShown)
        .foregroundStyle(.white)
        .task(id: "\(taps)-\(state.isPlaying)") {
            // a few seconds later the record is alone again
            guard showControls, state.isPlaying else { return }
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !Task.isCancelled { showControls = false }
        }
    }

    private var titles: some View {
        VStack(spacing: 0) {
            Text(state.title.isEmpty ? String(localized: "Nothing playing") : state.title).font(.headline).lineLimit(1)
            Text(phone.note ?? state.artist).font(.caption2).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
        }
        .shadow(color: .black, radius: 3)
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
        Button { taps += 1; action() } label: {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(Color(white: 0.28).opacity(0.85), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }
}
