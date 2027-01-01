import SwiftUI
import MusicKit

/// One playable song row, used by search, charts and album pages. `id` is the Apple Music ID.
struct SongItem: Identifiable, Hashable {
    var id: String
    var title: String
    var artist: String
    var imageURL: URL?
    var artwork: Artwork? = nil
    static func == (a: SongItem, b: SongItem) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

/// Square cover: MusicKit artwork when we have it (library items), else a normal web image.
struct ArtThumb: View {
    var url: URL?
    var artwork: Artwork?
    var size: CGFloat
    var body: some View {
        Group {
            if let artwork { ArtworkImage(artwork, width: size) }
            else { AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Color(white: 0.22) } }
        }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

struct SongRow: View {
    var s: SongItem
    var showsPlay = true
    var body: some View {
        HStack(spacing: 12) {
            ArtThumb(url: s.imageURL, artwork: s.artwork, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(s.title).lineLimit(1).foregroundStyle(.primary)
                if !s.artist.isEmpty { Text(s.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if showsPlay { Image(systemName: "play.fill").font(.caption).foregroundStyle(.secondary) }
        }
        .contentShape(Rectangle())
    }
}

/// Stub rows for `-demo` (CI screenshots); the demo path never calls MusicKit.
enum DemoSongs {
    static let all: [SongItem] = [
        .init(id: "d1", title: "Family Matters", artist: "Demo Artist", imageURL: nil),
        .init(id: "d2", title: "Late Night Drive", artist: "Demo Artist", imageURL: nil),
        .init(id: "d3", title: "Neon Coast", artist: "Another Band", imageURL: nil),
        .init(id: "d4", title: "Paper Planes", artist: "Another Band", imageURL: nil),
        .init(id: "d5", title: "Slow Burn", artist: "Demo Artist", imageURL: nil),
    ]
}

/// Tracks of one Apple Music playlist or library album.
struct AMTracksView: View {
    @ObservedObject var m: PlayerModel
    let item: AMItem
    var onPlayed: () -> Void
    @State private var songs: [SongItem] = []
    @State private var loading = true
    @State private var message: String?
    private var demo: Bool { CommandLine.arguments.contains("-demo") }

    var body: some View {
        List {
            Button { Task { await playAll() } } label: { Label(item.isAlbum ? String(localized: "Play album") : String(localized: "Play playlist"), systemImage: "play.circle.fill") }
            if let message { Text(message).foregroundStyle(.orange) }
            if loading { ProgressView() }
            else if songs.isEmpty { Text("No songs found.").foregroundStyle(.secondary) }
            ForEach(songs) { s in
                Button { Task { await play(s) } } label: { SongRow(s: s) }.buttonStyle(.plain).queueActions(m, s)
            }
        }
        .navigationTitle(item.name).navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    func load() async {
        defer { loading = false }
        if demo { songs = DemoSongs.all; return }
        do { songs = try await m.appleMusic?.tracks(of: item) ?? [] }
        catch { message = String(localized: "Couldn't load the songs. Check your connection.") }
    }
    func play(_ s: SongItem) async {
        if demo { onPlayed(); return }
        if let e = await m.appleMusic?.play(songID: s.id, fromList: true) {
            if e != AppleMusicProvider.offered { message = e }
        } else { onPlayed() }
    }
    func playAll() async {
        if demo { onPlayed(); return }
        if let e = await m.appleMusic?.play(item) {
            if e != AppleMusicProvider.offered { message = e }
        } else { onPlayed() }
    }
}
