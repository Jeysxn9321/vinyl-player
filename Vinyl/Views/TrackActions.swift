import SwiftUI
import MediaPlayer
import MusicKit

/// "Save" and "Add to playlist" for the song that is playing.
/// Apple Music has no public "favourite" call: the closest real action is adding the song to the library, which is what we do
/// (and the button says so).
enum TrackActions {
    static func isStoreID(_ s: String) -> Bool { !s.isEmpty && s.allSatisfy(\.isNumber) }
    private static func authorized() async -> Bool {
        if MPMediaLibrary.authorizationStatus() == .notDetermined {
            _ = await withCheckedContinuation { c in MPMediaLibrary.requestAuthorization { c.resume(returning: $0) } }
        }
        return MPMediaLibrary.authorizationStatus() == .authorized
    }

    static func addToAppleLibrary(_ id: String) async -> String? {
        guard isStoreID(id) else { return String(localized: "This song has no Apple Music store ID (it may already be a library item).") }
        guard await authorized() else { return String(localized: "Allow Media & Apple Music access in Settings to add songs.") }
        return await withCheckedContinuation { c in
            MPMediaLibrary.default().addItem(withProductID: id) { _, e in
                c.resume(returning: e == nil ? nil : String(localized: "Apple Music couldn't add that song."))
            }
        }
    }
}

/// The person picks one of their library playlists, or names a new one.
struct AddToPlaylistView: View {
    @ObservedObject var m: PlayerModel
    let trackID: String
    @Environment(\.dismiss) private var dismiss
    @State private var playlists: [Playlist] = []
    @State private var name = ""
    @State private var loading = true
    @State private var busy = false
    @State private var message: String?
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                if let message { Text(message).foregroundStyle(.orange) }
                Section {
                    TextField("New playlist", text: $name)
                    Button("Create") { Task { await create() } }.disabled(busy || trimmed.isEmpty)
                }
                Section {
                    if loading { ProgressView() }
                    ForEach(playlists) { p in
                        Button { Task { await add(p) } } label: {
                            HStack(spacing: 12) {
                                ArtThumb(url: nil, artwork: p.artwork, size: 44)
                                Text(p.name).lineLimit(1).foregroundStyle(.primary)
                                Spacer(minLength: 0)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(busy)
                    }
                }
            }
            .navigationTitle("Add to playlist")
            .toolbar { Button("Cancel") { dismiss() } }
            .task { await load() }
        }.preferredColorScheme(.dark)
    }

    func load() async {
        defer { loading = false }
        guard !CommandLine.arguments.contains("-demo"), let am = m.appleMusic else { return }
        do { playlists = try await am.myPlaylists() }
        catch { message = String(localized: "Couldn't load your playlists.") }
    }
    func add(_ p: Playlist) async {
        guard let am = m.appleMusic else { return }
        busy = true; defer { busy = false }
        if let e = await am.add(songID: trackID, to: p) { message = e }
        else { m.flash(String(localized: "Added to \(p.name)")); dismiss() }
    }
    func create() async {
        guard let am = m.appleMusic else { return }
        let title = trimmed
        busy = true; defer { busy = false }
        if let e = await am.createPlaylist(named: title, songID: trackID) { message = e }
        else { m.flash(String(localized: "Added to \(title)")); dismiss() }
    }
}
