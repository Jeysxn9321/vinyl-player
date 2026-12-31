import MusicKit
import Foundation

/// One row of the "Up next" list (`id` = position in the player queue).
struct QueueItem: Identifiable, Equatable {
    let id: Int, title: String, subtitle: String, imageURL: URL?
    var artwork: Artwork? = nil
    static func == (a: QueueItem, b: QueueItem) -> Bool { a.id == b.id && a.title == b.title && a.subtitle == b.subtitle && a.imageURL == b.imageURL }
}

struct PlayQueue: Equatable { var now: QueueItem?; var upNext: [QueueItem] }
