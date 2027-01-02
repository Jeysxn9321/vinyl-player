import Combine
import Foundation

/// One counted play. Kept on this device only.
struct PlayRecord: Codable, Equatable, Sendable {
    var date: Date
    var songID: String
    var title: String
    var artist: String
    var album: String
    var art: String?        // https only: library artwork has no web address
    var duration: Double
}

/// Decides when a song has been heard: 30 s or half of its length, whichever comes first.
struct PlayCounter {
    private var trackID: String?
    private(set) var listened: TimeInterval = 0
    private(set) var counted = false
    private var lastProgress: TimeInterval = 0
    private var lastDate: Date?
    private var wasPlaying = false
    /// Polls come about twice a second: a longer silence means the app was asleep.
    static let gap: TimeInterval = 10

    static func threshold(_ duration: TimeInterval) -> TimeInterval { duration > 0 ? min(30, duration / 2) : 30 }

    /// True once per play, at the moment it counts.
    mutating func feed(trackID id: String, duration: TimeInterval, progress: TimeInterval, isPlaying: Bool, date: Date) -> Bool {
        let wall = lastDate.map { date.timeIntervalSince($0) } ?? 0
        // Repeat-one: from the very end back to the very start is a new play.
        let again = counted && progress < 3 && duration > 0 && lastProgress > duration - 5
        if id != trackID || again {
            // A song that began while the app was asleep has been playing up to here.
            listened = trackID != nil && wasPlaying && wall > Self.gap ? max(0, min(progress, wall)) : 0
            trackID = id
            counted = false
        } else if wasPlaying {
            // A seek moves further than the clock did: that part was not listened to.
            let moved = progress - lastProgress
            if moved > 0, moved <= wall + 1.5 { listened += min(moved, wall) }
        }
        lastProgress = progress
        lastDate = date
        wasPlaying = isPlaying
        guard !counted, listened >= Self.threshold(duration) else { return false }
        counted = true
        return true
    }

    /// Queue positions played while the app was asleep, between the song seen last (`from`) and the one playing now (`to`).
    /// `elapsed` is the time not spent on the current song. Conservative: what the clock cannot cover was skipped.
    static func missed(durations: [TimeInterval], from: Int, to: Int, elapsed: TimeInterval,
                       lastProgress: TimeInterval, listened: TimeInterval, counted: Bool) -> [Int] {
        guard from >= 0, to > from, to < durations.count, elapsed > 0,
              durations[from..<to].allSatisfy({ $0 > 0 }) else { return [] }
        var out: [Int] = []
        var left = elapsed
        let rest = max(0, durations[from] - lastProgress)
        if left >= rest {
            if !counted, listened + rest >= threshold(durations[from]) { out.append(from) }
            left -= rest
        }
        let between = (from + 1)..<to
        let total = between.reduce(0.0) { $0 + durations[$1] }
        if !between.isEmpty, left >= total / 2 { out.append(contentsOf: between) }
        return out
    }
}

/// The history file: JSON in Application Support, written in one piece.
struct HistoryStore: Sendable {
    var url: URL
    static let cap = 20_000

    static var standard: HistoryStore {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return HistoryStore(url: folder.appendingPathComponent("history.json"))
    }
    /// The newest `cap` plays.
    static func capped(_ plays: [PlayRecord]) -> [PlayRecord] {
        plays.count > cap ? Array(plays.suffix(cap)) : plays
    }
    func load() -> [PlayRecord] {
        guard let d = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([PlayRecord].self, from: d)) ?? []
    }
    func save(_ plays: [PlayRecord]) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let d = try? JSONEncoder().encode(Self.capped(plays)) else { return }
        try? d.write(to: url, options: .atomic)
    }
}

@MainActor final class ListeningHistory: ObservableObject {
    static let shared = ListeningHistory(store: .standard)
    static let enabledKey = "history.on"

    @Published private(set) var plays: [PlayRecord]
    private let store: HistoryStore
    private let io = DispatchQueue(label: "lunara.history")   // one write at a time, in order
    private var counter = PlayCounter()
    private var last: (id: String, progress: TimeInterval, date: Date, playing: Bool)?

    init(store: HistoryStore) {
        self.store = store
        plays = store.load()
    }

    private var enabled: Bool { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }

