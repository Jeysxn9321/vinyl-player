import Foundation
import WidgetKit

/// One album offered by the widget's picker. `id` is an Apple Music catalogue ID.
struct SuggestedAlbum: Codable, Equatable, Sendable {
    var id: String
    var title: String
    var artist: String
    var art: String
}

/// What the collection widget's album picker opens with. The app writes it in the App Group (the widget has no MusicKit token).
struct AlbumSuggestions: Codable, Equatable {
    var recent: [SuggestedAlbum] = []
    var library: [SuggestedAlbum] = []
    var top: [SuggestedAlbum] = []
    /// Chosen on an album's page in the app. Optional: files written before this had none.
    var picks: [SuggestedAlbum]? = nil

    /// What belongs to the person: looked through first by a search.
    var mine: [SuggestedAlbum] { (picks ?? []) + recent + library }
    var all: [SuggestedAlbum] { mine + top }

    static let file = "suggestions.json"
    static let cap = 200

    var isEmpty: Bool { (picks ?? []).isEmpty && recent.isEmpty && library.isEmpty && top.isEmpty }

    /// Catalogue IDs only, each album in one section only, at most `cap` per section.
    func cleaned() -> AlbumSuggestions {
        var seen = Set<String>()
        func clean(_ list: [SuggestedAlbum]) -> [SuggestedAlbum] {
            var out: [SuggestedAlbum] = []
            for a in list where out.count < Self.cap {
                guard LunaraLink.album(a.id) != nil, seen.insert(a.id).inserted else { continue }
                out.append(a)
            }
            return out
        }
        let p = clean(picks ?? [])
        let r = clean(recent)
        let l = clean(library)
        let t = clean(top)
        return AlbumSuggestions(recent: r, library: l, top: t, picks: p.isEmpty ? nil : p)
    }

    static func decode(_ d: Data) -> AlbumSuggestions? { try? JSONDecoder().decode(AlbumSuggestions.self, from: d) }
    func encoded() -> Data? { try? JSONEncoder().encode(self) }
    static func load() -> AlbumSuggestions? { SharedStore.read(file).flatMap { decode($0) } }
    static func save(_ s: AlbumSuggestions?) { SharedStore.write(s.flatMap { $0.encoded() }, file) }

    static func isPicked(_ id: String) -> Bool { load()?.picks?.contains { $0.id == id } ?? false }
    /// Puts an album first in the widget's picker, or takes it out again.
    static func setPicked(_ a: SuggestedAlbum, _ on: Bool) {
        var s = load() ?? AlbumSuggestions()
        let others = (s.picks ?? []).filter { $0.id != a.id }
        s.picks = on ? [a] + others : others
        save(s)
        WidgetCenter.shared.reloadTimelines(ofKind: collectionKind)
    }
    /// The whole list, in the order the widget shows it.
    static func setShelf(_ albums: [SuggestedAlbum], alone: Bool = false) {
        var s = alone ? AlbumSuggestions() : (load() ?? AlbumSuggestions())
        s.picks = albums.isEmpty ? nil : albums
        save(s.isEmpty ? nil : s)
        WidgetCenter.shared.reloadTimelines(ofKind: collectionKind)
    }
    static let collectionKind = "LunaraCollection"

    /// The device's store first, then the US one.
    static var storeCountries: [String] {
        let region = Locale.current.region?.identifier ?? "US"
        return region == "US" ? ["US"] : [region, "US"]
    }

    /// Apple's public RSS feed of top albums.
    static func topAlbums(limit: Int) async -> [SuggestedAlbum] {
        for country in storeCountries {
            let address = "https://itunes.apple.com/\(country.lowercased())/rss/topalbums/limit=\(limit)/json"
            guard let u = URL(string: address), let (d, _) = try? await URLSession.shared.data(for: URLRequest(url: u, timeoutInterval: 5)) else { continue }
            let list = feed(d)
            if !list.isEmpty { return list }
        }
        return []
    }

    static func feed(_ d: Data) -> [SuggestedAlbum] {
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let entries = (j["feed"] as? [String: Any])?["entry"] as? [[String: Any]] else { return [] }
        func label(_ e: [String: Any], _ k: String) -> String? { (e[k] as? [String: Any])?["label"] as? String }
        var out: [SuggestedAlbum] = []
        for e in entries {
            let attributes = (e["id"] as? [String: Any])?["attributes"] as? [String: Any]
            guard let id = attributes?["im:id"] as? String, let name = label(e, "im:name") else { continue }
            let images = e["im:image"] as? [[String: Any]]
            let small = (images?.last?["label"] as? String) ?? ""
            let art = small.replacingOccurrences(of: "170x170bb", with: "400x400bb")
            out.append(SuggestedAlbum(id: id, title: name, artist: label(e, "im:artist") ?? "", art: art))
        }
        return out
    }

    /// One page of `/v1/me/library/albums?include=catalog`. Albums without a catalogue match are skipped.
    static func libraryPage(_ d: Data) -> (albums: [SuggestedAlbum], more: Bool) {
        struct Page: Decodable { var data: [Item]; var next: String? }
        struct Item: Decodable { var relationships: Relationships? }
        struct Relationships: Decodable { var catalog: Catalog? }
        struct Catalog: Decodable { var data: [Entry]? }
        struct Entry: Decodable { var id: String; var attributes: Attributes? }
        struct Attributes: Decodable { var name: String?; var artistName: String?; var artwork: Art? }
        struct Art: Decodable { var url: String? }
        guard let page = try? JSONDecoder().decode(Page.self, from: d) else { return ([], false) }
        var out: [SuggestedAlbum] = []
        for item in page.data {
            guard let e = item.relationships?.catalog?.data?.first,
                  let a = e.attributes, let name = a.name else { continue }
            let template = a.artwork?.url ?? ""
            let art = template.replacingOccurrences(of: "{w}", with: "400").replacingOccurrences(of: "{h}", with: "400")
            out.append(SuggestedAlbum(id: e.id, title: name, artist: a.artistName ?? "", art: art))
        }
        return (out, page.next != nil)
    }
}
