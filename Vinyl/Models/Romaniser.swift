// Part of the lyrics screen: left out of App Store builds with it.
#if !APPSTORE
import Foundation

/// Latin letters for lyric lines. The system's plain transliteration reads kanji as Chinese, so a Japanese song
/// is read word by word with the Japanese tokenizer instead. Other languages keep the plain transliteration.
enum Romaniser {
    /// Kana is what tells a Japanese song from a Chinese one: both use the same ideographs.
    static func isJapanese(_ lines: [String]) -> Bool { lines.contains { $0.unicodeScalars.contains(where: isKana) } }

    static func romanise(_ line: String, japanese: Bool) -> String {
        // A line without kana or kanji (English, Korean) is not the Japanese tokenizer's business.
        guard japanese, line.unicodeScalars.contains(where: isJapaneseScalar) else { return plain(line) }
        let text = line as NSString
        let tokenizer = CFStringTokenizerCreate(kCFAllocatorDefault, line as CFString, CFRange(location: 0, length: text.length),
                                                kCFStringTokenizerUnitWordBoundary, Locale(identifier: "ja_JP") as CFLocale)
        var out = ""
        var end = 0
        var afterJapanese = false
        var doubleNext = false   // the last word ended with a small tsu
        while CFStringTokenizerAdvanceToNextToken(tokenizer).rawValue != 0 {
            let r = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            guard r.location >= end, r.length > 0 else { continue }
            if r.location > end {   // anything the tokenizer skipped is kept as it is
                out += text.substring(with: NSRange(location: end, length: r.location - end))
                afterJapanese = false
            }
            end = r.location + r.length
            let word = text.substring(with: NSRange(location: r.location, length: r.length))
            let isWord = word.unicodeScalars.contains(where: isJapaneseScalar)
            var piece: String
            if !isWord {
                piece = word.unicodeScalars.contains(where: isHangul) ? plain(word) : word
            } else if word == "は" { piece = "wa" }   // particles are written one way and said another
            else if word == "へ" { piece = "e" }
            else if word == "を" { piece = "o" }
            else {
                let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String
                piece = latin ?? plain(word)
            }
            var joined = false
            if doubleNext, isWord, let first = piece.first, first.isLetter, !"aeiou".contains(first) {
                piece = (piece.hasPrefix("ch") ? "t" : String(first)) + piece
                joined = true
            }
            doubleNext = false
            if isWord, word.hasSuffix("っ") || word.hasSuffix("ッ") {
                for tail in ["~tsu", "ltsu", "xtsu", "tsu"] where piece.hasSuffix(tail) {
                    piece.removeLast(tail.count)
                    break
                }
                doubleNext = true
            }
            // Japanese has no spaces between words; Latin letters need them.
            if !joined, isWord || afterJapanese, let last = out.last, last.isLetter || last.isNumber,
               let first = piece.first, first.isLetter || first.isNumber {
                out += " "
            }
            out += piece
            afterJapanese = isWord
        }
        if end < text.length { out += text.substring(from: end) }
        return out
    }

    private static func plain(_ s: String) -> String { s.applyingTransform(.toLatin, reverse: false) ?? s }

    private static func isKana(_ u: Unicode.Scalar) -> Bool {
        switch u.value {
        case 0x3041...0x3096, 0x30A1...0x30FA, 0xFF66...0xFF9D: return true
        default: return false
        }
    }

    private static func isJapaneseScalar(_ u: Unicode.Scalar) -> Bool {
        switch u.value {
        case 0x3005, 0x30FC, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF9E...0xFF9F: return true
        default: return isKana(u)
        }
    }

    private static func isHangul(_ u: Unicode.Scalar) -> Bool {
        switch u.value {
        case 0x1100...0x11FF, 0x3130...0x318F, 0xAC00...0xD7AF: return true
        default: return false
        }
    }
}
#endif
