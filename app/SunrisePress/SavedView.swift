import SwiftUI

/// The Saved tab: stories you bookmarked, and stories you liked.
struct SavedView: View {
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette

    enum Shelf { case saved, liked }
    @State private var shelf: Shelf = .saved

    private var articles: [Article] {
        shelf == .saved ? library.saved : library.liked
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Show", selection: $shelf) {
                        Text("Saved").tag(Shelf.saved)
                        Text("Liked").tag(Shelf.liked)
                    }
                    .pickerStyle(.segmented)
                    .padding(.top, 4)

                    if articles.isEmpty {
                        ContentUnavailableView(
                            shelf == .saved ? "Nothing saved yet" : "Nothing liked yet",
                            systemImage: shelf == .saved ? "bookmark" : "heart",
                            description: Text(shelf == .saved
                                              ? "Tap the bookmark on a story to keep it here, even offline."
                                              : "Tap the heart on a story you enjoyed."))
                            .padding(.top, 40)
                    } else {
                        ForEach(articles) { article in
                            NavigationLink(value: article) {
                                StoryCard(article: article, isRead: library.isRead(article))
                            }
                            .buttonStyle(PressableStyle())
                            .contextMenu {
                                Button(role: .destructive) {
                                    if shelf == .saved { library.toggleSaved(article) } else { library.toggleLiked(article) }
                                } label: {
                                    Label(shelf == .saved ? "Remove from Saved" : "Unlike", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("Saved")
            .navigationDestination(for: Article.self) { article in
                StoryView(article: article)
            }
        }
    }
}
