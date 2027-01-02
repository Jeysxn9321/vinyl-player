import XCTest
@testable import Vinyl

final class WatchAndSuggestionsTests: XCTestCase {
    func testRequestsAndRepliesSurviveTheWire() throws {
        let requests: [WatchRequest] = [.state, .command(.next), .library, .search("daft punk"), .play(id: "l.abc", kind: .playlist)]
        for r in requests {
            let message = try XCTUnwrap(WatchWire.message(r))
            XCTAssertEqual(WatchWire.decode(WatchRequest.self, from: message), r)
        }
        let item = WatchItem(id: "1", kind: .album, title: "T", subtitle: "S", art: "https://example.com/a.jpg")
        let reply = WatchReply.library(WatchLibrary(recent: [item], library: [item]))
        let message = try XCTUnwrap(WatchWire.message(reply))
        XCTAssertEqual(WatchWire.decode(WatchReply.self, from: message), reply)
        XCTAssertNil(WatchWire.decode(WatchReply.self, from: ["other": 1]))
    }

    func testBigLibraryIsTrimmedToFitOneMessage() throws {
        let long = String(repeating: "x", count: 300)
        let rows = (0..<400).map { WatchItem(id: String($0), kind: .album, title: long, subtitle: "S") }
        let fitted = WatchLibrary(recent: Array(rows.prefix(20)), library: rows).fitted()
        let size = try JSONEncoder().encode(WatchReply.library(fitted)).count
        XCTAssertLessThanOrEqual(size, WatchWire.limit)
        XCTAssertFalse(fitted.library.isEmpty)
    }

    func testStateJitterIsNotNews() {
        var a = WatchState(connected: true)
        a.start = Date(timeIntervalSince1970: 100)
        var b = a
        b.start = Date(timeIntervalSince1970: 101)
        XCTAssertTrue(b.isSame(as: a))
        b.start = Date(timeIntervalSince1970: 130)
        XCTAssertFalse(b.isSame(as: a))
        XCTAssertFalse(a.isSame(as: nil))
    }

    func testSuggestionsFileRoundTripAndCleaning() throws {
        func album(_ id: String) -> SuggestedAlbum { SuggestedAlbum(id: id, title: "T", artist: "A", art: "") }
        let raw = AlbumSuggestions(recent: [album("1"), album("l.abc"), album("1")],
                                   library: [album("1"), album("2")],
                                   top: (0..<300).map { album(String(1000 + $0)) })
        let clean = raw.cleaned()
        XCTAssertEqual(clean.recent.map(\.id), ["1"])
        XCTAssertEqual(clean.library.map(\.id), ["2"])
        XCTAssertEqual(clean.top.count, AlbumSuggestions.cap)
        let data = try XCTUnwrap(clean.encoded())
        XCTAssertEqual(AlbumSuggestions.decode(data), clean)
    }

    func testLibraryPageKeepsOnlyCatalogueAlbums() {
        let json = """
        {"next":"/v1/me/library/albums?offset=100","data":[
          {"id":"l.a","relationships":{"catalog":{"data":[{"id":"123","attributes":
            {"name":"N","artistName":"A","artwork":{"url":"https://x/{w}x{h}bb.jpg"}}}]}}},
          {"id":"l.b","relationships":{"catalog":{"data":[]}}},
          {"id":"l.c"}
        ]}
        """
        let page = AlbumSuggestions.libraryPage(Data(json.utf8))
        XCTAssertEqual(page.albums, [SuggestedAlbum(id: "123", title: "N", artist: "A", art: "https://x/400x400bb.jpg")])
        XCTAssertTrue(page.more)
    }

    func testCatalogueAnswers() throws {
        let json = """
        {"results":{"albums":{"data":[
            {"id":"11","type":"albums","attributes":{"name":"Première","artistName":"Zoé","artwork":{"url":"https://x/{w}x{h}bb.jpg"}}},
            {"id":"11","type":"albums","attributes":{"name":"Première","artistName":"Zoé"}},
            {"id":"12","type":"albums"}]},
          "artists":{"data":[{"id":"7","attributes":{"name":"Zoe Two"}},{"id":"8","attributes":{"name":"ZOÉ"}}]}}}
        """
        let d = Data(json.utf8)
        let found = CatalogSearch.unique(CatalogSearch.found(in: d))
        XCTAssertEqual(found, [SuggestedAlbum(id: "11", title: "Première", artist: "Zoé", art: "https://x/400x400bb.jpg")])
        XCTAssertEqual(CatalogSearch.artist(in: d, named: " zoe "), "8")
        XCTAssertEqual(CatalogSearch.matching("zoe prem", in: found).count, 1)
        XCTAssertTrue(CatalogSearch.matching("zoe other", in: found).isEmpty)
        XCTAssertTrue(CatalogSearch.found(in: Data("no".utf8)).isEmpty)
    }

    func testCatalogueKeyEnds() {
        func key(_ end: Int) -> String {
            let body = Data("{\"exp\":\(end)}".utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
            return "a." + body + ".c"
        }
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertFalse(CatalogAccess.expired(key(1_000_500), now: now))
        XCTAssertTrue(CatalogAccess.expired(key(1_000_500), margin: 1000, now: now))
        XCTAssertTrue(CatalogAccess.expired("not a key", now: now))
    }

    func testPicksComeFirstAndOldFilesStillOpen() throws {
        let a = SuggestedAlbum(id: "5", title: "T", artist: "A", art: "")
        let clean = AlbumSuggestions(recent: [a], picks: [a]).cleaned()
        XCTAssertEqual(clean.picks, [a])
        XCTAssertTrue(clean.recent.isEmpty)
        let old = try XCTUnwrap(AlbumSuggestions.decode(Data("{\"recent\":[],\"library\":[],\"top\":[]}".utf8)))
        XCTAssertNil(old.picks)
    }

    func testShuffleAndRepeatAreKept() {
        let d = UserDefaults.standard, old = (d.object(forKey: PlayModes.shuffleKey), d.object(forKey: PlayModes.repeatKey))
        defer { d.set(old.0, forKey: PlayModes.shuffleKey); d.set(old.1, forKey: PlayModes.repeatKey) }
        PlayModes.shuffle = true
        PlayModes.repeatMode = .one
        XCTAssertTrue(PlayModes.shuffle)
        XCTAssertEqual(PlayModes.repeatMode, .one)
        d.set("unknown", forKey: PlayModes.repeatKey)
        XCTAssertEqual(PlayModes.repeatMode, .off)
    }
}
