import Foundation
import MusicKit
import MediaPlayer

/// One row in the Apple Music library browser.
struct AMItem: Identifiable, Hashable {
    var id: String
    var name: String
    var subtitle: String
    var imageURL: URL?
    var isAlbum: Bool
    /// Library artwork is a musicKit:// URL that AsyncImage cannot load; MusicKit's own view can.
    var artwork: Artwork? = nil
    static func == (a: AMItem, b: AMItem) -> Bool { a.id == b.id && a.isAlbum == b.isAlbum }
    func hash(into h: inout Hasher) { h.combine(id); h.combine(isAlbum) }
}

struct AMArtist: Identifiable, Hashable { var id: String; var name: String }

/// Everything a search finds, grouped for the library screen.
struct AMSearch {
    var songs: [SongItem] = []
    var albums: [CatalogAlbum] = []
    var artists: [AMArtist] = []
    var playlists: [AMItem] = []
    var isEmpty: Bool { songs.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty }
}

/// What the charts show on the library screen.
struct AMCharts {
    var albums: [CatalogAlbum] = []
    var songs: [SongItem] = []
    var playlists: [AMItem] = []
}

/// Controls the app's own ApplicationMusicPlayer. MusicKit does not expose the
/// system Music app's playback to third parties, so playback must start in this app.
@MainActor final class AppleMusicProvider: MusicProvider {
    let kind = ProviderKind.appleMusic
    var onState: ((MusicState) -> Void)?
    private let player = ApplicationMusicPlayer.shared
    private var timer: Timer?

    /// Up-next list from the app's own player queue (empty when playback goes through the system-player fallback).
    func queue() -> PlayQueue {
        let entries = Array(player.queue.entries)
        let cur = player.queue.currentEntry
        let idx = entries.firstIndex { $0.id == cur?.id } ?? -1
        func item(_ e: ApplicationMusicPlayer.Queue.Entry, _ n: Int) -> QueueItem {
            .init(id: n, title: e.title, subtitle: e.subtitle ?? "", imageURL: nil, artwork: e.artwork)
        }
        let up = entries.enumerated().filter { $0.offset > idx }.prefix(50).map { item($0.element, $0.offset) }
        return .init(now: cur.map { item($0, max(idx, 0)) }, upNext: Array(up))
    }
    /// The queue as it stands, for the listening history. nil with the system-player fallback.
    func queueSongs() -> (songs: [Track], current: Int)? {
        guard !useMP, let cur = player.queue.currentEntry else { return nil }
        let entries = Array(player.queue.entries)
        guard let index = entries.firstIndex(where: { $0.id == cur.id }) else { return nil }
        let songs: [Track] = entries.map { e in
            // An entry that is not a resolved song has no length: the history then leaves it alone.
            guard case .song(let s)? = e.item else { return Track(id: e.id, title: e.title, artist: "", album: "", artworkURL: nil, duration: 0) }
            return Track(id: s.id.rawValue, title: s.title, artist: s.artistName, album: s.albumTitle ?? "",
                         artworkURL: s.artwork?.url(width: 600, height: 600), duration: s.duration ?? 0)
        }
        return (songs, index)
    }
    var hasQueue: Bool { useMP ? mp.nowPlayingItem != nil : player.queue.currentEntry != nil }
    var isPlaying: Bool { useMP ? mp.playbackState == .playing : player.state.playbackStatus == .playing }

