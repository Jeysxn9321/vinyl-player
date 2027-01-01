#if !APPSTORE
import XCTest
@testable import Vinyl

/// Short sentences written for these tests. Only what does not hang on a dictionary detail of the OS is checked.
final class RomaniserTests: XCTestCase {
    private func words(_ s: String) -> [String] {
        Romaniser.romanise(s, japanese: true).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
    }

    func testKanaMarksAJapaneseSong() {
        XCTAssertTrue(Romaniser.isJapanese(["你好", "こんにちは"]))
        XCTAssertFalse(Romaniser.isJapanese(["你好", "안녕하세요", "Hello"]))
    }

    func testKanjiAreReadAsJapanese() {
        let w = words("日本")
        XCTAssertTrue(w.first?.hasPrefix("ni") == true, "\(w)")
        XCTAssertNotEqual(w.joined(), "riben")
    }

    func testParticles() {
        XCTAssertTrue(words("私は学生です").contains("wa"))
        XCTAssertTrue(words("東京へ行く").contains("e"))
        XCTAssertTrue(words("本を読む").contains("o"))
    }

    func testLatinTextAndPunctuationStay() {
        let s = Romaniser.romanise("Hello, 世界!", japanese: true)
        XCTAssertTrue(s.hasPrefix("Hello, "), s)
        XCTAssertTrue(s.hasSuffix("!"), s)
    }

    func testOtherLanguagesAreUnchanged() {
        for line in ["你好", "안녕하세요"] {
            XCTAssertEqual(Romaniser.romanise(line, japanese: false), line.applyingTransform(.toLatin, reverse: false))
        }
    }
}
#endif
