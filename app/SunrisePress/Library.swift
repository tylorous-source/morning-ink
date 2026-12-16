import Foundation
import Observation

/// Everything the reader keeps on their phone: saved and liked stories,
/// what they've read, their reading streak and the topics they've hidden.
@MainActor
@Observable
final class Library {
    private(set) var saved: [Article] = []
    private(set) var liked: [Article] = []
    private(set) var readIDs: Set<String> = []
    private(set) var hiddenTopics: Set<String> = []
    private(set) var streak = 0
    private(set) var lastReadDay: String?
    /// How much you like each topic: reading +1, saving +2, liking +3.
    /// Your favourite topics go to the front of Home. Kept only on this iPhone.
    private(set) var topicScores: [String: Int] = [:]

    private struct Snapshot: Codable {
        var saved: [Article]
        var liked: [Article]
        var readIDs: [String]
        var hiddenTopics: [String]
        var streak: Int
        var lastReadDay: String?
        var topicScores: [String: Int]?
    }

    private var file: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("library.json")
    }

    init() {
        guard let data = try? Data(contentsOf: file),
              let snapshot = try? JSONDecoder.news.decode(Snapshot.self, from: data) else { return }
        saved = snapshot.saved
        liked = snapshot.liked
        readIDs = Set(snapshot.readIDs)
        hiddenTopics = Set(snapshot.hiddenTopics)
        streak = snapshot.streak
        lastReadDay = snapshot.lastReadDay
        topicScores = snapshot.topicScores ?? [:]
    }

    private func persist() {
        let snapshot = Snapshot(saved: saved, liked: liked, readIDs: Array(readIDs),
                                hiddenTopics: Array(hiddenTopics), streak: streak, lastReadDay: lastReadDay,
                                topicScores: topicScores)
        if let data = try? JSONEncoder.news.encode(snapshot) {
            try? data.write(to: file, options: .atomic)
        }
    }

    // MARK: Saved

    func isSaved(_ article: Article) -> Bool { saved.contains(article) }

    func toggleSaved(_ article: Article) {
        if let index = saved.firstIndex(of: article) {
            saved.remove(at: index)
        } else {
            saved.insert(article, at: 0)
            topicScores[article.topic, default: 0] += 2
        }
        persist()
    }

    // MARK: Liked

    func isLiked(_ article: Article) -> Bool { liked.contains(article) }

    func toggleLiked(_ article: Article) {
        if let index = liked.firstIndex(of: article) {
            liked.remove(at: index)
        } else {
            liked.insert(article, at: 0)
            topicScores[article.topic, default: 0] += 3
        }
        persist()
    }

    // MARK: Read and streak

    func isRead(_ article: Article) -> Bool { readIDs.contains(article.id) }

    /// Called when a story is opened. Also keeps the reading streak going.
    func markRead(_ article: Article) {
        if !readIDs.contains(article.id) {
            topicScores[article.topic, default: 0] += 1
        }
        readIDs.insert(article.id)
        let today = DayString.today
        if lastReadDay != today {
            let yesterday = DayString.string(Date().addingTimeInterval(-86_400))
            streak = (lastReadDay == yesterday) ? streak + 1 : 1
            lastReadDay = today
        }
        persist()
    }

    func markUnread(_ article: Article) {
        readIDs.remove(article.id)
        persist()
    }

    /// The streak to show: 0 if you missed yesterday and haven't read today.
    var currentStreak: Int {
        let yesterday = DayString.string(Date().addingTimeInterval(-86_400))
        return (lastReadDay == DayString.today || lastReadDay == yesterday) ? streak : 0
    }

    // MARK: Topics

    func isHidden(_ topic: String) -> Bool { hiddenTopics.contains(topic) }

    func setHidden(_ topic: String, _ hidden: Bool) {
        if hidden { hiddenTopics.insert(topic) } else { hiddenTopics.remove(topic) }
        persist()
    }

    func visible(_ articles: [Article]) -> [Article] {
        articles.filter { !hiddenTopics.contains($0.topic) }
    }

    /// Puts stories from your favourite topics first, like a social feed.
    /// Stories with the same score keep the edition's own order.
    func personalised(_ articles: [Article]) -> [Article] {
        articles.enumerated()
            .sorted { a, b in
                let scoreA = topicScores[a.element.topic] ?? 0
                let scoreB = topicScores[b.element.topic] ?? 0
                return scoreA != scoreB ? scoreA > scoreB : a.offset < b.offset
            }
            .map(\.element)
    }

    /// Starts the "favourite topics" learning again from nothing.
    func resetTopicScores() {
        topicScores = [:]
        persist()
    }
}
