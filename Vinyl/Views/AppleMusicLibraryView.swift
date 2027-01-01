import SwiftUI
import MusicKit

/// Apple Music library browser: tap a playlist/album to see its songs, search the catalog, browse the charts, play inside Lunara's own player.
/// `-demo` shows stub rows and never touches MusicKit (it does not work in the simulator).
struct AppleMusicLibraryView: View {
    @ObservedObject var m: PlayerModel
    @Environment(\.dismiss) private var dismiss
    @State private var items: [AMItem] = []
    @State private var query = UserDefaults.standard.string(forKey: "amquery") ?? ""   // `-amquery x` for CI shots
    @State private var selected: AMItem?
    @State private var results = AMSearch()
    @State private var charts = AMCharts()
    @State private var recent: [AMItem] = []
    @State private var forYou: [AMItem] = []
    @State private var album: CatalogAlbum?
    @State private var artist: AMArtist?
    @State private var searching = false
    @State private var loading = true
    @State private var message: String?
    @State private var searchError: String?
    private var demo: Bool { CommandLine.arguments.contains("-demo") }

    private var shown: [AMItem] { query.isEmpty ? items : items.filter { $0.name.localizedCaseInsensitiveContains(query) } }

    var body: some View {
        NavigationStack {
            List {
                if let message { Text(message).foregroundStyle(.orange) }
                if loading { ProgressView() }
                else if shown.isEmpty { Text(items.isEmpty ? String(localized: "Your Apple Music library is empty, or access failed.") : String(localized: "No match.")).foregroundStyle(.secondary) }
                if query.isEmpty {
                    if !recent.isEmpty { itemSection(String(localized: "Recently played"), recent) }
                    if !forYou.isEmpty { itemSection(String(localized: "For you"), forYou) }
                    if !charts.albums.isEmpty {
                        chartSection(String(localized: "Top albums")) {
                            ForEach(charts.albums) { a in
                                Button { album = a } label: { chartCard(a.title, a.artist, a.imageURL) }.buttonStyle(.plain)
                            }
                        }
                    }
                    if !charts.songs.isEmpty {
                        chartSection(String(localized: "Top songs")) {
                            ForEach(charts.songs) { s in
                                Button { Task { await playSong(s) } } label: { chartCard(s.title, s.artist, s.imageURL) }
                                    .buttonStyle(.plain).queueActions(m, s)
                            }
                        }
                    }
                    if !charts.playlists.isEmpty {
                        chartSection(String(localized: "Top playlists")) {
                            ForEach(charts.playlists) { p in
                                Button { selected = p } label: { chartCard(p.name, p.subtitle, p.imageURL) }.buttonStyle(.plain)
                            }
                        }
                    }
                } else {
                    if searching { ProgressView() }
                    else if let searchError { Text(searchError).font(.footnote).foregroundStyle(.orange) }
                    else if results.isEmpty { Text(query.count < 2 ? String(localized: "Keep typing to search Apple Music.") : String(localized: "Nothing found.")).foregroundStyle(.secondary) }
                    if !results.songs.isEmpty {
                        Section("Songs") {
                            ForEach(results.songs) { s in
                                Button { Task { await playSong(s) } } label: { SongRow(s: s) }.buttonStyle(.plain).queueActions(m, s)
                            }
                        }
                    }
                    if !results.albums.isEmpty {
                        Section("Albums") {
                            ForEach(results.albums) { a in
                                Button { album = a } label: {
                                    HStack(spacing: 12) {
                                        ArtThumb(url: a.imageURL, artwork: nil, size: 48)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(a.title).lineLimit(1)
                                            Text([a.artist, a.year].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    if !results.playlists.isEmpty {
                        Section("Playlists") {
                            ForEach(results.playlists) { p in
                                Button { selected = p } label: {
                                    HStack(spacing: 12) {
                                        ArtThumb(url: p.imageURL, artwork: p.artwork, size: 48)
                                        Text(p.name).lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                    if !results.artists.isEmpty {
                        Section("Artists") {
                            ForEach(results.artists) { a in
                                Button { artist = a } label: { Label(a.name, systemImage: "music.mic").foregroundStyle(.primary) }
                            }
                        }
                    }
                }
                ForEach(shown) { item in
                    Button { selected = item } label: {
                        HStack(spacing: 12) {
                            ArtThumb(url: item.imageURL, artwork: item.artwork, size: 48)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).lineLimit(1)
                                Text(item.isAlbum ? String(localized: "Album, \(item.subtitle)") : item.subtitle)
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Search library and Apple Music")
            .task(id: query) { await search() }
            .navigationDestination(item: $selected) { item in
                AMTracksView(m: m, item: item, onPlayed: { dismiss() })
            }
            .navigationDestination(item: $album) { a in AlbumTracksView(m: m, album: a, onPlayed: { dismiss() }) }
            .navigationDestination(item: $artist) { a in AMArtistView(m: m, artist: a, onPlayed: { dismiss() }) }
            .navigationTitle("Library")
            .toolbar { Button("Done") { dismiss() } }
            .task { await load() }
        }
        .subscriptionOffer()
        .preferredColorScheme(.dark)
    }

    private func chartSection<Cards: View>(_ title: String, @ViewBuilder cards: () -> Cards) -> some View {
        let row = cards()
        return Section(title) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) { row }
            }.listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        }
    }

    private func itemSection(_ title: String, _ list: [AMItem]) -> some View {
        chartSection(title) {
            ForEach(list) { i in
                Button { selected = i } label: { chartCard(i.name, i.subtitle, i.imageURL, i.artwork) }.buttonStyle(.plain)
            }
        }
    }

    private func chartCard(_ title: String, _ subtitle: String, _ url: URL?, _ artwork: Artwork? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ArtThumb(url: url, artwork: artwork, size: 110)
            Text(title).font(.caption.bold()).lineLimit(1)
            Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }.frame(width: 110, alignment: .leading)
    }

    func load() async {
        defer { loading = false }
        if demo {
            items = [AMItem(id: "1", name: "Favourites Mix", subtitle: "Playlist", imageURL: nil, isAlbum: false),
                     AMItem(id: "2", name: "Late Night Drive", subtitle: "Playlist", imageURL: nil, isAlbum: false),
                     AMItem(id: "3", name: "Debí Tirar Más Fotos", subtitle: "Bad Bunny", imageURL: nil, isAlbum: true),
                     AMItem(id: "4", name: "Random Access Memories", subtitle: "Daft Punk", imageURL: nil, isAlbum: true)]
            charts = AMCharts(albums: CatalogService.demoAlbums, songs: DemoSongs.all, playlists: Array(items.prefix(2)))
            if CommandLine.arguments.contains("-amtracks") { selected = items.first }
            return
        }
        Task { if let am = m.appleMusic, let c = try? await am.topCharts() { charts = c } }
        Task { if let am = m.appleMusic { recent = await am.recentlyPlayed() } }
        Task { if let am = m.appleMusic { forYou = await am.recommendations() } }
        Task { if let am = m.appleMusic { await SuggestionsWriter.refresh(am) } }
        do { items = try await m.appleMusic?.library() ?? [] }
        catch { message = String(localized: "Couldn't load your library.") }
    }

    func playSong(_ s: SongItem) async {
        if demo { dismiss(); return }
        if let e = await m.appleMusic?.play(songID: s.id, fromList: false) {
            if e != AppleMusicProvider.offered { message = e }
        } else { dismiss() }
    }

    func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { results = AMSearch(); return }
        try? await Task.sleep(nanoseconds: 350_000_000)
        guard !Task.isCancelled else { return }
        searching = true; defer { searching = false }
        if demo { results = AMSearch(songs: DemoSongs.all, albums: CatalogService.demoAlbums, artists: [AMArtist(id: "1", name: "Demo Artist")]); return }
        do { results = try await m.appleMusic?.searchAll(q) ?? AMSearch(); searchError = nil }
        catch {
            guard !Task.isCancelled else { return }
            results = AMSearch(); searchError = String(localized: "Search failed. Check your connection.")
        }
    }
}

/// One artist's albums, opened from search results.
struct AMArtistView: View {
    @ObservedObject var m: PlayerModel
    let artist: AMArtist
    var onPlayed: () -> Void
    @State private var albums: [CatalogAlbum] = []
    @State private var loading = true
    @State private var message: String?
    @State private var selected: CatalogAlbum?

    var body: some View {
        List {
            if let message { Text(message).foregroundStyle(.orange) }
            if loading { ProgressView() }
            else if albums.isEmpty, message == nil { Text("No albums found.").foregroundStyle(.secondary) }
            ForEach(albums) { a in
                Button { selected = a } label: {
                    HStack(spacing: 12) {
                        ArtThumb(url: a.imageURL, artwork: nil, size: 56)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.title).lineLimit(2)
                            if !a.year.isEmpty { Text(a.year).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }.buttonStyle(.plain)
            }
        }
        .navigationTitle(artist.name).navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $selected) { a in AlbumTracksView(m: m, album: a, onPlayed: onPlayed) }
        .task {
            defer { loading = false }
            if CommandLine.arguments.contains("-demo") { albums = CatalogService.demoAlbums; return }
            do { albums = try await m.appleMusic?.artistAlbums(name: artist.name, id: artist.id) ?? [] }
            catch { message = String(localized: "Couldn't load this artist. Check your connection.") }
        }
    }
}