    /// Called with every state the player reports.
    func observe(_ s: MusicState, from am: AppleMusicProvider?, now: Date = Date()) {
        guard s.provider == .appleMusic, enabled, !CommandLine.arguments.contains("-demo") else {
            counter = PlayCounter()
            last = nil
            return
        }
        guard let t = s.track, t.duration > 0 else { return }
        var new: [PlayRecord] = []
        // Back from sleep on another song: the queue tells which ones went by. Shuffled, its order says nothing.
        if let l = last, l.playing, l.id != t.id, now.timeIntervalSince(l.date) > PlayCounter.gap,
           !s.shuffle, s.repeatMode != .one, let q = am?.queueSongs(), q.songs.indices.contains(q.current),
           q.songs[q.current].id == t.id, let from = q.songs[..<q.current].lastIndex(where: { $0.id == l.id }) {
            let found = PlayCounter.missed(durations: q.songs.map(\.duration), from: from, to: q.current,
                                           elapsed: now.timeIntervalSince(l.date) - s.progress,
                                           lastProgress: l.progress, listened: counter.listened, counted: counter.counted)
            new = found.map { record(q.songs[$0], now) }
        }
        last = (t.id, s.progress, now, s.isPlaying)
        if counter.feed(trackID: t.id, duration: t.duration, progress: s.progress, isPlaying: s.isPlaying, date: now) {
            new.append(record(t, now))
        }
        if !new.isEmpty { add(new) }
    }

    private func record(_ t: Track, _ date: Date) -> PlayRecord {
        PlayRecord(date: date, songID: t.id, title: t.title, artist: t.artist, album: t.album,
                   art: WatchItem.web(t.artworkURL), duration: t.duration)
    }

    func add(_ new: [PlayRecord]) {
        plays = HistoryStore.capped(plays + new)
        persist()
    }

    func erase() {
        plays = []
        persist()
    }

    private func persist() {
        let copy = plays, store = store
        io.async { store.save(copy) }
    }
}

enum HistoryRange: CaseIterable {
    case week, month, all
    var days: Double? {
        switch self {
        case .week: return 7
        case .month: return 30
        case .all: return nil
        }
    }
}

/// What the history screen shows for one period.
struct HistoryStats {
    struct Top: Identifiable, Equatable {
        var id: String
        var title: String
        var artist: String
        var art: String?
        var songID: String
        var count: Int
    }
    var seconds = 0.0
    var songs = 0
    var records: [Top] = []
    var artists: [Top] = []
    var recent: [PlayRecord] = []

    init(_ plays: [PlayRecord], range: HistoryRange, now: Date = Date()) {
        let start = range.days.map { now.addingTimeInterval(-$0 * 86400) } ?? .distantPast
        let list = plays.filter { $0.date >= start }
        seconds = list.reduce(0) { $0 + $1.duration }
        songs = list.count
        records = Self.top(list.filter { !$0.album.isEmpty }) { ($0.album + "\u{1F}" + $0.artist, $0.album) }
        artists = Self.top(list.filter { !$0.artist.isEmpty }) { ($0.artist, $0.artist) }
        recent = Array(list.sorted { $0.date > $1.date }.prefix(30))
    }

    /// The ten most played, ties by name so that the order does not jump.
    private static func top(_ list: [PlayRecord], _ key: (PlayRecord) -> (String, String)) -> [Top] {
        var found: [String: Top] = [:]
        for p in list {
            let (id, title) = key(p)
            var t = found[id] ?? Top(id: id, title: title, artist: p.artist, art: nil, songID: p.songID, count: 0)
            t.count += 1
            if t.art == nil { t.art = p.art }
            found[id] = t
        }
        let sorted = found.values.sorted { $0.count != $1.count ? $0.count > $1.count : $0.title < $1.title }
        return Array(sorted.prefix(10))
    }
}

/// Invented plays for `-demo` screenshots.
enum HistorySample {
    static func plays(now: Date = Date()) -> [PlayRecord] {
        let songs = [("Family Matters", "Demo Artist", "Demo Album"), ("Late Night Drive", "Demo Artist", "Late Night EP"),
                     ("Neon Coast", "Another Band", "Coastlines"), ("Paper Planes", "Another Band", "Coastlines"),
                     ("Slow Burn", "Demo Artist", "Demo Album")]
        return (0..<60).map { i -> PlayRecord in
            let s = songs[(i * i + i / 3) % songs.count]
            return PlayRecord(date: now.addingTimeInterval(-Double(60 - i) * 40_000), songID: "d\(i % 5)", title: s.0,
                              artist: s.1, album: s.2, art: nil, duration: Double(180 + (i % 5) * 20))
        }
    }
}
