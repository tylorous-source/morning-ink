import Foundation
import Security
import UIKit

// MARK: - What the server sends back

/// A signed-in person.
struct ServerUser: Codable, Equatable {
    let id: Int
    var name: String
    let hasPhoto: Bool
    let isEditor: Bool
    let isPublisher: Bool
    let email: String?
}

/// One chapter of a reader-written story.
struct Chapter: Codable, Hashable, Identifiable {
    var id = UUID()          // only used on the phone, not sent to the server
    var title: String
    var text: String

    enum CodingKeys: String, CodingKey { case title, text }
}

/// A story from "From the people".
struct PeopleStory: Codable, Identifiable, Hashable {
    let id: Int
    let item: String             // "people:12", used for likes
    let title: String
    let authorId: Int
    let authorName: String
    let authorHasPhoto: Bool
    let hasPhoto: Bool
    let status: String           // draft, waiting, published, rejected, hidden
    let reviewNote: String
    let updatedAt: Int
    let publishedAt: Int?
    let chapterCount: Int
    let readingMinutes: Int
    var chapters: [Chapter]?     // only when one story is loaded
    let preview: String?         // only in lists
    let reports: [StoryReport]?  // only in the editor's review list

    var publishedDate: Date? { publishedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) } }
    var updatedDate: Date { Date(timeIntervalSince1970: TimeInterval(updatedAt)) }
    var canEdit: Bool { status == "draft" || status == "rejected" }

    var statusTitle: String {
        switch status {
        case "draft": return "Draft"
        case "waiting": return "Waiting for review"
        case "published": return "Published"
        case "rejected": return "Not published"
        case "hidden": return "Hidden"
        default: return status.capitalized
        }
    }

    var statusSymbol: String {
        switch status {
        case "draft": return "pencil"
        case "waiting": return "hourglass"
        case "published": return "checkmark.seal.fill"
        case "rejected": return "xmark.octagon"
        case "hidden": return "eye.slash"
        default: return "doc"
        }
    }
}

struct StoryReport: Codable, Hashable {
    let reason: String
    let at: Int
}

private struct ServerHealth: Codable {
    let ok: Bool
    let anyoneCanPublish: Bool
    let storiesPerDay: Int
    let factCheck: String
}

private struct SignInReply: Codable { let token: String; let user: ServerUser }
private struct UserReply: Codable { let user: ServerUser }
private struct StoryReply: Codable { let story: PeopleStory }
private struct StoriesReply: Codable { let stories: [PeopleStory] }
private struct LikesReply: Codable { let counts: [String: Int]; let liked: [String] }
private struct LikeReply: Codable { let count: Int; let liked: Bool }
private struct ErrorReply: Codable { let error: String }

enum ServerError: LocalizedError {
    case message(String)
    case notSignedIn
    case noServer

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        case .notSignedIn: return "Please sign in first."
        case .noServer: return "There's no server address in Config.swift."
        }
    }
}

// MARK: - Talking to the server

/// Talks to the Sunrise Press server (see Config.serverAddress).
@MainActor
final class Server {
    static let shared = Server()

    private let decoder = JSONDecoder.news
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    /// The sign-in key, kept in the iPhone's Keychain.
    var token: String? = Keychain.load() {
        didSet { Keychain.save(token) }
    }

    var isConfigured: Bool { base != nil }

    private var base: String? {
        var text = Config.serverAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }

    func url(_ path: String, query: [URLQueryItem] = []) -> URL? {
        guard let base, var parts = URLComponents(string: base + path) else { return nil }
        if !query.isEmpty { parts.queryItems = query }
        return parts.url
    }

