import SwiftUI
import AVKit

/// Long-press menu on a song row: "Play next" and "Add to queue".
struct QueueActions: ViewModifier {
    let m: PlayerModel
    let song: SongItem
    @State private var note: String?

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button { run(next: true) } label: { Label("Play next", systemImage: "text.insert") }
                Button { run(next: false) } label: { Label("Add to queue", systemImage: "text.append") }
            }
            .overlay(alignment: .trailing) {
                if let note {
                    Text(note).font(.caption.weight(.medium)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.ultraThinMaterial, in: Capsule()).transition(.opacity)
                }
            }
    }

    private func run(next: Bool) {
        Task {
            let err: String?
            if let am = m.appleMusic { err = await am.enqueue(song, next: next) }
            else { err = String(localized: "Apple Music isn't connected.") }
            withAnimation { note = err ?? (next ? String(localized: "Playing next") : String(localized: "Added to queue")) }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            withAnimation { note = nil }
        }
    }
}

extension View {
    func queueActions(_ m: PlayerModel, _ song: SongItem) -> some View { modifier(QueueActions(m: m, song: song)) }
}

/// System AirPlay picker. It routes this device's audio.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = UIColor.white.withAlphaComponent(0.7)
        v.activeTintColor = .white
        v.prioritizesVideoDevices = false
        return v
    }
    func updateUIView(_ v: AVRoutePickerView, context: Context) {}
}
