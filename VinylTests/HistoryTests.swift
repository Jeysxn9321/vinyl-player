import XCTest
@testable import Vinyl

final class HistoryTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    /// Feeds one sample a second and returns how many plays were counted.
    private func run(_ c: inout PlayCounter, _ progress: [Double], from second: Int = 0, id: String = "1",
                     duration: Double = 200, playing: Bool = true) -> Int {
        var n = 0
        for (i, p) in progress.enumerated() {
            if c.feed(trackID: id, duration: duration, progress: p, isPlaying: playing,
                      date: start.addingTimeInterval(Double(second + i))) { n += 1 }
        }
        return n
    }

    func testCountsOnceAfterThirtySecondsOrHalf() {
        var long = PlayCounter()
        XCTAssertEqual(run(&long, (0...29).map(Double.init)), 0)
        XCTAssertEqual(run(&long, (30...60).map(Double.init), from: 30), 1)
        var short = PlayCounter()
        XCTAssertEqual(run(&short, (0...10).map(Double.init), duration: 20), 1)
    }

    func testPausesAndForwardSeeksAreNotListening() {
        var paused = PlayCounter()
        XCTAssertEqual(run(&paused, Array(repeating: 5, count: 60), playing: false), 0)
        var seeking = PlayCounter()
        XCTAssertEqual(run(&seeking, [0, 1, 2, 150, 151, 152]), 0)
        XCTAssertEqual(seeking.listened, 4, accuracy: 0.01)
    }

    func testRepeatOneCountsAgain() {
        var c = PlayCounter()
        XCTAssertEqual(run(&c, (0...40).map(Double.init), duration: 40), 1)
        XCTAssertEqual(run(&c, (0...40).map(Double.init), from: 41, duration: 40), 1)
    }

    func testMissedSongs() {
        let d: [Double] = [200, 200, 200, 200]
        func missed(_ elapsed: Double, from: Int = 0, to: Int = 3, counted: Bool = false) -> [Int] {
            PlayCounter.missed(durations: d, from: from, to: to, elapsed: elapsed, lastProgress: 20, listened: 20, counted: counted)
        }
        XCTAssertEqual(missed(580), [0, 1, 2])
        XCTAssertEqual(missed(580, counted: true), [1, 2])
        XCTAssertEqual(missed(200), [0])          // the two in between were skipped
        XCTAssertEqual(missed(5), [])
        XCTAssertEqual(missed(580, from: 3, to: 0), [])
        XCTAssertEqual(PlayCounter.missed(durations: [200, 0, 200], from: 0, to: 2, elapsed: 900,
                                          lastProgress: 0, listened: 0, counted: false), [])
    }

    private func play(_ album: String, _ artist: String, daysAgo: Double) -> PlayRecord {
        PlayRecord(date: start.addingTimeInterval(-daysAgo * 86400), songID: "1", title: "T", artist: artist,
                   album: album, art: nil, duration: 100)
    }

    func testStats() {
        let plays = [play("A", "X", daysAgo: 1), play("A", "X", daysAgo: 2), play("B", "Y", daysAgo: 20),
                     play("C", "Y", daysAgo: 90)]
        let week = HistoryStats(plays, range: .week, now: start)
        XCTAssertEqual(week.songs, 2)
        XCTAssertEqual(week.seconds, 200)
        XCTAssertEqual(week.records.map(\.title), ["A"])
        XCTAssertEqual(HistoryStats(plays, range: .month, now: start).songs, 3)
        let all = HistoryStats(plays, range: .all, now: start)
        XCTAssertEqual(all.artists.map(\.title), ["X", "Y"])
        XCTAssertEqual(all.records.first?.count, 2)
        XCTAssertEqual(all.recent.first?.album, "A")
    }

    func testStoreRoundTripAndCap() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(url: folder.appendingPathComponent("history.json"))
        XCTAssertTrue(store.load().isEmpty)
        let two = [play("A", "X", daysAgo: 1), play("B", "Y", daysAgo: 0)]
        store.save(two)
        XCTAssertEqual(store.load(), two)
        let many = (0..<(HistoryStore.cap + 5)).map { play(String($0), "X", daysAgo: 0) }
        let capped = HistoryStore.capped(many)
        XCTAssertEqual(capped.count, HistoryStore.cap)
        XCTAssertEqual(capped.first?.album, "5")
    }
}
