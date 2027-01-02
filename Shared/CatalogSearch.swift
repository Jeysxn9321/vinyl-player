import Foundation

/// What the widget needs to ask Apple Music's own catalogue. MusicKit gives the app this key; the widget extension cannot get
/// one, so the app leaves it in the App Group. It only reads the public catalogue: it says nothing about the person's account.
struct CatalogAccess: Codable, Equatable {
    var token: String
    var country: String      // the account's store, "ca"

    static let file = "catalog.json"
    static func load() -> CatalogAccess? {
        guard let d = SharedStore.read(file), let a = try? JSONDecoder().decode(CatalogAccess.self, from: d), !expired(a.token) else { return nil }
        return a
    }
    static func save(_ a: CatalogAccess?) { SharedStore.write(a.flatMap { try? JSONEncoder().encode($0) }, file) }

    /// The key carries its own end date (a JWT's "exp"). `margin`: how long it must still be good for.
    static func expired(_ token: String, margin: TimeInterval = 60, now: Date = Date()) -> Bool {
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return true }
        var text = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text += "=" }
        guard let d = Data(base64Encoded: text), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let end = j["exp"] as? Double else { return true }
        return end < now.timeIntervalSince1970 + margin
    }
}

/// Albums of the whole Apple Music catalogue, for the widget's picker.
enum CatalogSearch {
    private static func get(_ path: String, _ items: [URLQueryItem], _ access: CatalogAccess) async -> Data? {
        var c = URLComponents(string: "https://api.music.apple.com/v1/catalog/" + access.country + "/" + path)
        c?.queryItems = items
        guard let u = c?.url else { return nil }
        var r = URLRequest(url: u, timeoutInterval: 8)
        r.setValue("Bearer " + access.token, forHTTPHeaderField: "Authorization")
        guard let (d, answer) = try? await URLSession.shared.data(for: r), (answer as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return d
    }

    /// The best hundred matches, then everything by the artist when the words are an artist's name. nil: no answer.
    static func albums(_ words: String, _ access: CatalogAccess) async -> [SuggestedAlbum]? {
        let pages = await withTaskGroup(of: (Int, Data?).self) { g -> [Data?] in
            for i in 0..<4 {
                g.addTask {
                    (i, await get("search", [.init(name: "term", value: words), .init(name: "types", value: i == 0 ? "albums,artists" : "albums"),
                                             .init(name: "limit", value: "25"), .init(name: "offset", value: String(i * 25))], access))
                }
            }
            var all: [Data?] = Array(repeating: nil, count: 4)
            for await (i, d) in g { all[i] = d }
            return all
        }
        guard let first = pages[0] else { return nil }
        var found = pages.compactMap { $0 }.flatMap { CatalogSearch.found(in: $0) }
        if let artist = CatalogSearch.artist(in: first, named: words) {
            for offset in [0, 100] {
                guard let d = await get("artists/" + artist + "/albums", [.init(name: "limit", value: "100"), .init(name: "offset", value: String(offset))], access) else { break }
                let more = list(d)
                found += more
                if more.count < 100 { break }
            }
        }
        return unique(found)
    }

    static func albums(ids: [String], _ access: CatalogAccess) async -> [SuggestedAlbum] {
        guard let d = await get("albums", [.init(name: "ids", value: ids.prefix(100).joined(separator: ","))], access) else { return [] }
        return list(d)
    }

    // MARK: reading the answers

    private struct Resource: Decodable { var id: String; var attributes: Attributes? }
    private struct Attributes: Decodable { var name: String?; var artistName: String?; var artwork: Art? }
    private struct Art: Decodable { var url: String? }
    private struct Group: Decodable { var data: [Resource]? }
    private struct Results: Decodable { var albums: Group?; var artists: Group? }
    private struct Search: Decodable { var results: Results? }

    private static func album(_ r: Resource) -> SuggestedAlbum? {
        guard let a = r.attributes, let name = a.name else { return nil }
        let art = (a.artwork?.url ?? "").replacingOccurrences(of: "{w}", with: "400").replacingOccurrences(of: "{h}", with: "400")
        return SuggestedAlbum(id: r.id, title: name, artist: a.artistName ?? "", art: art)
    }
    static func found(in d: Data) -> [SuggestedAlbum] {
        ((try? JSONDecoder().decode(Search.self, from: d))?.results?.albums?.data ?? []).compactMap { album($0) }
    }
    static func list(_ d: Data) -> [SuggestedAlbum] {
        ((try? JSONDecoder().decode(Group.self, from: d))?.data ?? []).compactMap { album($0) }
    }
    /// The artist whose name is exactly what was typed.
    static func artist(in d: Data, named words: String) -> String? {
        let all = (try? JSONDecoder().decode(Search.self, from: d))?.results?.artists?.data ?? []
        return all.first { plain($0.attributes?.name ?? "") == plain(words) }?.id
    }

    static func plain(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Each album once; only those a widget can open.
    static func unique(_ l: [SuggestedAlbum]) -> [SuggestedAlbum] {
        var seen = Set<String>()
        return l.filter { LunaraLink.album($0.id) != nil && seen.insert($0.id).inserted }
    }
    /// Those whose title or artist holds every word typed.
    static func matching(_ words: String, in l: [SuggestedAlbum]) -> [SuggestedAlbum] {
        let parts = plain(words).split(separator: " ")
        guard !parts.isEmpty else { return [] }
        return l.filter { a in
            let text = plain(a.title + " " + a.artist)
            return parts.allSatisfy { text.contains($0) }
        }
    }
}

/// The albums a widget shows, kept so that they stay when no answer comes.
enum PickedAlbums {
    static let file = "picked.json"
    static func load() -> [SuggestedAlbum] { SharedStore.read(file).flatMap { try? JSONDecoder().decode([SuggestedAlbum].self, from: $0) } ?? [] }
    static func remember(_ new: [SuggestedAlbum]) {
        let old = load(), all = Array(CatalogSearch.unique(new + old).prefix(200))
        if all != old, let d = try? JSONEncoder().encode(all) { SharedStore.write(d, file) }
    }
}