    /// Sends one request and gives back the raw answer, or throws the server's own error message.
    func send(_ method: String, _ path: String,
              query: [URLQueryItem] = [],
              json: [String: Any]? = nil,
              body: Data? = nil,
              contentType: String? = nil) async throws -> Data {
        guard let url = url(path, query: query) else { throw ServerError.noServer }
        var request = URLRequest(url: url)
        request.httpMethod = method
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let json {
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if let body {
            request.httpBody = body
            request.setValue(contentType ?? "application/octet-stream", forHTTPHeaderField: "Content-Type")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw ServerError.message("Can't reach the Sunrise Press server. Check your internet and try again.")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            if status == 401 && path != "/login" { token = nil }
            if let reply = try? decoder.decode(ErrorReply.self, from: data) {
                throw ServerError.message(reply.error)
            }
            throw ServerError.message("The server had a problem (\(status)). Please try again.")
        }
        return data
    }

    private func get<T: Decodable>(_ type: T.Type, _ method: String, _ path: String,
                                   query: [URLQueryItem] = [], json: [String: Any]? = nil) async throws -> T {
        let data = try await send(method, path, query: query, json: json)
        return try decoder.decode(T.self, from: data)
    }

    // MARK: General

    func health() async throws -> (anyoneCanPublish: Bool, storiesPerDay: Int, factCheck: String) {
        let reply = try await get(ServerHealth.self, "GET", "/health")
        return (reply.anyoneCanPublish, reply.storiesPerDay, reply.factCheck)
    }

    // MARK: Accounts

    func signUp(name: String, email: String, password: String) async throws -> ServerUser {
        let reply = try await get(SignInReply.self, "POST", "/signup",
                                  json: ["name": name, "email": email, "password": password])
        token = reply.token
        return reply.user
    }

    func signIn(email: String, password: String) async throws -> ServerUser {
        let reply = try await get(SignInReply.self, "POST", "/login",
                                  json: ["email": email, "password": password])
        token = reply.token
        return reply.user
    }

    func signOut() async {
        _ = try? await send("POST", "/logout")
        token = nil
    }

    func me() async throws -> ServerUser {
        try await get(UserReply.self, "GET", "/me").user
    }

    func updateMe(_ changes: [String: Any]) async throws -> ServerUser {
        try await get(UserReply.self, "PATCH", "/me", json: changes).user
    }

    func uploadMyPhoto(_ jpeg: Data) async throws {
        _ = try await send("PUT", "/me/photo", body: jpeg, contentType: "image/jpeg")
    }

    func deleteMe() async throws {
        _ = try await send("DELETE", "/me")
        token = nil
    }

    // MARK: Stories

    func peopleFeed() async throws -> [PeopleStory] {
        try await get(StoriesReply.self, "GET", "/people").stories
    }

    func myStories() async throws -> [PeopleStory] {
        try await get(StoriesReply.self, "GET", "/my/stories").stories
    }

    func story(_ id: Int) async throws -> PeopleStory {
        try await get(StoryReply.self, "GET", "/stories/\(id)").story
    }

    private func storyFields(title: String, chapters: [Chapter]) -> [String: Any] {
        ["title": title, "chapters": chapters.map { ["title": $0.title, "text": $0.text] }]
    }

    func createStory(title: String, chapters: [Chapter]) async throws -> PeopleStory {
        try await get(StoryReply.self, "POST", "/stories", json: storyFields(title: title, chapters: chapters)).story
    }

    func saveStory(_ id: Int, title: String, chapters: [Chapter]) async throws -> PeopleStory {
        try await get(StoryReply.self, "PUT", "/stories/\(id)", json: storyFields(title: title, chapters: chapters)).story
    }

    func uploadStoryPhoto(_ id: Int, jpeg: Data) async throws {
        _ = try await send("PUT", "/stories/\(id)/photo", body: jpeg, contentType: "image/jpeg")
    }

    func deleteStory(_ id: Int) async throws {
        _ = try await send("DELETE", "/stories/\(id)")
    }

    func submitStory(_ id: Int) async throws -> PeopleStory {
        try await get(StoryReply.self, "POST", "/stories/\(id)/submit").story
    }

    func reportStory(_ id: Int, reason: String) async throws {
        _ = try await send("POST", "/stories/\(id)/report", json: ["reason": reason])
    }

    // MARK: Editor

    func reviewQueue() async throws -> [PeopleStory] {
        try await get(StoriesReply.self, "GET", "/review").stories
    }

    /// decision: "publish", "reject" or "hide".
    func review(_ id: Int, decision: String, note: String) async throws -> PeopleStory {
        try await get(StoryReply.self, "POST", "/review/\(id)", json: ["decision": decision, "note": note]).story
    }

    // MARK: Likes

    func likes(for items: [String]) async throws -> (counts: [String: Int], liked: Set<String>) {
        let reply = try await get(LikesReply.self, "GET", "/likes",
                                  query: [URLQueryItem(name: "items", value: items.joined(separator: ","))])
        return (reply.counts, Set(reply.liked))
    }

    func setLike(_ item: String, liked: Bool) async throws -> Int {
        let reply = try await get(LikeReply.self, liked ? "POST" : "DELETE", "/likes",
                                  query: [URLQueryItem(name: "item", value: item)])
        return reply.count
    }

    // MARK: Pictures

    private let imageCache = NSCache<NSString, UIImage>()

    /// Downloads a picture (with the sign-in key, so you can see your own drafts' photos).
    func image(_ path: String, version: Int = 0) async -> UIImage? {
        let key = "\(path)#\(version)" as NSString
        if let cached = imageCache.object(forKey: key) { return cached }
        guard let data = try? await send("GET", path), let image = UIImage(data: data) else { return nil }
        imageCache.setObject(image, forKey: key)
        return image
    }

    func forgetImage(_ path: String, version: Int) {
        imageCache.removeObject(forKey: "\(path)#\(version)" as NSString)
    }
}

// MARK: - Pictures from the photo library

enum PhotoPrep {
    /// Shrinks a picture to at most 1600 pixels wide or tall and turns it into a JPEG.
    static func jpeg(from data: Data, maxSide: CGFloat = 1600) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let size = image.size
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }
}

// MARK: - Keychain

/// Keeps the sign-in key safe on the iPhone.
enum Keychain {
    private static let service = "app.sunrisepress.signin"
    private static let account = "token"

    static func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ value: String?) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        guard let value, let data = value.data(using: .utf8) else { return }
        var item = base
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }
}
