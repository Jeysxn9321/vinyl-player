import XCTest
@testable import Vinyl

final class LinkTests: XCTestCase {
    private func parse(_ s: String) -> String? { URL(string: s).flatMap { LunaraLink.albumID(from: $0) } }

    func testAlbumLink() {
        XCTAssertEqual(parse("lunara://album/1440857781"), "1440857781")
        XCTAssertEqual(LunaraLink.album("42")?.absoluteString, "lunara://album/42")
    }
    func testRejectsAnythingElse() {
        for s in ["lunara://album/", "lunara://album/abc", "lunara://album/12a", "lunara://album/1/2",
                  "lunara://artist/12", "https://album/12", "lunara://album/12?x=1",
                  "lunara://album/123456789012345678901"] {
            XCTAssertNil(parse(s), s)
        }
        XCTAssertNil(LunaraLink.album("pl.abc"))
    }
}
