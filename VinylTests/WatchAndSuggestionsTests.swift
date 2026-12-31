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
}
