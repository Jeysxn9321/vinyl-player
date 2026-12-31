import SwiftUI
import MediaPlayer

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
        guard isStoreID(id) else { return "This song has no Apple Music store ID (it may already be a library item)." }
        guard await authorized() else { return "Allow Media & Apple Music access in Settings to add songs." }
        return await withCheckedContinuation { c in
            MPMediaLibrary.default().addItem(withProductID: id) { _, e in
                c.resume(returning: e == nil ? nil : "Apple Music couldn't add that song.")
            }
        }
    }

    /// Apple Music only lets an app write to playlists it created, so songs go to one playlist named "Lunara".
    static let applePlaylistID = UUID(uuidString: "5C7E2A52-0D6B-4E8E-9F0B-4C0A1E7A1A11")!
    static func addToAppleLunaraPlaylist(_ id: String) async -> String? {
        guard isStoreID(id) else { return "This song has no Apple Music store ID." }
        guard await authorized() else { return "Allow Media & Apple Music access in Settings to add songs." }
        return await withCheckedContinuation { c in
            let meta = MPMediaPlaylistCreationMetadata(name: "Lunara")
            MPMediaLibrary.default().getPlaylist(with: applePlaylistID, creationMetadata: meta) { pl, _ in
                guard let pl else { c.resume(returning: "Couldn't open the Lunara playlist."); return }
                pl.addItem(withProductID: id) { e2 in c.resume(returning: e2 == nil ? nil : "Apple Music couldn't add that song.") }
            }
        }
    }
}

struct AddToPlaylistView: View {
    @ObservedObject var m: PlayerModel
    let trackID: String
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                if let message { Text(message).foregroundStyle(.orange) }
                Button { Task { await addApple() } } label: {
                    VStack(alignment: .leading) {
                        Text("Lunara playlist")
                        Text("Created in your Apple Music library the first time. Apple only lets an app edit playlists it made.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain)
            }
            .navigationTitle("Add to playlist")
            .toolbar { Button("Cancel") { dismiss() } }
        }.preferredColorScheme(.dark)
    }

    func addApple() async {
        if let e = await TrackActions.addToAppleLunaraPlaylist(trackID) { message = e }
        else { m.flash("Added to the Lunara playlist"); dismiss() }
    }
}
