import Foundation
import UserNotifications

/// The daily reminder. Nothing comes from a server: the iPhone itself shows it.
///
/// The app sets up the next two weeks of reminders each time you open it.
/// The next one carries a riddle-style hint about the newest top story
/// (if you haven't read it yet). The others say something general, because
/// the phone can't know tomorrow's news in advance.
enum Reminder {
    private static let prefix = "sunrise-press-daily-"
    private static let days = 14

    /// Asks permission (the first time) and sets the reminders.
    /// Returns false if notifications aren't allowed.
    @discardableResult
    static func schedule(atMinutes minutes: Int, hintFrom topStory: Article?) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let allowed = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard allowed else { return false }

        await cancelAll()

        let calendar = Calendar.current
        var day = calendar.startOfDay(for: Date())
        var usedHint = false
        for number in 0..<(days + 1) {
            guard let when = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) else { continue }
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            if when <= Date() { continue }

            let content = UNMutableNotificationContent()
            content.title = "Your Sunrise Press is ready"
            if let topStory, !usedHint {
                content.body = riddle(for: topStory)
                usedHint = true
            } else {
                content.body = "A fresh edition is waiting. Can you guess today's top story?"
            }
            content.sound = .default

            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: when)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "\(prefix)\(number)", content: content, trigger: trigger))
        }
        return true
    }

    static func cancelAll() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let ours = pending.map(\.identifier).filter { $0.hasPrefix(prefix) || $0 == "morning-ink-daily" }
        center.removePendingNotificationRequests(withIdentifiers: ours)
    }

    /// A hint about the story's topic that doesn't give the story away.
    static func riddle(for article: Article) -> String {
        let topic = article.topic.lowercased()
        let hints: [(String, String)] = [
            ("science", "Today's top story would make a scientist very curious. Can you guess what it is?"),
            ("environment", "Today's top story is about our planet. What do you think is happening?"),
            ("climate", "Today's top story is about the weather of the whole world. Any guesses?"),
            ("world", "Today's top story comes from far away. Can you guess where?"),
            ("politic", "Someone powerful is in the headlines. Can you guess who?"),
            ("business", "Today's top story is about money. Up, down, or sideways?"),
            ("money", "Today's top story is about money. Up, down, or sideways?"),
            ("tech", "Today's top story is about a clever gadget or app. Any guesses?"),
            ("sport", "Someone won and someone lost. Find out who in today's top story."),
            ("football", "Someone won and someone lost. Find out who in today's top story."),
            ("culture", "Today's top story comes from the world of art and entertainment. Any guesses?"),
            ("film", "Today's top story comes from the big screen. Can you guess it?"),
            ("music", "Today's top story has a beat to it. Can you guess what it is?"),
            ("books", "Today's top story starts on a page. Any guesses?"),
            ("health", "Today's top story is about the human body. Can you guess what it is?"),
            ("education", "Today's top story starts in a classroom. Any guesses?"),
            ("uk news", "Today's top story comes from Britain. Can you guess what happened?"),
            ("us news", "Today's top story comes from America. Can you guess what happened?"),
        ]
        for (key, hint) in hints where topic.contains(key) {
            return hint
        }
        if let clue = article.blueWords.first?.word {
            return "Today's clue is the word “\(clue)”. Can you guess the top story?"
        }
        return "Today's top story has a surprise in it. Can you guess what it is?"
    }
}

/// Shows the reminder as a banner even when the app is open.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
