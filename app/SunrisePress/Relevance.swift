import Foundation

/// Decides which stories come first on Home, and which stories count as
/// "related" under an article. Everything happens on the phone.
@MainActor
enum Relevance {

    // MARK: Order on Home

    /// Most relevant first.
    ///
    /// The main part is how important the story is today (a 1–10 score the
    /// daily notes give each story; files without it count every story as 5,
    /// so the original order stays). On top of that, topics you follow and
    /// topics you read most get a small push. The push is kept small on
    /// purpose, so a big news story is never buried under your favourite topic.
    static func ranked(_ articles: [Article], for library: Library) -> [Article] {
        let totalReads = library.topicReads.values.reduce(0, +)
        func score(_ article: Article) -> Double {
            var score = Double(article.importance ?? 5) * 10
            if library.isFollowed(article.topic) { score += 8 }
            if totalReads >= 5 {
                // Up to +12 for the topic you read most.
                let share = Double(library.topicReads[article.topic] ?? 0) / Double(totalReads)
                score += share * 12
            }
            return score
        }
        return articles.enumerated()
            .sorted { a, b in
                let (sa, sb) = (score(a.element), score(b.element))
                return sa == sb ? a.offset < b.offset : sa > sb
            }
            .map(\.element)
    }

    // MARK: Related stories

    /// Up to `limit` stories that really are about the same thing: they share
    /// names (people, places, organisations) or several important words with
    /// this one. Only if there are none, a few stories from the same topic are
    /// shown instead. Unrelated stories are never added just to fill space.
    static func related(to article: Article, in candidates: [Article], limit: Int = 3) -> [Article] {
        let mine = keywords(article)
        var matches: [(article: Article, score: Int, order: Int)] = []
        var sameTopic: [Article] = []
        for (order, other) in candidates.enumerated() where other.id != article.id && other.title != article.title {
            let theirs = keywords(other)
            // A shared name counts 2, any other shared word 1.
            var score = 0
            for (word, weight) in mine {
                if let other = theirs[word] { score += min(weight, other) }
            }
            let topicMatch = other.topic == article.topic && article.topic != "News"
            if score >= 3 || (topicMatch && score >= 1) {
                matches.append((other, score + (topicMatch ? 1 : 0), order))
            } else if topicMatch {
                sameTopic.append(other)
            }
        }
        // Best match first; for equal matches, the newer story first.
        let best = matches
            .sorted { $0.score == $1.score ? $0.order < $1.order : $0.score > $1.score }
            .map(\.article)
        return Array((best.isEmpty ? Array(sameTopic.prefix(2)) : best).prefix(limit))
    }

    /// The words that say what a story is about, each with a weight:
    /// 2 for names (capitalised in the middle of a sentence), 1 for other words.
    static func keywords(_ article: Article) -> [String: Int] {
        var words: [String: Int] = [:]
        let parts = [article.title, article.coreIdea] + article.blueWords.map(\.word)
        for part in parts {
            let pieces = part.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            for (position, raw) in pieces.enumerated() {
                var word = raw.lowercased()
                guard word.count >= 4, !stopWords.contains(word) else { continue }
                // "attacks" and "attack" count as the same word.
                if word.hasSuffix("s") && !word.hasSuffix("ss") { word.removeLast() }
                let isName = position > 0 && (raw.first?.isUppercase ?? false)
                words[word] = max(words[word] ?? 0, isName ? 2 : 1)
            }
        }
        return words
    }

    private static let stopWords: Set<String> = [
        "about", "after", "again", "against", "also", "amid", "because", "been", "before",
        "being", "between", "both", "could", "does", "down", "during", "each", "even",
        "every", "first", "from", "have", "having", "here", "into", "just", "last", "like",
        "made", "make", "many", "more", "most", "much", "must", "near", "need", "news",
        "next", "only", "other", "over", "people", "said", "says", "same", "should",
        "since", "some", "still", "such", "than", "that", "their", "them", "then", "there",
        "these", "they", "this", "those", "through", "time", "today", "under", "until",
        "very", "want", "were", "what", "when", "where", "which", "while", "will", "with",
        "would", "year", "years", "your", "know", "everything", "agree", "agreed",
        "agrees", "government", "minister", "prime", "public", "found", "expert", "experts",
        "state", "right", "warning", "warns", "killed", "crisis", "interim", "call", "calls",
        "called", "plan", "plans", "report", "told", "week", "month", "officials",
    ]
}
