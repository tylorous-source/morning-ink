import Foundation
import Observation

/// Who is signed in, and whether the app is in publisher mode.
@MainActor
@Observable
final class Account {
    private(set) var user: ServerUser?
    private(set) var anyoneCanPublish = false
    private(set) var storiesPerDay = 3
    private(set) var factCheckByClaude = false
    /// Bumped when the profile picture changes, so the new one is shown.
    private(set) var photoVersion = 0
    private(set) var publisherMode = UserDefaults.standard.bool(forKey: "publisherMode")

    private let server = Server.shared

    var isSignedIn: Bool { user != nil }
    var isEditor: Bool { user?.isEditor ?? false }

    /// You can write stories if you're the editor, or once publishing is open to everyone.
    var canPublish: Bool {
        guard let user else { return false }
        return user.isEditor || anyoneCanPublish
    }

    /// Checks the server's settings and who is signed in. Called when the app opens.
    func refresh() async {
        guard server.isConfigured else { return }
        if let health = try? await server.health() {
            anyoneCanPublish = health.anyoneCanPublish
            storiesPerDay = health.storiesPerDay
            factCheckByClaude = health.factCheck == "claude"
        }
        guard server.token != nil else {
            user = nil
            return
        }
        do {
            user = try await server.me()
        } catch {
            // Signed out by the server (the token is cleared), or no internet (keep what we had).
            if server.token == nil { user = nil }
        }
        if !canPublish && publisherMode { setPublisherMode(false) }
    }

    func signIn(email: String, password: String) async throws {
        user = try await server.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
    }

    func signUp(name: String, email: String, password: String) async throws {
        user = try await server.signUp(name: name.trimmingCharacters(in: .whitespaces),
                                       email: email.trimmingCharacters(in: .whitespaces),
                                       password: password)
    }

    func signOut() async {
        await server.signOut()
        user = nil
        setPublisherMode(false)
    }

    func deleteAccount() async throws {
        try await server.deleteMe()
        user = nil
        setPublisherMode(false)
    }

    func rename(_ name: String) async throws {
        user = try await server.updateMe(["name": name])
    }

    func uploadPhoto(_ jpeg: Data) async throws {
        try await server.uploadMyPhoto(jpeg)
        user = try await server.me()
        photoVersion += 1
    }

    /// Switches between reader and publisher. Your drafts stay on the server either way.
    func switchToPublisher() async throws {
        guard let user else { throw ServerError.notSignedIn }
        if !user.isEditor && !user.isPublisher {
            self.user = try await server.updateMe(["is_publisher": true])
        }
        setPublisherMode(true)
    }

    func setPublisherMode(_ on: Bool) {
        publisherMode = on
        UserDefaults.standard.set(on, forKey: "publisherMode")
    }
}

/// Public like counts, shared by everyone, kept on the server.
@MainActor
@Observable
final class PublicLikes {
    private(set) var counts: [String: Int] = [:]
    private(set) var mine: Set<String> = []

    static func item(for article: Article) -> String { "news:" + article.id }

    func count(_ item: String) -> Int { counts[item] ?? 0 }
    func isLiked(_ item: String) -> Bool { mine.contains(item) }

    func load(_ items: [String]) async {
        guard Server.shared.isConfigured, !items.isEmpty else { return }
        guard let reply = try? await Server.shared.likes(for: items) else { return }
        for item in items {
            counts[item] = reply.counts[item] ?? 0
            if reply.liked.contains(item) { mine.insert(item) } else { mine.remove(item) }
        }
    }

    /// Likes or unlikes on the server. Shows the change straight away, and puts it back if it fails.
    func set(_ item: String, liked: Bool) async throws {
        let before = (counts[item], mine.contains(item))
        if liked != mine.contains(item) {
            counts[item] = max(0, (counts[item] ?? 0) + (liked ? 1 : -1))
            if liked { mine.insert(item) } else { mine.remove(item) }
        }
        do {
            counts[item] = try await Server.shared.setLike(item, liked: liked)
        } catch {
            counts[item] = before.0
            if before.1 { mine.insert(item) } else { mine.remove(item) }
            throw error
        }
    }
}