    /// Jump to a row of the up-next list (row id = position in the queue entries).
    func jump(toRow n: Int, from now: Int) async {
        if useMP {
            for _ in 0..<max(1, min(n - now, 50)) { mp.skipToNextItem() }
        } else {
            let entries = Array(player.queue.entries)
            guard entries.indices.contains(n) else { return }
            player.queue.currentEntry = entries[n]
            try? await player.play()
        }
        publish()
    }
    /// Adds a song after the current one (`next`) or at the end of the queue.
    func enqueue(_ s: SongItem, next: Bool) async -> String? {
        if useMP {
            guard TrackActions.isStoreID(s.id) else { return String(localized: "This song can't join the current queue. Start it from its own list.") }
            let d = MPMusicPlayerStoreQueueDescriptor(storeIDs: [s.id])
            if next { mp.prepend(d) } else { mp.append(d) }
            publish(); return nil
        }
        guard player.queue.currentEntry != nil else { return String(localized: "Start playing something first, then queue songs.") }
        let pos: ApplicationMusicPlayer.Queue.EntryInsertionPosition = next ? .afterCurrentEntry : .tail
        do {
            if let t = trackCache[s.id] ?? current.first(where: { $0.id.rawValue == s.id }) { try await player.queue.insert(t, position: pos) }
            else if let song = songCache[s.id] { try await player.queue.insert(song, position: pos) }
            else { return String(localized: "This song can't join the current queue. Start it from its own list.") }
            return nil
        } catch { return String(localized: "Couldn't add that song.") }
    }
    // MusicKit objects seen so far, by ID, so they can be opened and played later.
    private var playlistCache: [String: Playlist] = [:]
    private var albumCache: [String: Album] = [:]
    private var artistCache: [String: Artist] = [:]
    private var songCache: [String: Song] = [:]
    private var trackCache: [String: MusicKit.Track] = [:]
    private var current: [MusicKit.Track] = []   // songs of the album/playlist whose list is open
    /// Fallback for when a MusicKit catalog request fails: results come from the public iTunes Search API
    /// and play through the system music player by store ID.
    private let mp = MPMusicPlayerController.applicationMusicPlayer
    private var useMP = false {
        didSet { UserDefaults.standard.set(useMP, forKey: RemoteControl.fallbackKey) }
    }
    /// Returned by the play calls when Apple's subscription offer is shown instead.
    nonisolated static let offered = "offer"
    private var subscription: MusicSubscription?
    private var libraryIDs = Set<String>()   // the user's own items, which may play without a subscription
    private var itunes: [String: (title: String, artist: String, album: String, art: URL?, dur: Double)] = [:]
    private static let playError = String(localized: "Couldn't start playback. Check your Apple Music subscription and connection.")

    static var isAuthorized: Bool { MusicAuthorization.currentStatus == .authorized }

    func authorize() async throws {
        let s = await MusicAuthorization.request()
        guard s == .authorized else { throw MusicError.denied }
        applyModes()
        startPolling()
        Task { subscription = try? await MusicSubscription.current }
    }
    func disconnect() { timer?.invalidate(); player.stop(); mp.stop(); useMP = false; onState?(MusicState()) }

    func play() async { if useMP { mp.play() } else { try? await player.play() }; publish() }
    func pause() async { if useMP { mp.pause() } else { player.pause() }; publish() }
    func next() async { if useMP { mp.skipToNextItem() } else { try? await player.skipToNextEntry() }; publish() }
    func previous() async { if useMP { mp.skipToPreviousItem() } else { try? await player.skipToPreviousEntry() }; publish() }
    func setShuffle(_ on: Bool) async { PlayModes.shuffle = on; applyModes(); publish() }
    func setRepeat(_ mode: RepeatMode) async { PlayModes.repeatMode = mode; applyModes(); publish() }
    /// Shuffle and repeat as last chosen in Lunara. A new queue, or a new launch, starts without them: put back each time.
    private func applyModes() {
        let on = PlayModes.shuffle, mode = PlayModes.repeatMode
        if useMP {
            mp.shuffleMode = on ? .songs : .off
            mp.repeatMode = mode == .all ? .all : (mode == .one ? .one : .none)
        } else {
            player.state.shuffleMode = on ? .songs : .off
            player.state.repeatMode = mode == .all ? .all : (mode == .one ? .one : MusicKit.MusicPlayer.RepeatMode.none)
        }
    }
    func seek(to t: TimeInterval) async { if useMP { mp.currentPlaybackTime = t } else { player.playbackTime = t }; publish() }

    /// Every library playlist and album (no cap; needs an Apple Music library, empty without one).
    func library() async throws -> [AMItem] {
        let pRes = try await MusicLibraryRequest<Playlist>().response()
        let aRes = try await MusicLibraryRequest<Album>().response()
        var out: [AMItem] = []
        for p in pRes.items {
            libraryIDs.insert(p.id.rawValue)
            playlistCache[p.id.rawValue] = p
            out.append(AMItem(id: p.id.rawValue, name: p.name, subtitle: String(localized: "Playlist"),
                              imageURL: p.artwork?.url(width: 600, height: 600), isAlbum: false, artwork: p.artwork))
        }
        for a in aRes.items {
            libraryIDs.insert(a.id.rawValue)
            albumCache[a.id.rawValue] = a
            out.append(AMItem(id: a.id.rawValue, name: a.title, subtitle: a.artistName,
                              imageURL: a.artwork?.url(width: 600, height: 600), isAlbum: true, artwork: a.artwork))
        }
        return out
    }

