import SwiftUI

/// What the home-screen widget shows: the last track Lunara saw, shared through the App Group.
/// When the data is missing the widget shows a static record, never an error.
struct WidgetSnapshot: Codable, Equatable {
    var title: String
    var artist: String
    var isPlaying: Bool
    var tintR: Double
    var tintG: Double
    var tintB: Double
    var trackID: String? = nil
    var tint: Color { Color(red: tintR, green: tintG, blue: tintB) }

    /// Stored as a file in the shared App Group container.
    private static let file = "snapshot.json"
    static func load() -> WidgetSnapshot? {
        guard let d = SharedStore.read(file) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: d)
    }
    static func save(_ s: WidgetSnapshot?) {
        SharedStore.write(s.flatMap { try? JSONEncoder().encode($0) }, file)
    }
}

/// Widget body, also rendered inside the app under `-widget` for a CI screenshot.
struct RecordWidgetView: View {
    var snap: WidgetSnapshot?
    var cover: UIImage? = nil
    var wide: Bool
    var body: some View {
        HStack(spacing: 14) {
            CollectionDisc(image: snap == nil ? nil : cover, tint: snap?.tint ?? Color(white: 0.35))
                .frame(width: wide ? 96 : 64, height: wide ? 96 : 64)
            if wide || snap == nil { text }
            if !wide && snap != nil { Spacer(minLength: 0) }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .overlay(alignment: .bottomLeading) {
            if !wide, let s = snap {
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.title).font(.footnote.bold()).lineLimit(1)
                    Text(s.artist).font(.caption2).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                }
            }
        }
    }
    @ViewBuilder private var text: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let s = snap {
                Text("LAST PLAYED").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.5))
                Text(s.title).font(.headline).lineLimit(2)
                Text(s.artist).font(.subheadline).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                TransportButtons(isPlaying: s.isPlaying).padding(.top, 3)
            } else {
                Text("Lunara").font(.headline)
                Text("Play something to fill this widget.").font(.caption).foregroundStyle(.white.opacity(0.65))
            }
        }
    }
}
