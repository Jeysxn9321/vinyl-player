import Foundation

/// Messages between the watch app and the iPhone app. Also compiled into the watch target: Foundation only.
enum WatchCommand: String, Codable { case play, pause, next, previous }
enum WatchItemKind: String, Codable { case album, playlist, song }

struct WatchItem: Codable, Equatable, Identifiable {
    var id: String
    var kind: WatchItemKind
    var title: String
    var subtitle: String
    /// Remote https cover, loaded by the watch itself. Library artwork has no web URL.
    var art: String? = nil

    static func web(_ u: URL?) -> String? { u?.scheme == "https" ? u?.absoluteString : nil }
}

struct WatchState: Codable, Equatable {
    var connected = false
    var title = ""
    var artist = ""
    var isPlaying = false
    var start: Date? = nil
    var duration: Double = 0
    var tintR = 0.35
    var tintG = 0.35
    var tintB = 0.35
    /// Small JPEG of what the phone's disc label shows.
    var cover: Data? = nil

    /// Equal apart from the jitter of `start`, so an unchanged track is not sent again.
    func isSame(as other: WatchState?) -> Bool {
        guard var o = other else { return false }
        if let a = start, let b = o.start, abs(a.timeIntervalSince(b)) < 2 { o.start = a }
        return self == o
    }
}

struct WatchLibrary: Codable, Equatable {
    var recent: [WatchItem] = []
    var library: [WatchItem] = []

    /// Drops rows from the end of the longer list until the reply fits in one message.
    func fitted(limit: Int = WatchWire.limit) -> WatchLibrary {
        var out = self
        while let d = try? JSONEncoder().encode(WatchReply.library(out)), d.count > limit {
            if out.library.count >= out.recent.count, !out.library.isEmpty {
                out.library.removeLast(max(1, out.library.count / 8))
            } else if !out.recent.isEmpty {
                out.recent.removeLast(max(1, out.recent.count / 8))
            } else {
                break
            }
        }
        return out
    }
}

enum WatchRequest: Codable, Equatable {
    case state
    case command(WatchCommand)
    case library
    case search(String)
    case play(id: String, kind: WatchItemKind)
}

enum WatchReply: Codable, Equatable {
    case state(WatchState)
    case library(WatchLibrary)
    case results([WatchItem])
    case failed(String)
}

/// A message is a dictionary with one JSON blob.
enum WatchWire {
    static let key = "lunara"
    /// WatchConnectivity refuses messages of about 65 KB.
    static let limit = 60_000

    static func message<T: Encodable>(_ value: T) -> [String: Any]? {
        guard let d = try? JSONEncoder().encode(value) else { return nil }
        return [key: d]
    }
    static func decode<T: Decodable>(_ type: T.Type, from message: [String: Any]) -> T? {
        guard let d = message[key] as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: d)
    }
}