    func tracks(of item: AMItem) async throws -> [SongItem] {
        var list: [MusicKit.Track] = []
        if item.isAlbum, let a = albumCache[item.id] { list = Array(try await a.with([.tracks]).tracks ?? []) }
        else if let p = playlistCache[item.id] { list = Array(try await p.with([.tracks]).tracks ?? []) }
        current = list
        if libraryIDs.contains(item.id) { libraryIDs.formUnion(list.map { $0.id.rawValue }) }
        return list.map { SongItem(id: $0.id.rawValue, title: $0.title, artist: $0.artistName,
                                   imageURL: $0.artwork?.url(width: 200, height: 200), artwork: $0.artwork) }
    }

    private func itunesSearch(_ q: String) async throws -> [SongItem] {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [.init(name: "term", value: q), .init(name: "media", value: "music"),
                        .init(name: "entity", value: "song"), .init(name: "limit", value: "50")]
        let (data, _) = try await URLSession.shared.data(from: c.url!)
        struct R: Decodable { var results: [I] }
        struct I: Decodable {
            var trackId: Int?; var trackName: String?; var artistName: String?
            var collectionName: String?; var artworkUrl100: String?; var trackTimeMillis: Int?
        }
        let items = try JSONDecoder().decode(R.self, from: data).results
        var out: [SongItem] = []
        for i in items {
            guard let id = i.trackId, let t = i.trackName else { continue }
            let key = String(id)
            let art = i.artworkUrl100.flatMap { URL(string: $0.replacingOccurrences(of: "100x100", with: "1200x1200")) }
            itunes[key] = (t, i.artistName ?? "", i.collectionName ?? "", art, Double(i.trackTimeMillis ?? 0) / 1000)
            out.append(SongItem(id: key, title: t, artist: i.artistName ?? "",
                                imageURL: i.artworkUrl100.flatMap { URL(string: $0) }))
        }
        return out
    }

    /// Plays one song: inside its open album/playlist (fromList) or alone from search results.
    func play(songID: String, fromList: Bool) async -> String? {
        if await offerIfNeeded(songID) { return Self.offered }
        do {
            if fromList, let t = current.first(where: { $0.id.rawValue == songID }) {
                useMP = false; mp.stop()
                player.queue = ApplicationMusicPlayer.Queue(for: current, startingAt: t)
            } else if let s = songCache[songID] {
                useMP = false; mp.stop()
                player.queue = ApplicationMusicPlayer.Queue(for: [s])
            } else if itunes[songID] != nil {
                player.stop(); useMP = true
                await Self.askMediaAccess()
                mp.setQueue(with: [songID])
                applyModes()
                mp.play()
                publish()
                return nil
            } else { return String(localized: "That song is no longer available. Go back and reopen it.") }
            applyModes()
            try await player.play()
            publish()
            return nil
        } catch {
            return Self.playError
        }
    }

    /// Starts playback of a library item or catalog playlist. Returns an error message, or nil on success.
    func play(_ item: AMItem) async -> String? {
        if await offerIfNeeded(item.id) { return Self.offered }
        do {
            useMP = false; mp.stop()
            if item.isAlbum, let a = albumCache[item.id] { player.queue = ApplicationMusicPlayer.Queue(for: [a]) }
            else if let p = playlistCache[item.id] { player.queue = ApplicationMusicPlayer.Queue(for: [p]) }
            else { return String(localized: "That item is no longer available. Reopen the library.") }
            applyModes()
            try await player.play()
            publish()
            return nil
        } catch {
            return Self.playError
        }
    }

