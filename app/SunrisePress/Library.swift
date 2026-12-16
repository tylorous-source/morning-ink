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
    /// How many stories you've opened in each topic. Used to put the topics
    /// you read most a little higher on Home.
    private(set) var topicReads: [String: Int] = [:]
    /// Topics you want an alert for when a new story arrives.
    private(set) var followedTopics: Set<String> = []

    private struct Snapshot: Codable {
        var saved: [Article]
        var liked: [Article]
        var readIDs: [String]
        var hiddenTopics: [String]
        var streak: Int
        var lastReadDay: String?
        var topicReads: [String: Int]?       // added Dec 2026
        var followedTopics: [String]?        // added Dec 2026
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
        topicReads = snapshot.topicReads ?? [:]
        followedTopics = Set(snapshot.followedTopics ?? [])
    }

    private func persist() {
        let snapshot = Snapshot(saved: saved, liked: liked, readIDs: Array(readIDs),
                                hiddenTopics: Array(hiddenTopics), streak: streak, lastReadDay: lastReadDay,
                                topicReads: topicReads, followedTopics: Array(followedTopics))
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
        }
        persist()
    }

    // MARK: Read and streak

    func isRead(_ article: Article) -> Bool { readIDs.contains(article.id) }

    /// Called when a story is opened. Also keeps the reading streak going.
    func markRead(_ article: Article) {
        if !readIDs.contains(article.id) {
            topicReads[article.topic, default: 0] += 1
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

    // MARK: Topic alerts

    func isFollowed(_ topic: String) -> Bool { followedTopics.contains(topic) }

    func setFollowed(_ topic: String, _ followed: Bool) {
        if followed { followedTopics.insert(topic) } else { followedTopics.remove(topic) }
        persist()
    }

    func visible(_ articles: [Article]) -> [Article] {
        articles.filter { !hiddenTopics.contains($0.topic) }
    }
}
