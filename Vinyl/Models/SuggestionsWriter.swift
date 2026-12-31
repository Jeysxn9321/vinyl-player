import Foundation
import MusicKit

/// Writes the widget picker's suggestions from the user's Apple Music account, at most once per hour.
@MainActor enum SuggestionsWriter {
    private static let stampKey = "suggestionsWritten"
    private static var running = false

    static func refresh(_ am: AppleMusicProvider) async {
        guard SharedStore.available, !running, !CommandLine.arguments.contains("-demo") else { return }
        let old = AlbumSuggestions.load()
        if old != nil, let last = UserDefaults.standard.object(forKey: stampKey) as? Date,
           Date().timeIntervalSince(last) < 3600 { return }
        running = true
        defer { running = false }

        let played = await am.recentlyPlayed()
        let recent: [SuggestedAlbum] = played.filter(\.isAlbum).map {
            SuggestedAlbum(id: $0.id, title: $0.name, artist: $0.subtitle, art: WatchItem.web($0.imageURL) ?? "")
        }
        let library = await libraryAlbums()
        let top = await AlbumSuggestions.topAlbums(limit: AlbumSuggestions.cap)
        // Disconnected while the requests ran: write nothing.
        guard PlayerModel.shared.provider === am else { return }
        // A request that failed keeps what was there before.
        var next = old ?? AlbumSuggestions()
        if !recent.isEmpty { next.recent = recent }
        if !library.isEmpty { next.library = library }
        if !top.isEmpty { next.top = top }
        let clean = next.cleaned()
        guard !clean.isEmpty else { return }
        AlbumSuggestions.save(clean)
        UserDefaults.standard.set(Date(), forKey: stampKey)
    }

    static func forget() {
        AlbumSuggestions.save(nil)
        UserDefaults.standard.removeObject(forKey: stampKey)
    }

    /// Only the Apple Music API tells which catalogue album a library album is.
    private static func libraryAlbums() async -> [SuggestedAlbum] {
        var out: [SuggestedAlbum] = []
        var offset = 0
        while out.count < AlbumSuggestions.cap, offset < 500 {
            let address = "https://api.music.apple.com/v1/me/library/albums?include=catalog&limit=100&offset=\(offset)"
            guard let u = URL(string: address),
                  let res = try? await MusicDataRequest(urlRequest: URLRequest(url: u)).response() else { break }
            let page = AlbumSuggestions.libraryPage(res.data)
            out += page.albums
            if !page.more { break }
            offset += 100
        }
        return out
    }
}
