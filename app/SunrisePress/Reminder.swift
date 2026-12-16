import Foundation
import UserNotifications

/// The daily reminder. Nothing comes from a server: the iPhone itself shows it.
///
/// The app sets up the next two weeks of reminders each time you open it
/// (and when it checks for news in the background). A reminder only names a
/// story when the phone already has that day's edition: then it shows the top
/// story's real headline, word for word. Otherwise it simply says it's time
/// for the news. No teasers or guessing games: you always know what you'll get.
enum Reminder {
    private static let prefix = "sunrise-press-daily-"
    private static let days = 14

    /// Asks permission (the first time) and sets the reminders.
    /// `edition` is the newest edition on the phone, if any.
    /// Returns false if notifications aren't allowed.
    @discardableResult
    static func schedule(atMinutes minutes: Int, edition: Edition?, topStory: Article?) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let allowed = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard allowed else { return false }

        await cancelAll()

        let calendar = Calendar.current
        var day = calendar.startOfDay(for: Date())
        for number in 0..<(days + 1) {
            guard let when = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) else { continue }
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            if when <= Date() { continue }

            let content = UNMutableNotificationContent()
            content.title = "Sunrise Press"
            // Editions are named by their UTC date. Only name the top story
            // if this reminder goes off on that edition's day.
            if let edition, let topStory, utcDay(when) == edition.date {
                content.subtitle = "Top story"
                content.body = topStory.title
            } else {
                content.body = "Time for today's news."
            }
            content.sound = .default

            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: when)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "\(prefix)\(number)", content: content, trigger: trigger))
        }
        return true
    }

    /// Keeps the next two weeks of reminders set, if the reminder is on.
    /// If you haven't read the newest top story yet, the reminder on that
    /// edition's day shows its headline. Returns false if notifications aren't allowed.
    @MainActor
    @discardableResult
    static func update(store: NewsStore, library: Library) async -> Bool {
        guard UserDefaults.standard.bool(forKey: "reminderOn") else { return true }
        let minutes = UserDefaults.standard.object(forKey: "reminderMinutes") as? Int ?? 20 * 60
        let edition = store.origin == .sample ? nil : store.edition
        var top: Article?
        if let edition {
            top = Relevance.ranked(library.visible(edition.articles), for: library).first
        }
        if let read = top, library.isRead(read) { top = nil }
        return await schedule(atMinutes: minutes, edition: edition, topStory: top)
    }

    static func cancelAll() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let ours = pending.map(\.identifier).filter { $0.hasPrefix(prefix) || $0 == "morning-ink-daily" }
        center.removePendingNotificationRequests(withIdentifiers: ours)
    }

    static func utcDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

/// Alerts for topics you follow ("Technology", "Science"…).
///
/// A free, self-installed app can't receive instant pushes from a server
/// (that needs Apple's paid developer account). So the iPhone checks for a new
/// edition in the background a few times a day, when iOS allows it, and shows
/// an alert with the real headline if there's a new story in a topic you follow.
/// It can come a few hours after the story is published.
@MainActor
enum TopicAlerts {
    private static let alertedKey = "topicAlertsSent"

    /// Story ids we've already told you about (kept for about a month).
    private static var alerted: [String] {
        get { UserDefaults.standard.stringArray(forKey: alertedKey) ?? [] }
        set { UserDefaults.standard.set(Array(newValue.suffix(400)), forKey: alertedKey) }
    }

    /// Asks permission to show alerts. Returns false if not allowed.
    static func askPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Looks at the edition for new stories in followed topics.
    /// With `notify` false (the app is open, so you can see them already)
    /// it only remembers them, so you won't get an alert for them later.
    static func check(_ edition: Edition?, library: Library, notify: Bool) async {
        guard let edition, !library.followedTopics.isEmpty else { return }
        // Don't alert about an old edition (for example after a long time offline).
        if let day = DayString.date(edition.date), Date().timeIntervalSince(day) > 2 * 86_400 { return }

        var sent = alerted
        let fresh = Relevance.ranked(library.visible(edition.articles), for: library).filter {
            library.isFollowed($0.topic) && !sent.contains($0.id) && !library.isRead($0)
        }
        guard !fresh.isEmpty else { return }
        sent += fresh.map(\.id)
        alerted = sent
        guard notify else { return }

        // One alert per topic, with that topic's most important new headline.
        var topicsDone = Set<String>()
        for article in fresh where !topicsDone.contains(article.topic) {
            topicsDone.insert(article.topic)
            let count = fresh.filter { $0.topic == article.topic }.count

            let content = UNMutableNotificationContent()
            content.title = article.topic
            content.subtitle = count > 1 ? "\(count) new stories" : "New story"
            content.body = article.title
            content.sound = .default
            content.threadIdentifier = "topic-\(article.topic)"
            let request = UNNotificationRequest(identifier: "sunrise-press-topic-\(article.id)",
                                                content: content, trigger: nil)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }
}

/// Shows notifications as a banner even when the app is open.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
