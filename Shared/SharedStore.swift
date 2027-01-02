import SwiftUI
import WidgetKit

/// Folder shared between the app and the widget extension (App Group container).
enum SharedStore {
    static let declared = "group.app.atrium.lunara"
    static let root: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: declared)
    static var available: Bool { root != nil }

    static func url(_ name: String) -> URL? { root?.appendingPathComponent(name) }
    static func read(_ name: String) -> Data? { url(name).flatMap { try? Data(contentsOf: $0) } }
    @discardableResult static func write(_ d: Data?, _ name: String) -> Bool {
        guard let u = url(name) else { return false }
        if let d { return (try? d.write(to: u, options: .atomic)) != nil }
        try? FileManager.default.removeItem(at: u); return true
    }
}

/// `lunara://album/<digits>`: what a tap on a collection widget record opens.
enum LunaraLink {
    private static func isAlbumID(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 20 && s.allSatisfy { $0.isASCII && $0.isNumber }
    }
    static func album(_ id: String) -> URL? {
        isAlbumID(id) ? URL(string: "lunara://album/" + id) : nil
    }
    static func albumID(from u: URL) -> String? {
        guard u.scheme?.lowercased() == "lunara", u.host == "album", u.query == nil, u.fragment == nil else { return nil }
        let parts = u.pathComponents.filter { $0 != "/" }
        guard parts.count == 1, isAlbumID(parts[0]) else { return nil }
        return parts[0]
    }
}

/// One record in the collection widgets, already resolved (title, artist, cover).
struct CollectionCard: Identifiable {
    var id: String
    var title: String
    var artist: String
    var image: UIImage?
}

/// One record in the collection widgets: black vinyl with the artwork as the centre label.
struct CollectionDisc: View {
    var image: UIImage?
    var tint: Color = Color(white: 0.35)
    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            ZStack {
                Circle().fill(Color(white: 0.06))
                Circle().inset(by: s * 0.06).stroke(Color.white.opacity(0.07), lineWidth: 0.7)
                Circle().inset(by: s * 0.13).stroke(Color.white.opacity(0.06), lineWidth: 0.7)
                Circle().inset(by: s * 0.2).stroke(Color.white.opacity(0.05), lineWidth: 0.7)
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: s * 0.5, height: s * 0.5).clipShape(Circle())
                } else {
                    Circle().fill(tint.opacity(0.9)).frame(width: s * 0.5, height: s * 0.5)
                }
                Circle().fill(.black).frame(width: s * 0.05, height: s * 0.05)
            }.frame(width: s, height: s)
        }.aspectRatio(1, contentMode: .fit)
    }
}

/// Collection widget body. Small: one record. Medium: a row of up to 3 with titles. Large: grid of up to 6.
struct CollectionWidgetView: View {
    var items: [CollectionCard]
    var family: Family
    enum Family { case small, medium, large }

    var body: some View {
        if items.isEmpty {
            VStack(spacing: 6) {
                CollectionDisc(image: nil).frame(width: 54, height: 54)
                Text("Lunara collection").font(.footnote.bold())
                Text("Choose albums in Lunara: Settings, Widget albums.").font(.caption2).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center)
            }.foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch family {
            case .small: cell(items[0], caption: true).widgetURL(LunaraLink.album(items[0].id))
            case .medium: HStack(spacing: 10) { ForEach(items.prefix(3)) { linked($0) } }
            case .large:
                let rows = stride(from: 0, to: min(items.count, 6), by: 3).map { Array(items[$0..<min($0 + 3, min(items.count, 6))]) }
                VStack(spacing: 12) { ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    HStack(spacing: 10) { ForEach(r) { linked($0) } ; if r.count < 3 { Spacer(minLength: 0) } }
                } }
            }
        }
    }

    @ViewBuilder private func linked(_ i: CollectionCard) -> some View {
        if let u = LunaraLink.album(i.id) { Link(destination: u) { cell(i, caption: true) } }
        else { cell(i, caption: true) }
    }

    private func cell(_ i: CollectionCard, caption: Bool) -> some View {
        VStack(spacing: 4) {
            CollectionDisc(image: i.image)
            if caption {
                Text(i.title).font(.caption2.bold()).lineLimit(1)
                if family != .small { Text(i.artist).font(.system(size: 9)).foregroundStyle(.white.opacity(0.6)).lineLimit(1) }
            }
        }.foregroundStyle(.white).frame(maxWidth: .infinity)
    }
}
