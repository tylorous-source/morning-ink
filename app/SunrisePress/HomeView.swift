import SwiftUI

/// The Home tab: today's edition.
struct HomeView: View {
    @Environment(NewsStore.self) private var store
    @Environment(Account.self) private var account
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @State private var topic: String? = nil   // nil = all topics

    /// Today's stories, most relevant first (see Relevance).
    private var todays: [Article] {
        Relevance.ranked(library.visible(store.edition?.articles ?? []), for: library)
    }

    private var shown: [Article] {
        guard let topic else { return todays }
        return todays.filter { $0.topic == topic }
    }

    private var topics: [String] {
        var seen: [String] = []
        for article in todays where !seen.contains(article.topic) {
            seen.append(article.topic)
        }
        return seen
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18, pinnedViews: [.sectionHeaders]) {
                    VStack(alignment: .leading, spacing: 18) {
                        masthead
                        notices
                        if store.edition != nil && topic == nil && todays.count >= 2 {
                            BriefingCard(articles: Array(todays.prefix(3)))
                        }
                    }
                    .padding(.horizontal, 16)

                    Section {
                        VStack(alignment: .leading, spacing: 18) {
                            stories
                        }
                        .padding(.horizontal, 16)
                    } header: {
                        // Stays pinned at the top while you scroll.
                        if store.edition != nil && topics.count > 1 {
                            VStack(alignment: .leading, spacing: 8) {
                                topicBar
                                if let topic {
                                    FollowTopicButton(topic: topic)
                                        .transition(.opacity)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(palette.background)
                        }
                    }
                }
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .overlay(alignment: .top) {
                // Covers the strip behind the clock, so stories don't show
                // through above the pinned topic bar.
                palette.background
                    .frame(height: 0)
                    .ignoresSafeArea(edges: .top)
            }
            .background(palette.background.ignoresSafeArea())
            .refreshable { await store.load() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Article.self) { article in
                StoryView(article: article)
            }
        }
    }

    // MARK: Top of the page

    private var masthead: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text((store.edition?.displayDate ?? " ").uppercased())
                .font(palette.label)
                .tracking(0.8)
                .foregroundStyle(palette.muted)
            Logo()
            if account.canPublish || (!account.isSignedIn && account.anyoneCanPublish) {
                ModeSwitchButton()
            }
            HStack(spacing: 10) {
                if let edition = store.edition {
                    Text(storyCountLine(edition))
                        .font(.subheadline)
                        .foregroundStyle(palette.muted)
                }
                Spacer()
                if library.currentStreak > 0 {
                    Label("\(library.currentStreak)-day streak", systemImage: "flame.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(palette.accent.opacity(0.12), in: Capsule())
                }
            }
        }
        .padding(.top, 12)
    }

    private func storyCountLine(_ edition: Edition) -> String {
        let articles = library.visible(edition.articles)
        let unread = articles.filter { !library.isRead($0) }.count
        let stories = articles.count == 1 ? "1 story" : "\(articles.count) stories"
        return unread == 0 ? "\(stories) · all read" : "\(stories) · \(unread) unread"
    }

    @ViewBuilder
    private var notices: some View {
        if let problem = store.problem {
            NoticeBanner(text: problem, systemImage: "wifi.exclamationmark", tint: .orange)
        }
        if store.origin == .sample && store.edition != nil {
            NoticeBanner(text: "Sample stories. Real news appears once your news website is set up.",
                         systemImage: "info.circle")
        }
    }

    private var topicBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                TopicChip(title: "All", symbol: "sunrise", selected: topic == nil) {
                    topic = nil
                }
                ForEach(topics, id: \.self) { name in
                    TopicChip(title: name, symbol: TopicChip.symbol(for: name), selected: topic == name) {
                        topic = name
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Stories

    @ViewBuilder
    private var stories: some View {
        if let first = shown.first {
            NavigationLink(value: first) {
                TopStoryCard(article: first, isRead: library.isRead(first))
            }
            .buttonStyle(PressableStyle())
            .storyMenu(first)

            if shown.count > 1 {
                SectionLabel(text: "More stories")
                    .padding(.top, 6)
                    .padding(.leading, 4)

                ForEach(shown.dropFirst()) { article in
                    NavigationLink(value: article) {
                        StoryCard(article: article, isRead: library.isRead(article))
                    }
                    .buttonStyle(PressableStyle())
                    .storyMenu(article)
                }
            }
        } else if store.isLoading {
            ProgressView("Getting today's news…")
                .frame(maxWidth: .infinity)
                .padding(.top, 80)
        } else if store.edition != nil {
            ContentUnavailableView("Nothing here",
                                   systemImage: "eye.slash",
                                   description: Text("You've hidden every topic in today's edition. You can show them again in Settings."))
                .padding(.top, 40)
        } else {
            ContentUnavailableView("No news yet",
                                   systemImage: "newspaper",
                                   description: Text(store.problem ?? "Pull down to try again."))
                .padding(.top, 40)
        }
    }
}

/// "Your 3-line briefing": the core idea of the first three stories.
struct BriefingCard: View {
    @Environment(\.palette) private var palette
    let articles: [Article]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("YOUR 3-LINE BRIEFING", systemImage: "sun.max")
                .font(palette.label)
                .tracking(0.6)
                .foregroundStyle(palette.accent)
            ForEach(Array(articles.enumerated()), id: \.element.id) { number, article in
                NavigationLink(value: article) {
                    HStack(alignment: .top, spacing: 12) {
                        // The number in a small circle.
                        Text("\(number + 1)")
                            .font(.system(.caption, design: palette.titleDesign).weight(.bold))
                            .foregroundStyle(palette.accent)
                            .frame(width: 22, height: 22)
                            .background(palette.accent.opacity(0.14), in: Circle())
                            .overlay(Circle().strokeBorder(palette.accent.opacity(0.35), lineWidth: 0.5))
                        Text(article.coreIdea)
                            .font(.subheadline)
                            .foregroundStyle(palette.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.muted.opacity(0.7))
                            .padding(.top, 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .card(padding: 18)
        .overlay(
            // A soft sunrise glow in the corner of the card.
            LinearGradient(colors: [palette.accent.opacity(0.08), .clear],
                           startPoint: .topLeading, endPoint: .center)
                .clipShape(RoundedRectangle(cornerRadius: palette.corner, style: .continuous))
                .allowsHitTesting(false)
        )
    }
}

/// A rounded button for one topic.
struct TopicChip: View {
    @Environment(\.palette) private var palette
    let title: String
    var symbol: String? = nil
    let selected: Bool
    let action: () -> Void

    /// A little icon for each topic.
    static func symbol(for topic: String) -> String {
        let t = topic.lowercased()
        let exact: [String: String] = ["uk": "building.2", "us": "flag", "world": "globe"]
        if let symbol = exact[t] { return symbol }
        let table: [(String, String)] = [
            ("environment", "leaf"), ("climate", "cloud.sun"), ("science", "atom"),
            ("business", "briefcase"), ("money", "sterlingsign.circle"), ("tech", "cpu"),
            ("world", "globe"), ("politic", "building.columns"), ("sport", "sportscourt"),
            ("football", "soccerball"), ("culture", "theatermasks"), ("film", "film"),
            ("music", "music.note"), ("book", "book"), ("health", "cross.case"),
            ("education", "graduationcap"), ("news", "newspaper"),
        ]
        return table.first { t.contains($0.0) }?.1 ?? "tag"
    }

    var body: some View {
        Button {
            Feedback.tap()
            withAnimation(.easeInOut(duration: 0.2)) { action() }
        } label: {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.caption.weight(.semibold))
                }
                Text(title)
            }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? palette.card : palette.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(selected ? palette.ink : palette.card, in: Capsule())
                .overlay(Capsule().strokeBorder(palette.cardBorder, lineWidth: selected ? 0 : 0.5))
        }
        .buttonStyle(.plain)
    }
}

/// The big card at the top: just the picture and the headline.
struct TopStoryCard: View {
    @Environment(\.palette) private var palette
    let article: Article
    var isRead = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StoryImage(article: article)
                .frame(height: 220)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("TOP STORY", systemImage: "star.fill")
                        .labelStyle(BadgeLabelStyle())
                        .font(.caption2.weight(.bold))
                        .tracking(0.8)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(palette.accent, in: Capsule())
                    SourceTag(article: article)
                    Spacer(minLength: 0)
                    if isRead { ReadMark() } else { ReadingTime(article: article) }
                }
                Text(article.title)
                    .font(palette.heroTitle)
                    .foregroundStyle(palette.ink)
                    .multilineTextAlignment(.leading)
            }
            .padding(18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.card)
        .clipShape(RoundedRectangle(cornerRadius: palette.corner + 4, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: palette.corner + 4, style: .continuous)
                .strokeBorder(palette.cardBorder, lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.06), radius: 16, y: 6)
    }
}

