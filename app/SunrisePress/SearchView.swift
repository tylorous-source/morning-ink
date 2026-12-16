import SwiftUI

/// A past day, used to open that day's edition.
struct PastDay: Hashable {
    let date: String
}

/// The Search tab: search headlines, or browse past editions.
struct SearchView: View {
    @Environment(NewsStore.self) private var store
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @State private var query = ""

    private var results: [Article] {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return [] }
        return library.visible(store.allArticles).filter {
            $0.title.localizedCaseInsensitiveContains(words)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if query.trimmingCharacters(in: .whitespaces).isEmpty {
                        pastEditions
                    } else {
                        searchResults
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("Search")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search headlines")
            .refreshable { await store.loadArchive() }
            .task { await store.loadArchive() }
            .navigationDestination(for: Article.self) { article in
                StoryView(article: article)
            }
            .navigationDestination(for: PastDay.self) { day in
                EditionView(date: day.date)
            }
        }
    }

    @ViewBuilder
    private var searchResults: some View {
        if results.isEmpty {
            ContentUnavailableView.search(text: query)
                .padding(.top, 40)
        } else {
            SectionLabel(text: results.count == 1 ? "1 headline" : "\(results.count) headlines")
                .padding(.leading, 4)
            ForEach(results) { article in
                NavigationLink(value: article) {
                    StoryCard(article: article, isRead: library.isRead(article))
                }
                .buttonStyle(PressableStyle())
                .storyMenu(article)
            }
        }
    }

    @ViewBuilder
    private var pastEditions: some View {
        SectionLabel(text: "Past editions")
            .padding(.leading, 4)
            .padding(.top, 8)
        if store.archive.isEmpty {
            if store.isLoadingArchive {
                ProgressView("Getting past editions…")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            } else {
                NoticeBanner(text: store.baseURL == nil
                             ? "Past editions appear once your news website is set up."
                             : "No past editions yet. Pull down to try again.",
                             systemImage: "calendar")
            }
        } else {
            VStack(spacing: 0) {
                ForEach(store.archive, id: \.date) { edition in
                    NavigationLink(value: PastDay(date: edition.date)) {
                        HStack(spacing: 14) {
                            Image(systemName: edition.date == DayString.today ? "sun.max.fill" : "calendar")
                                .foregroundStyle(palette.accent)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(edition.date == DayString.today ? "Today" : edition.displayDate)
                                    .font(.system(.body, design: palette.titleDesign).weight(.semibold))
                                    .foregroundStyle(palette.ink)
                                Text(edition.articles.first?.title ?? "")
                                    .font(.footnote)
                                    .foregroundStyle(palette.muted)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text("\(edition.articles.count)")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(palette.muted)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(palette.muted.opacity(0.6))
                        }
                        .padding(.vertical, 12)
                        .padding(.horizontal, 16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if edition.date != store.archive.last?.date {
                        Divider().padding(.leading, 58)
                    }
                }
            }
            .background(palette.card, in: RoundedRectangle(cornerRadius: palette.corner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: palette.corner, style: .continuous)
                    .strokeBorder(palette.cardBorder, lineWidth: 0.5)
            )
        }
    }
}

/// One past day's stories.
struct EditionView: View {
    let date: String
    @Environment(NewsStore.self) private var store
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette

    private var edition: Edition? {
        store.archive.first { $0.date == date }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let edition {
                    ForEach(Relevance.ranked(library.visible(edition.articles), for: library)) { article in
                        NavigationLink(value: article) {
                            StoryCard(article: article, isRead: library.isRead(article))
                        }
                        .buttonStyle(PressableStyle())
                        .storyMenu(article)
                    }
                } else {
                    ContentUnavailableView("Not available", systemImage: "calendar.badge.exclamationmark")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle(DayString.display(date, style: .abbreviated))
        .navigationBarTitleDisplayMode(.inline)
    }
}