    /// Plays what the watch asked for, from the ID alone: the caches are empty after a background launch.
    func playRemote(id: String, kind: WatchItemKind) async -> String? {
        let gone = String(localized: "Couldn't find that in Apple Music.")
        switch kind {
        case .song:
            guard let found = try? await song(id) else { return gone }
            songCache[id] = found
            return await play(songID: id, fromList: false)
        case .album:
            if albumCache[id] == nil {
                var mine = MusicLibraryRequest<Album>()
                mine.filter(matching: \.id, equalTo: MusicItemID(id))
                if let a = try? await mine.response().items.first {
                    albumCache[id] = a
                    libraryIDs.insert(id)
                } else {
                    let r = MusicCatalogResourceRequest<Album>(matching: \.id, equalTo: MusicItemID(id))
                    albumCache[id] = try? await r.response().items.first
                }
            }
            guard albumCache[id] != nil else { return gone }
        case .playlist:
            if playlistCache[id] == nil {
                var mine = MusicLibraryRequest<Playlist>()
                mine.filter(matching: \.id, equalTo: MusicItemID(id))
                if let p = try? await mine.response().items.first {
                    playlistCache[id] = p
                    libraryIDs.insert(id)
                } else {
                    let r = MusicCatalogResourceRequest<Playlist>(matching: \.id, equalTo: MusicItemID(id))
                    playlistCache[id] = try? await r.response().items.first
                }
            }
            guard playlistCache[id] != nil else { return gone }
        }
        return await play(AMItem(id: id, name: "", subtitle: "", imageURL: nil, isAlbum: kind == .album))
    }

    // MARK: subscription
    /// Shows Apple's offer when a catalogue item is asked for and the account could subscribe but hasn't.
    private func offerIfNeeded(_ id: String) async -> Bool {
        guard !libraryIDs.contains(id), TrackActions.isStoreID(id) || id.hasPrefix("pl.") else { return false }
        if subscription?.canPlayCatalogContent != true { subscription = try? await MusicSubscription.current }
        guard let s = subscription, !s.canPlayCatalogContent, s.canBecomeSubscriber else { return false }
        SubscriptionOffer.shared.present(id)
        return true
    }

    // MARK: recently played and recommendations (empty on failure: the row is then hidden)
    func recentlyPlayed() async -> [AMItem] {
        guard let res = try? await MusicRecentlyPlayedContainerRequest().response() else { return [] }
        var out: [AMItem] = []
        var seen = Set<String>()
        for item in res.items {
            let row: AMItem
            switch item {
            case .album(let a): row = albumItem(a)
            case .playlist(let p): row = playlistItem(p)
            default: continue
            }
            if seen.insert(row.id).inserted { out.append(row) }
        }
        return out
    }

    func recommendations() async -> [AMItem] {
        guard let res = try? await MusicPersonalRecommendationsRequest().response() else { return [] }
        var out: [AMItem] = []
        var seen = Set<String>()
        for r in res.recommendations {
            let albums: [AMItem] = r.albums.map { albumItem($0) }
            let lists: [AMItem] = r.playlists.map { playlistItem($0) }
            for row in albums + lists where seen.insert(row.id).inserted { out.append(row) }
            if out.count >= 30 { break }
        }
        return Array(out.prefix(30))
    }

    /// The song's page in Apple Music: shared with the record's picture and, in the App Store build, where its lyrics are.
    /// A library song may have no address of its own:
    /// the catalogue is then searched, and the last resort is Apple Music's own search page.
    func appleMusicURL(for t: Track) async -> URL? {
        if let u = (try? await song(t.id))?.url { return u }
        var r = MusicCatalogSearchRequest(term: "\(t.title) \(t.artist)", types: [Song.self])
        r.limit = 10
        if let hits = try? await r.response().songs {
            let hit = hits.first {
                $0.title.caseInsensitiveCompare(t.title) == .orderedSame && $0.artistName.caseInsensitiveCompare(t.artist) == .orderedSame
            }
            if let u = hit?.url { return u }
        }
        var c = URLComponents(string: "https://music.apple.com/search")!
        c.queryItems = [URLQueryItem(name: "term", value: "\(t.title) \(t.artist)")]
        return c.url
    }

    // MARK: adding to playlists
    func myPlaylists() async throws -> [Playlist] {
        let res = try await MusicLibraryRequest<Playlist>().response()
        return Array(res.items)
    }

    private func song(_ id: String) async throws -> Song? {
        if let s = songCache[id] { return s }
        if case .song(let s)? = player.queue.currentEntry?.item, s.id.rawValue == id { return s }
        if TrackActions.isStoreID(id) {
            let r = MusicCatalogResourceRequest<Song>(matching: \.id, equalTo: MusicItemID(id))
            if let s = try? await r.response().items.first { return s }
        }
        var mine = MusicLibraryRequest<Song>()
        mine.filter(matching: \.id, equalTo: MusicItemID(id))
        return try await mine.response().items.first
    }

