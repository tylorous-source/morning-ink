import Foundation

/// One day's news file (docs/news/<date>.json or latest.json).
struct Edition: Codable {
    let schemaVersion: Int
    let date: String
    let generatedAt: String?
    let model: String?
    let articles: [Article]

    /// "2026-12-13" turned into "Sunday, 13 December 2026" (in the phone's language).
    var displayDate: String { DayString.display(date, style: .complete) }
    var shortDate: String { DayString.display(date, style: .abbreviated) }
}

struct Article: Codable, Identifiable, Hashable {
    let id: String
    let source: String
    let sourceName: String
    let section: String?
    let title: String
    let byline: String?
    let url: String
    let imageUrl: String?
    let publishedAt: String?
    let fullText: Bool
    let paragraphs: [String]
    let coreIdea: String
    let summary: String
    let readingMinutes: Int?
    /// Added Dec 2026. Older news files don't have these, so they're optional.
    let summaryMinutes: Int?
    let category: String?
    let importance: Int?
    let blueWords: [BlueWord]
    let yellowParts: [String]

    var link: URL? { URL(string: url) }
    var image: URL? { imageUrl.flatMap { URL(string: $0) } }

    /// The topic (category) used for the topic tabs, alerts and hiding topics.
    var topic: String {
        if let category, !category.trimmingCharacters(in: .whitespaces).isEmpty { return category }
        if let section, let mapped = Article.sectionToCategory[section.lowercased()] { return mapped }
        if let section, !section.trimmingCharacters(in: .whitespaces).isEmpty { return section }
        return "News"
    }

    /// Same table as the daily job, so older news files get the same topic names.
    static let sectionToCategory: [String: String] = [
        "world news": "World", "australia news": "World", "uk news": "UK",
        "us news": "US", "politics": "Politics", "business": "Business",
        "money": "Business", "technology": "Technology", "science": "Science",
        "environment": "Environment", "society": "Health", "sport": "Sport",
        "football": "Sport", "culture": "Culture", "film": "Culture",
        "music": "Culture", "books": "Culture", "television & radio": "Culture",
    ]

    /// Minutes to read the summary (always at least 1).
    var summaryReadMinutes: Int {
        if let summaryMinutes { return max(1, summaryMinutes) }
        let words = (coreIdea + " " + summary).split(whereSeparator: \.isWhitespace).count
        return max(1, Int((Double(words) / 230).rounded()))
    }

    /// Minutes to read the whole text in the app.
    var fullReadMinutes: Int {
        if let readingMinutes { return max(1, readingMinutes) }
        let words = paragraphs.joined(separator: " ").split(whereSeparator: \.isWhitespace).count
        return max(1, Int((Double(words) / 230).rounded()))
    }

    static func == (lhs: Article, rhs: Article) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// A harder word, shown in blue. Tap it to see the definition.
struct BlueWord: Codable, Hashable, Identifiable {
    let word: String
    let definition: String
    var id: String { word }
}

/// The list of available days (docs/news/index.json).
struct EditionIndex: Codable {
    let schemaVersion: Int?
    let dates: [String]
}

extension JSONDecoder {
    static var news: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase   // full_text -> fullText
        return decoder
    }
}

extension JSONEncoder {
    static var news: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return encoder
    }
}

/// Turns "2026-12-13" into a date and back.
enum DayString {
    private static let parser: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func date(_ text: String) -> Date? { parser.date(from: text) }
    static func string(_ date: Date) -> String { parser.string(from: date) }
    static var today: String { string(Date()) }

    static func display(_ text: String, style: Date.FormatStyle.DateStyle) -> String {
        guard let day = date(text) else { return text }
        return day.formatted(date: style, time: .omitted)
    }
}