/// A normal story card: headline, core idea line, reading time, picture.
struct StoryCard: View {
    @Environment(\.palette) private var palette
    let article: Article
    var isRead = false

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                SourceTag(article: article)
                Text(article.title)
                    .font(palette.cardTitle)
                    .foregroundStyle(isRead ? palette.muted : palette.ink)
                    .multilineTextAlignment(.leading)
                    .lineLimit(4)
                Text(article.coreIdea)
                    .font(.subheadline)
                    .foregroundStyle(palette.muted)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                HStack(spacing: 10) {
                    ReadingTime(article: article)
                    if isRead { ReadMark() }
                }
            }
            Spacer(minLength: 0)
            StoryImage(article: article)
                .frame(width: 84, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: max(palette.corner - 6, 4), style: .continuous))
        }
        .card()
    }
}

/// A small "Read" tick.
struct ReadMark: View {
    @Environment(\.palette) private var palette

    var body: some View {
        Label("Read", systemImage: "checkmark.circle.fill")
            .font(.caption)
            .foregroundStyle(palette.muted)
            .labelStyle(.titleAndIcon)
    }
}

/// Icon and text close together, for small badges like "★ TOP STORY".
struct BadgeLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

/// "Get alerts for Technology": shown under the topic buttons when one topic is picked.
struct FollowTopicButton: View {
    @Environment(Library.self) private var library
    @Environment(NewsStore.self) private var store
    @Environment(\.palette) private var palette
    let topic: String
    @State private var blocked = false

    var body: some View {
        let following = library.isFollowed(topic)
        Button {
            Feedback.tap()
            Task {
                if !following {
                    let allowed = await TopicAlerts.askPermission()
                    if !allowed {
                        blocked = true
                        return
                    }
                }
                blocked = false
                library.setFollowed(topic, !following)
                await TopicAlerts.check(store.edition, library: library, notify: false)
            }
        } label: {
            Label(blocked ? "Allow notifications in the iPhone's Settings app first"
                          : (following ? "Alerts on for \(topic)" : "Get alerts for \(topic)"),
                  systemImage: following ? "bell.fill" : "bell")
                .font(.footnote.weight(.medium))
                .foregroundStyle(following ? palette.accent : palette.muted)
        }
        .buttonStyle(.plain)
        .accessibilityHint(following ? "Turns off alerts for this topic" : "Sends a notification when a new story in this topic arrives")
    }
}