    /// Returns an error message, or nil on success.
    func add(songID: String, to playlist: Playlist) async -> String? {
        guard let s = try? await song(songID) else { return String(localized: "Couldn't find this song in Apple Music.") }
        do {
            _ = try await MusicLibrary.shared.add(s, to: playlist)
            return nil
        } catch is URLError {
            return String(localized: "Couldn't add that song. Check your connection.")
        } catch {
            return String(localized: "Apple Music doesn't allow adding to this playlist.")
        }
    }

    /// Creates a playlist that starts with the song. Returns an error message, or nil on success.
    func createPlaylist(named name: String, songID: String) async -> String? {
        guard let s = try? await song(songID) else { return String(localized: "Couldn't find this song in Apple Music.") }
        do {
            _ = try await MusicLibrary.shared.createPlaylist(name: name, description: nil, authorDisplayName: nil, items: [s])
            return nil
        } catch {
            return String(localized: "Couldn't create the playlist.")
        }
    }

    // MARK: MusicKit objects to app rows (each one is remembered so it can be opened or played)
    private func songItem(_ s: Song) -> SongItem {
        songCache[s.id.rawValue] = s
        return SongItem(id: s.id.rawValue, title: s.title, artist: s.artistName,
                        imageURL: s.artwork?.url(width: 200, height: 200))
    }
    private func catalogAlbum(_ a: Album) -> CatalogAlbum {
        albumCache[a.id.rawValue] = a
        let year = a.releaseDate.map { String(Calendar(identifier: .gregorian).component(.year, from: $0)) } ?? ""
        return CatalogAlbum(id: a.id.rawValue, title: a.title, artist: a.artistName, year: year,
                            imageURL: a.artwork?.url(width: 400, height: 400))
    }
    private func artistRow(_ a: Artist) -> AMArtist {
        artistCache[a.id.rawValue] = a
        return AMArtist(id: a.id.rawValue, name: a.name)
    }
    private func albumItem(_ a: Album) -> AMItem {
        albumCache[a.id.rawValue] = a
        return AMItem(id: a.id.rawValue, name: a.title, subtitle: a.artistName,
                      imageURL: a.artwork?.url(width: 600, height: 600), isAlbum: true, artwork: a.artwork)
    }
    private func playlistItem(_ p: Playlist) -> AMItem {
        playlistCache[p.id.rawValue] = p
        let by = p.curatorName.map { String(localized: "Playlist, \($0)") } ?? String(localized: "Playlist")
        return AMItem(id: p.id.rawValue, name: p.name, subtitle: by,
                      imageURL: p.artwork?.url(width: 600, height: 600), isAlbum: false, artwork: p.artwork)
    }

    // MARK: catalog search and charts
    /// Songs, albums, artists and playlists for one query. The iTunes fallback has no playlists.
    func searchAll(_ q: String) async throws -> AMSearch {
        do {
            var r = MusicCatalogSearchRequest(term: q, types: [Song.self, Album.self, Artist.self, Playlist.self])
            r.limit = 25
            let res = try await r.response()
            var out = AMSearch()
            out.songs = res.songs.map { songItem($0) }
            out.albums = res.albums.map { catalogAlbum($0) }
            out.artists = res.artists.map { artistRow($0) }
            out.playlists = res.playlists.map { playlistItem($0) }
            return out
        } catch {
            if Task.isCancelled { throw error }
            return try await itunesSearchAll(q)
        }
    }

    private func itunesSearchAll(_ q: String) async throws -> AMSearch {
        async let alb = try? itunesGet("search", ["term": q, "media": "music", "entity": "album", "limit": "25"])
        async let art = try? itunesGet("search", ["term": q, "media": "music", "entity": "musicArtist", "limit": "8"])
        var out = AMSearch()
        out.songs = try await itunesSearch(q)
        out.albums = (await alb ?? []).compactMap { Self.album($0) }
        var seen = Set<Int>()
        out.artists = (await art ?? []).compactMap { r in
            guard let id = r.artistId, let n = r.artistName, seen.insert(id).inserted else { return nil }
            return AMArtist(id: String(id), name: n)
        }
        return out
    }

    /// Most played albums, songs and playlists in the user's storefront. The fallback only has albums.
    func topCharts() async throws -> AMCharts {
        do {
            var r = MusicCatalogChartsRequest(kinds: [.mostPlayed], types: [Album.self, Song.self, Playlist.self])
            r.limit = 25
            let res = try await r.response()
            var out = AMCharts()
            out.albums = res.albumCharts.flatMap { $0.items }.map { catalogAlbum($0) }
            out.songs = res.songCharts.flatMap { $0.items }.map { songItem($0) }
            out.playlists = res.playlistCharts.flatMap { $0.items }.map { playlistItem($0) }
            return out
        } catch {
            return AMCharts(albums: await rssTopAlbums())
        }
    }

