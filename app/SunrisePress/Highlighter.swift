import SwiftUI

/// Colours text: blue (tappable) for harder words, yellow behind key sentences.
enum Highlighter {
    /// Blue words become links like "sunrisepress-word://2", where 2 is the
    /// word's position in the article's blue_words list.
    static let linkScheme = "sunrisepress-word"

    static func text(_ plain: String, for article: Article, yellow: Bool, palette: Palette) -> AttributedString {
        var result = AttributedString(plain)

        if yellow {
            for part in article.yellowParts where !part.isEmpty {
                for range in ranges(of: part, in: plain, ignoringCase: false, wholeWords: false) {
                    if let r = Range<AttributedString.Index>(range, in: result) {
                        result[r].backgroundColor = palette.yellow
                    }
                }
            }
        }

        for (index, blue) in article.blueWords.enumerated() where !blue.word.isEmpty {
            for range in ranges(of: blue.word, in: plain, ignoringCase: true, wholeWords: true) {
                guard let r = Range<AttributedString.Index>(range, in: result) else { continue }
                // Skip if part of it is already another blue word.
                if result[r].runs.contains(where: { $0.link != nil }) { continue }
                result[r].link = URL(string: "\(linkScheme)://\(index)")
                result[r].foregroundColor = palette.blueWord
            }
        }
        return result
    }

    /// Every place `needle` appears in `haystack`.
    static func ranges(of needle: String, in haystack: String, ignoringCase: Bool, wholeWords: Bool) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        var start = haystack.startIndex
        let options: String.CompareOptions = ignoringCase ? [.caseInsensitive] : []
        while start < haystack.endIndex,
              let range = haystack.range(of: needle, options: options, range: start..<haystack.endIndex) {
            if !wholeWords || isWholeWord(range, in: haystack) {
                found.append(range)
            }
            start = range.upperBound
        }
        return found
    }

    /// True when the letters just before and after the match are not letters or digits,
    /// so "art" doesn't light up inside "start".
    private static func isWholeWord(_ range: Range<String.Index>, in text: String) -> Bool {
        if range.lowerBound > text.startIndex {
            let before = text[text.index(before: range.lowerBound)]
            if before.isLetter || before.isNumber { return false }
        }
        if range.upperBound < text.endIndex {
            let after = text[range.upperBound]
            if after.isLetter || after.isNumber { return false }
        }
        return true
    }

    /// Turns a tapped link back into the blue word it belongs to.
    static func blueWord(for url: URL, in article: Article) -> BlueWord? {
        guard url.scheme == linkScheme,
              let host = url.host, let index = Int(host),
              article.blueWords.indices.contains(index) else { return nil }
        return article.blueWords[index]
    }
}
