import Foundation
import Observation

/// Downloads today's news and the past month's editions, and keeps copies on the phone.
@MainActor
@Observable
final class NewsStore {
    enum Origin {
        case sample   // the made-up example built into the app
        case live     // freshly downloaded
        case saved    // a copy downloaded earlier (no internet, or the site was down)
    }

    var edition: Edition?
    var origin: Origin = .sample
    var problem: String?
    var isLoading = false

    /// Past editions, newest first. Filled in by loadArchive().
    var archive: [Edition] = []
    var isLoadingArchive = false

    private let decoder = JSONDecoder.news

    // MARK: Addresses

    /// The "news" folder on the website, or nil when no address is set.
    var baseURL: URL? {
        var text = Config.newsAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.lowercased().hasSuffix(".json") {
            // Someone pasted ".../latest.json": use the folder it's in.
            text = String(text[..<(text.lastIndex(of: "/") ?? text.endIndex)])
        }
        if !text.hasSuffix("/") { text += "/" }
        return URL(string: text)
    }

    var latestURL: URL? { baseURL?.appendingPathComponent("latest.json") }

    private var cacheFolder: URL {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("editions", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private var savedLatest: URL { cacheFolder.appendingPathComponent("latest.json") }

    // MARK: Today

    func load() async {
        if isLoading { return }
        guard let url = latestURL else {
            showSample(problem: nil)
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            let data = try await download(url)
            let fresh = try decoder.decode(Edition.self, from: data)
            edition = fresh
            origin = .live
            problem = fresh.schemaVersion > 1
                ? "This news file is a newer format. If something looks wrong, the app needs an update."
                : nil
            try? data.write(to: savedLatest, options: .atomic)
            try? data.write(to: cacheFolder.appendingPathComponent("\(fresh.date).json"), options: .atomic)
            mergeIntoArchive(fresh)
        } catch {
            if let data = try? Data(contentsOf: savedLatest),
               let saved = try? decoder.decode(Edition.self, from: data) {
                edition = saved
                origin = .saved
                problem = "You're offline or the news site is down, so these are the last stories you downloaded. Pull down to try again."
            } else {
                showSample(problem: "Couldn't download the news (\(error.localizedDescription)) so you're seeing the sample. Pull down to try again.")
            }
        }
    }

    private func showSample(problem: String?) {
        guard let url = Bundle.main.url(forResource: "sample-edition", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let sample = try? decoder.decode(Edition.self, from: data) else {
            self.problem = "The sample news is missing from the app."
            return
        }
        edition = sample
        origin = .sample
        self.problem = problem
    }

    // MARK: Past editions

    /// Loads the list of days and every edition from the last month.
    /// Days already on the phone are not downloaded again.
    func loadArchive() async {
        guard let base = baseURL, !isLoadingArchive else { return }
        isLoadingArchive = true
        defer { isLoadingArchive = false }

        var dates: [String] = []
        if let data = try? await download(base.appendingPathComponent("index.json")),
           let index = try? decoder.decode(EditionIndex.self, from: data) {
            dates = index.dates
        } else {
            // Offline: use whatever is saved on the phone.
            let files = (try? FileManager.default.contentsOfDirectory(atPath: cacheFolder.path)) ?? []
            dates = files.filter { $0.count == 15 && $0.hasSuffix(".json") }.map { String($0.prefix(10)) }
        }

        let cutoff = DayString.string(Date().addingTimeInterval(-Double(Config.archiveDays) * 86_400))
        let recent = dates.filter { $0 >= cutoff }.sorted(by: >)

        for day in recent where !archive.contains(where: { $0.date == day }) {
            let file = cacheFolder.appendingPathComponent("\(day).json")
            var found: Edition?
            if let data = try? Data(contentsOf: file) {
                found = try? decoder.decode(Edition.self, from: data)
            }
            if found == nil, let data = try? await download(base.appendingPathComponent("\(day).json")) {
                found = try? decoder.decode(Edition.self, from: data)
                if found != nil { try? data.write(to: file, options: .atomic) }
            }
            if let found { mergeIntoArchive(found) }
        }
        removeOldFiles(olderThan: cutoff)
    }

    private func mergeIntoArchive(_ edition: Edition) {
        archive.removeAll { $0.date == edition.date }
        archive.append(edition)
        archive.sort { $0.date > $1.date }
    }

    private func removeOldFiles(olderThan cutoff: String) {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: cacheFolder.path)) ?? []
        for name in files where name.count == 15 && name.hasSuffix(".json") && String(name.prefix(10)) < cutoff {
            try? FileManager.default.removeItem(at: cacheFolder.appendingPathComponent(name))
        }
    }

    // MARK: Helpers for the screens

    /// Every story from today and the past month, newest first, without repeats.
    var allArticles: [Article] {
        var seen = Set<String>()
        var result: [Article] = []
        let editions = ([edition].compactMap { $0 }) + archive
        for edition in editions {
            for article in edition.articles where !seen.contains(article.id) {
                seen.insert(article.id)
                result.append(article)
            }
        }
        return result
    }

    /// Every topic name we've seen, for the topic tabs and Settings.
    var allTopics: [String] {
        Array(Set(allArticles.map(\.topic))).sorted()
    }

    /// Up to three other stories on the same topic, then other stories from today.
    func related(to article: Article) -> [Article] {
        let others = allArticles.filter { $0.id != article.id }
        var picks = others.filter { $0.topic == article.topic }
        if picks.count < 3, let today = edition?.articles {
            picks += today.filter { $0.id != article.id && !picks.contains($0) }
        }
        return Array(picks.prefix(3))
    }

    private func download(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "The website answered with error \(http.statusCode)."])
        }
        return data
    }
}