    /// Apple's public RSS feed of top albums; falls back to the US store.
    private func rssTopAlbums() async -> [CatalogAlbum] {
        let region = (Locale.current.region?.identifier ?? "US").lowercased()
        for cc in [region, "us"] {
            guard let u = URL(string: "https://itunes.apple.com/\(cc)/rss/topalbums/limit=50/json"),
                  let (d, _) = try? await URLSession.shared.data(from: u),
                  let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let entries = (j["feed"] as? [String: Any])?["entry"] as? [[String: Any]], !entries.isEmpty else { continue }
            func label(_ e: [String: Any], _ k: String) -> String? { (e[k] as? [String: Any])?["label"] as? String }
            return entries.compactMap { e in
                guard let id = ((e["id"] as? [String: Any])?["attributes"] as? [String: Any])?["im:id"] as? String,
                      let name = label(e, "im:name") else { return nil }
                let img = ((e["im:image"] as? [[String: Any]])?.last?["label"] as? String)
                    .flatMap { URL(string: $0.replacingOccurrences(of: "170x170bb", with: "400x400bb")) }
                return CatalogAlbum(id: id, title: name, artist: label(e, "im:artist") ?? "",
                                    year: String((label(e, "im:releaseDate") ?? "").prefix(4)), imageURL: img)
            }
        }
        return []
    }

    // MARK: artist / album browsing (tap the artist or title on the player)
    private struct ITResult: Decodable {
        var wrapperType: String?; var artistId: Int?; var collectionId: Int?; var collectionName: String?
        var artistName: String?; var artworkUrl100: String?; var releaseDate: String?
        var trackId: Int?; var trackName: String?; var trackTimeMillis: Int?; var trackNumber: Int?
    }
    private func itunesGet(_ path: String, _ q: [String: String]) async throws -> [ITResult] {
        var c = URLComponents(string: "https://itunes.apple.com/\(path)")!
        c.queryItems = q.map { .init(name: $0.key, value: $0.value) }
        let (data, _) = try await URLSession.shared.data(from: c.url!)
        struct R: Decodable { var results: [ITResult] }
        return try JSONDecoder().decode(R.self, from: data).results
    }
    private static func album(_ r: ITResult) -> CatalogAlbum? {
        guard let id = r.collectionId, let t = r.collectionName else { return nil }
        let art = r.artworkUrl100.flatMap { URL(string: $0.replacingOccurrences(of: "100x100", with: "400x400")) }
        return CatalogAlbum(id: String(id), title: t, artist: r.artistName ?? "", year: String((r.releaseDate ?? "").prefix(4)), imageURL: art)
    }
    func artistAlbums(name: String, id: String?) async throws -> [CatalogAlbum] {
        let first = name.components(separatedBy: CharacterSet(charactersIn: ",&")).first?.trimmingCharacters(in: .whitespaces) ?? name
        do { return try await kitArtistAlbums(name: first, id: id) }
        catch { return try await itunesArtistAlbums(name: first, id: id) }
    }

