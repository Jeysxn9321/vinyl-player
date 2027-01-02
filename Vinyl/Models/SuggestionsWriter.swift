import Foundation
import MusicKit

/// Writes the widget picker's suggestions from the user's Apple Music account, at most once per hour.
@MainActor enum SuggestionsWriter {
    private static let stampKey = "suggestionsWritten"
    private static var running = false

    static func refresh(_ am: AppleMusicProvider) async {
        guard SharedStore.available, !running, !CommandLine.arguments.contains("-demo") else { return }
        await shareCatalog(am)
        LunaraShortcuts.albumsChanged()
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
        next.picks = AlbumSuggestions.load()?.picks      // one may have been chosen meanwhile
        if !recent.isEmpty { next.recent = recent }
        if !library.isEmpty { next.library = library }
        if !top.isEmpty { next.top = top }
        let clean = next.cleaned()
        guard !clean.isEmpty else { return }
        AlbumSuggestions.save(clean)
        UserDefaults.standard.set(Date(), forKey: stampKey)
        LunaraShortcuts.albumsChanged()
    }

    /// The key for the widget's own searches, renewed a week before it ends.
    private static func shareCatalog(_ am: AppleMusicProvider) async {
        if let d = SharedStore.read(CatalogAccess.file), let a = try? JSONDecoder().decode(CatalogAccess.self, from: d),
           !CatalogAccess.expired(a.token, margin: 7 * 86400) { return }
        guard let country = try? await MusicDataRequest.currentCountryCode else { return }
        var token = try? await MusicDataRequest.tokenProvider.developerToken(options: [])
        if let t = token, CatalogAccess.expired(t, margin: 86400) {
            token = (try? await MusicDataRequest.tokenProvider.developerToken(options: .ignoreCache)) ?? t
        }
        guard let token, !CatalogAccess.expired(token), PlayerModel.shared.provider === am else { return }
        CatalogAccess.save(CatalogAccess(token: token, country: country.lowercased()))
    }

    static func forget() {
        // the widget's albums were chosen by hand: they stay, the account's own lists go
        AlbumSuggestions.setShelf(AlbumSuggestions.load()?.picks ?? [], alone: true)
        CatalogAccess.save(nil)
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
