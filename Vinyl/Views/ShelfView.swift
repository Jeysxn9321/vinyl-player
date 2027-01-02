import SwiftUI
import WidgetKit

/// The albums of the collection widget, chosen and put in order here. (The widget's own settings can choose albums too, but
/// that screen belongs to iOS and has been seen waiting for ever.)
struct ShelfView: View {
    @ObservedObject var m: PlayerModel
    @State private var shelf: [SuggestedAlbum] = AlbumSuggestions.load()?.picks ?? []
    @State private var query = ""
    @State private var found: [CatalogAlbum] = []
    @State private var searching = false
    @State private var message: String?

    private var words: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        List {
            if words.isEmpty { chosen } else { results }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search an album or an artist"))
        .autocorrectionDisabled()
        .navigationTitle("Widget albums").navigationBarTitleDisplayMode(.inline)
        .toolbar { if words.isEmpty && !shelf.isEmpty { EditButton() } }
        .task(id: words) { await search() }
    }

    @ViewBuilder private var chosen: some View {
        Section {
            if shelf.isEmpty { Text("Search above, then tap an album to add it.").foregroundStyle(.secondary) }
            ForEach(shelf, id: \.id) { a in row(a.title, a.artist, URL(string: a.art), symbol: nil) }
                .onDelete { shelf.remove(atOffsets: $0); save() }
                .onMove { shelf.move(fromOffsets: $0, toOffset: $1); save() }
        } footer: {
            Text("The small widget shows the first album, the medium one 3, the large one 6. Add the \u{201C}Lunara collection\u{201D} widget to your Home Screen: it follows this list.")
        }
    }

    @ViewBuilder private var results: some View {
        if let message { Text(message).foregroundStyle(.secondary) }
        if searching && found.isEmpty { ProgressView() }
        ForEach(found) { a in
            let on = shelf.contains { $0.id == a.id }
            Button { toggle(a) } label: { row(a.title, [a.artist, a.year].filter { !$0.isEmpty }.joined(separator: " · "), a.imageURL, symbol: on ? "checkmark.circle.fill" : "plus.circle") }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
        }
    }

    private func row(_ title: String, _ detail: String, _ art: URL?, symbol: String?) -> some View {
        HStack(spacing: 12) {
            ArtThumb(url: art, artwork: nil, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let symbol { Image(systemName: symbol).font(.title3) }
        }.contentShape(Rectangle())
    }

    private func toggle(_ a: CatalogAlbum) {
        if shelf.contains(where: { $0.id == a.id }) {
            shelf.removeAll { $0.id == a.id }
        } else {
            shelf.append(SuggestedAlbum(id: a.id, title: a.title, artist: a.artist, art: WatchItem.web(a.imageURL) ?? ""))
        }
        save()
    }

    private func save() { AlbumSuggestions.setShelf(shelf); LunaraShortcuts.albumsChanged() }

    /// The app's own catalogue search; an artist whose name was typed comes with all their albums.
    private func search() async {
        message = nil
        guard words.count >= 2 else { found = []; return }
        try? await Task.sleep(nanoseconds: 350_000_000)
        if Task.isCancelled { return }
        searching = true
        defer { searching = false }
        guard let am = m.appleMusic else { message = String(localized: "Connect Apple Music first."); return }
        let text = words
        do {
            let r = try await am.searchAll(text)
            if Task.isCancelled { return }
            found = r.albums
            if let who = r.artists.first(where: { CatalogSearch.plain($0.name) == CatalogSearch.plain(text) }),
               let all = try? await CatalogService(m: m).albums(artist: who.name, id: who.id), !Task.isCancelled {
                let have = Set(all.map(\.id))
                found = all + r.albums.filter { !have.contains($0.id) }
            }
            if found.isEmpty { message = String(localized: "Nothing found.") }
        } catch {
            if !Task.isCancelled { message = String(localized: "Couldn't load this. Check your connection.") }
        }
    }
}