    private func kitArtist(name: String, id: String?) async throws -> Artist? {
        if let id {
            if let a = artistCache[id] { return a }
            let r = MusicCatalogResourceRequest<Artist>(matching: \.id, equalTo: MusicItemID(id))
            return try await r.response().items.first
        }
        var r = MusicCatalogSearchRequest(term: name, types: [Artist.self])
        r.limit = 5
        let hits = try await r.response().artists
        return hits.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) ?? hits.first
    }

    /// The whole discography, newest first, one entry per title.
    private func kitArtistAlbums(name: String, id: String?) async throws -> [CatalogAlbum] {
        guard let artist = try await kitArtist(name: name, id: id) else { return [] }
        let full = try await artist.with([.albums, .fullAlbums, .singles])
        var all: [Album] = []
        for part in [full.fullAlbums, full.albums, full.singles] { all += await allBatches(part) }
        let newest = all.sorted { ($0.releaseDate ?? .distantPast) > ($1.releaseDate ?? .distantPast) }
        var seen = Set<String>()
        return newest.filter { seen.insert($0.title.lowercased()).inserted }.map { catalogAlbum($0) }
    }

    /// Follows the pages of a relationship, up to about 200 items.
    private func allBatches(_ first: MusicItemCollection<Album>?) async -> [Album] {
        guard var batch = first else { return [] }
        var out = Array(batch)
        while out.count < 200, batch.hasNextBatch {
            guard let more = try? await batch.nextBatch() else { break }
            out += Array(more)
            batch = more
        }
        return out
    }

    private func itunesArtistAlbums(name: String, id: String?) async throws -> [CatalogAlbum] {
        var known = id.flatMap { Int($0) }
        if known == nil {
            known = try await itunesGet("search", ["term": name, "media": "music", "entity": "musicArtist", "limit": "1"]).first?.artistId
        }
        guard let aid = known else { return [] }
        let res = try await itunesGet("lookup", ["id": String(aid), "entity": "album", "limit": "200"])
        var seen = Set<String>()
        return res.filter { $0.wrapperType == "collection" }.compactMap { Self.album($0) }
            .filter { seen.insert($0.title.lowercased()).inserted }
            .sorted { $0.year > $1.year }
    }

    /// The album of the playing song when it is a catalog song, else the best search match.
    func findAlbum(title: String, artist: String, songID: String?) async throws -> CatalogAlbum? {
        if let songID, TrackActions.isStoreID(songID), let hit = try? await albumOfSong(songID, title: title) { return hit }
        do {
            var r = MusicCatalogSearchRequest(term: "\(title) \(artist)", types: [Album.self])
            r.limit = 10
            let res = try await r.response().albums
            let hit = res.first(where: { $0.title.lowercased() == title.lowercased() }) ?? res.first
            return hit.map { catalogAlbum($0) }
        } catch {
            let res = try await itunesGet("search", ["term": "\(title) \(artist)", "media": "music", "entity": "album", "limit": "10"])
            let hit = res.first { ($0.collectionName ?? "").lowercased() == title.lowercased() } ?? res.first
            return hit.flatMap { Self.album($0) }
        }
    }

    private func albumOfSong(_ id: String, title: String) async throws -> CatalogAlbum? {
        var song = songCache[id]
        if song == nil {
            let r = MusicCatalogResourceRequest<Song>(matching: \.id, equalTo: MusicItemID(id))
            song = try await r.response().items.first
        }
        guard let song else { return nil }
        let found = try await song.with([.albums]).albums
        guard let list = found else { return nil }
        let hit = list.first(where: { $0.title.lowercased() == title.lowercased() }) ?? list.first
        return hit.map { catalogAlbum($0) }
    }

    /// One album by catalogue ID (widget taps). The ID may come from another store than the account's.
    func album(id: String) async throws -> CatalogAlbum? {
        let r = MusicCatalogResourceRequest<Album>(matching: \.id, equalTo: MusicItemID(id))
        if let a = try? await r.response().items.first { return catalogAlbum(a) }
        var failure: Error?
        for country in AlbumSuggestions.storeCountries {
            do {
                let res = try await itunesGet("lookup", ["id": id, "country": country])
                guard let found = res.first.flatMap({ Self.album($0) }) else { continue }
                return await sameAlbum(as: found) ?? found
            } catch { failure = error }
        }
        if let failure { throw failure }
        return nil
    }

    /// The account's own copy of an album found in another store, matched on title and artist.
    private func sameAlbum(as a: CatalogAlbum) async -> CatalogAlbum? {
        var r = MusicCatalogSearchRequest(term: "\(a.title) \(a.artist)", types: [Album.self])
        r.limit = 10
        guard let res = try? await r.response().albums else { return nil }
        let hit = res.first {
            $0.title.caseInsensitiveCompare(a.title) == .orderedSame && $0.artistName.caseInsensitiveCompare(a.artist) == .orderedSame
        }
        return hit.map { catalogAlbum($0) }
    }

    func albumTracks(_ a: CatalogAlbum) async throws -> [SongItem] {
        do { return try await kitAlbumTracks(a) }
        catch { return try await itunesAlbumTracks(a) }
    }

    private func kitAlbumTracks(_ a: CatalogAlbum) async throws -> [SongItem] {
        var album = albumCache[a.id]
        if album == nil {
            let r = MusicCatalogResourceRequest<Album>(matching: \.id, equalTo: MusicItemID(a.id))
            album = try await r.response().items.first
        }
        guard let album else { throw MusicError.unavailable }
        let list = Array(try await album.with([.tracks]).tracks ?? [])
        for t in list { trackCache[t.id.rawValue] = t }
        return list.map { SongItem(id: $0.id.rawValue, title: $0.title, artist: $0.artistName, imageURL: a.imageURL) }
    }

    private func itunesAlbumTracks(_ a: CatalogAlbum) async throws -> [SongItem] {
        var res: [ITResult] = []
        for country in AlbumSuggestions.storeCountries {
            res = try await itunesGet("lookup", ["id": a.id, "entity": "song", "limit": "200", "country": country])
            if res.contains(where: { $0.wrapperType == "track" }) { break }
        }
        return res.filter { $0.wrapperType == "track" }.sorted { ($0.trackNumber ?? 0) < ($1.trackNumber ?? 0) }.compactMap { r in
            guard let id = r.trackId, let t = r.trackName else { return nil }
            let key = String(id)
            itunes[key] = (t, r.artistName ?? "", a.title, a.imageURL, Double(r.trackTimeMillis ?? 0) / 1000)
            return SongItem(id: key, title: t, artist: r.artistName ?? "", imageURL: a.imageURL)
        }
    }
    /// Plays the album's songs in order, starting at `start` when given.
    func play(album songs: [SongItem], start: SongItem?) async -> String? {
        guard !songs.isEmpty else { return String(localized: "No songs to play.") }
        if await offerIfNeeded(start?.id ?? songs[0].id) { return Self.offered }
        let list = songs.compactMap { trackCache[$0.id] }
        if list.count == songs.count {
            do {
                useMP = false; mp.stop()
                let first = list.first(where: { $0.id.rawValue == start?.id })
                player.queue = ApplicationMusicPlayer.Queue(for: list, startingAt: first)
                applyModes()
                try await player.play()
                publish()
                return nil
            } catch { return Self.playError }
        }
        player.stop(); useMP = true
        await Self.askMediaAccess()
        let d = MPMusicPlayerStoreQueueDescriptor(storeIDs: songs.map(\.id))
        if let start { d.startItemID = start.id }
        mp.setQueue(with: d)
        applyModes()
        mp.play()
        publish()
        return nil
    }

    private nonisolated static func askMediaAccess() async {
        guard MPMediaLibrary.authorizationStatus() == .notDetermined else { return }
        _ = await withCheckedContinuation { c in MPMediaLibrary.requestAuthorization { c.resume(returning: $0) } }
    }

    private func startPolling() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.publish() }
        }
    }

    private func publish() {
        var st = MusicState(provider: .appleMusic)
        if useMP {
            st.isPlaying = mp.playbackState == .playing
            st.shuffle = mp.shuffleMode != .off && mp.shuffleMode != .default
            switch mp.repeatMode { case .all: st.repeatMode = .all; case .one: st.repeatMode = .one; default: st.repeatMode = .off }
            st.progress = mp.currentPlaybackTime
            if let it = mp.nowPlayingItem {
                let key = it.playbackStoreID
                let m = itunes[key]
                st.track = Track(id: key, title: m?.title ?? (it.title ?? ""), artist: m?.artist ?? (it.artist ?? ""),
                                 album: m?.album ?? (it.albumTitle ?? ""),
                                 artworkURL: m?.art ?? songCache[key]?.artwork?.url(width: 1200, height: 1200),
                                 duration: it.playbackDuration > 0 ? it.playbackDuration : (m?.dur ?? 0))
            }
            onState?(st)
            return
        }
        st.isPlaying = player.state.playbackStatus == .playing
        st.shuffle = player.state.shuffleMode == .songs
        switch player.state.repeatMode { case .all?: st.repeatMode = .all; case .one?: st.repeatMode = .one; default: st.repeatMode = .off }
        st.progress = player.playbackTime
        if let entry = player.queue.currentEntry {
            if case .song(let song)? = entry.item {
                st.track = Track(id: song.id.rawValue, title: song.title, artist: song.artistName,
                                 album: song.albumTitle ?? "",
                                 artworkURL: song.artwork?.url(width: 1200, height: 1200),
                                 duration: song.duration ?? 0)
            } else {
                // Entry not resolved to a song yet: show what the queue knows so the record is not blank.
                st.track = Track(id: entry.id, title: entry.title, artist: entry.subtitle ?? "", album: "",
                                 artworkURL: entry.artwork?.url(width: 1200, height: 1200), duration: 0)
            }
        }
        onState?(st)
    }
}
