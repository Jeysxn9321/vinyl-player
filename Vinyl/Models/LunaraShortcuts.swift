import AppIntents
import Foundation

/// Siri and Shortcuts. The intents run in the app, in the background: nothing is opened.
@MainActor enum SiriPlayer {
    private static let connect = String(localized: "Open Lunara once to connect Apple Music.")

    /// The provider, reconnected silently after a cold launch.
    private static func appleMusic() async -> AppleMusicProvider? {
        let model = PlayerModel.shared
        await model.restore(background: true)
        guard let am = model.appleMusic else { return nil }
        for _ in 0..<10 where model.state.provider == nil { try? await Task.sleep(nanoseconds: 100_000_000) }
        return am
    }

    private static func sentence(_ error: String) -> String {
        error == AppleMusicProvider.offered ? String(localized: "Open Lunara on your iPhone.") : error
    }

    /// The queue as it was; after a cold launch left it empty, the last song heard, inside its album when known.
    static func resume() async -> String {
        guard let am = await appleMusic() else { return connect }
        let done = String(localized: "Resuming the record.")
        if am.hasQueue {
            await am.play()
            if am.isPlaying { return done }
        }
        let last = ListeningHistory.shared.plays.last
        guard let id = WidgetSnapshot.load()?.trackID ?? last?.songID else {
            return String(localized: "There is no record to resume yet.")
        }
        if let last, last.songID == id, !last.album.isEmpty,
           let album = try? await am.findAlbum(title: last.album, artist: last.artist, songID: id),
           let songs = try? await am.albumTracks(album), let start = songs.first(where: { $0.id == id }) {
            if let e = await am.play(album: songs, start: start) { return sentence(e) }
            return done
        }
        if let e = await am.playRemote(id: id, kind: .song) { return sentence(e) }
        return done
    }

    static func pause() async -> String {
        await PlayerModel.shared.restore(background: true)
        guard let p = PlayerModel.shared.provider else { return connect }
        await p.pause()
        return String(localized: "Paused.")
    }

    static func next() async -> String {
        await PlayerModel.shared.restore(background: true)
        guard let p = PlayerModel.shared.provider else { return connect }
        if let am = p as? AppleMusicProvider, !am.hasQueue { return String(localized: "Nothing is playing.") }
        await p.next()
        return String(localized: "Next song.")
    }

    static func play(album id: String) async -> String {
        guard let am = await appleMusic() else { return connect }
        if let e = await am.playRemote(id: id, kind: .album) { return sentence(e) }
        return String(localized: "Playing the album.")
    }
}

struct PlayRecordIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Resume the record"

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = await SiriPlayer.resume()
        return .result(dialog: IntentDialog("\(answer)"))
    }
}

struct PauseRecordIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Pause the record"

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = await SiriPlayer.pause()
        return .result(dialog: IntentDialog("\(answer)"))
    }
}

struct NextSongIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Next song"

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = await SiriPlayer.next()
        return .result(dialog: IntentDialog("\(answer)"))
    }
}

struct PlayAlbumIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Play an album"
    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$album)") }

    @Parameter(title: "Album") var album: SiriAlbumEntity

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = await SiriPlayer.play(album: album.id)
        return .result(dialog: IntentDialog("\(answer)"))
    }
}

/// An album Siri can be asked for, by its Apple Music ID.
struct SiriAlbumEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Album"
    static var defaultQuery = SiriAlbumQuery()
    var id: String
    var title: String
    var artist: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)", subtitle: "\(artist)") }

    init(_ a: SuggestedAlbum) {
        id = a.id
        title = a.title
        artist = a.artist
    }
}

struct SiriAlbumQuery: EntityStringQuery {
    /// The widget's shelf first, then recently played, the library and the top albums.
    private func known() -> [SuggestedAlbum] { CatalogSearch.unique(AlbumSuggestions.load()?.all ?? []) }

    func entities(for identifiers: [String]) async throws -> [SiriAlbumEntity] {
        var all = known() + PickedAlbums.load()
        let missing = identifiers.filter { id in !all.contains { $0.id == id } }
        if !missing.isEmpty, let access = CatalogAccess.load() { all += await CatalogSearch.albums(ids: missing, access) }
        return identifiers.compactMap { id in all.first { $0.id == id }.map { SiriAlbumEntity($0) } }
    }

    func entities(matching string: String) async throws -> [SiriAlbumEntity] {
        let words = string.trimmingCharacters(in: .whitespacesAndNewlines)
        var found = CatalogSearch.matching(words, in: AlbumSuggestions.load()?.mine ?? [])
        if words.count >= 2, let access = CatalogAccess.load() { found += await CatalogSearch.albums(words, access) ?? [] }
        return CatalogSearch.unique(found).prefix(20).map { SiriAlbumEntity($0) }
    }

    func suggestedEntities() async throws -> [SiriAlbumEntity] {
        known().prefix(50).map { SiriAlbumEntity($0) }
    }
}

struct LunaraShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PlayRecordIntent(),
                    phrases: ["Play my record in \(.applicationName)", "Resume the record in \(.applicationName)"],
                    shortTitle: "Resume the record", systemImageName: "play.circle")
        AppShortcut(intent: PauseRecordIntent(),
                    phrases: ["Pause \(.applicationName)", "Pause the record in \(.applicationName)"],
                    shortTitle: "Pause the record", systemImageName: "pause.circle")
        AppShortcut(intent: NextSongIntent(),
                    phrases: ["Next song in \(.applicationName)"],
                    shortTitle: "Next song", systemImageName: "forward.circle")
        AppShortcut(intent: PlayAlbumIntent(),
                    phrases: ["Play \(\.$album) in \(.applicationName)", "Play an album in \(.applicationName)"],
                    shortTitle: "Play an album", systemImageName: "opticaldisc")
    }

    /// Tells Siri the album names it can now hear.
    static func albumsChanged() { updateAppShortcutParameters() }
}
