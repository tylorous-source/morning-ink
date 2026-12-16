import SwiftUI

/// One story, with a Summary / Full switch. Opens on the summary.
struct StoryView: View {
    let article: Article

    @Environment(NewsStore.self) private var store
    @Environment(Library.self) private var library
    @Environment(Account.self) private var account
    @Environment(PublicLikes.self) private var likes
    @Environment(\.palette) private var palette
    @AppStorage("readingSize") private var readingSize = ReadingSize.normal.rawValue

    enum Mode { case summary, full }
    @State private var mode: Mode = .summary
    @State private var selectedWord: BlueWord?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                StoryImage(article: article)
                    .frame(height: 230)
                    .clipShape(RoundedRectangle(cornerRadius: palette.corner, style: .continuous))

                header

                Picker("Show", selection: $mode.animation(.easeInOut(duration: 0.2))) {
                    Text("Summary · \(article.summaryReadMinutes) min").tag(Mode.summary)
                    Text(article.fullText ? "Full · \(article.fullReadMinutes) min" : "Excerpt").tag(Mode.full)
                }
                .pickerStyle(.segmented)

                Group {
                    if mode == .summary {
                        summaryPart
                    } else {
                        fullPart
                    }
                }
                .tint(palette.blueWord)

                originalLink
                shareRow
                legend
                relatedPart
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 40)
            .dynamicTypeSize((ReadingSize(rawValue: readingSize) ?? .normal).dynamicType)
        }
        .scrollIndicators(.hidden)
        // The story goes soft and blurry behind the word-meaning card.
        .blur(radius: selectedWord == nil ? 0 : 8)
        .animation(.easeInOut(duration: 0.25), value: selectedWord)
        .background(palette.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(palette.background, for: .navigationBar)
        .toolbar { toolbarButtons }
        .onAppear { library.markRead(article) }
        .task { await likes.load([PublicLikes.item(for: article)]) }
        // Catches taps on blue words. Other links open in Safari as usual.
        .environment(\.openURL, OpenURLAction { url in
            if let word = Highlighter.blueWord(for: url, in: article) {
                Feedback.tap()
                selectedWord = word
                return .handled
            }
            return .systemAction
        })
        .sheet(item: $selectedWord) { word in
            DefinitionSheet(word: word)
                .presentationDetents([.height(260), .medium])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
        }
    }

    // MARK: Toolbar: text size, like, save, share

    @ToolbarContentBuilder
    private var toolbarButtons: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu {
                Picker("Text size", selection: $readingSize) {
                    ForEach(ReadingSize.allCases) { size in
                        Text(size.title).tag(size.rawValue)
                    }
                }
            } label: {
                Image(systemName: "textformat.size")
            }
            .accessibilityLabel("Text size")

            Button {
                Feedback.success()
                withAnimation(.spring(duration: 0.3)) { library.toggleLiked(article) }
                // Your like also counts in the public total once you're signed in.
                if account.isSignedIn {
                    let liked = library.isLiked(article)
                    Task { try? await likes.set(PublicLikes.item(for: article), liked: liked) }
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: library.isLiked(article) ? "heart.fill" : "heart")
                        .contentTransition(.symbolEffect(.replace))
                    let count = likes.count(PublicLikes.item(for: article))
                    if count > 0 {
                        Text("\(count)").font(.footnote.monospacedDigit())
                    }
                }
                .foregroundStyle(library.isLiked(article) ? Color.pink : palette.ink)
            }
            .accessibilityLabel(library.isLiked(article) ? "Unlike" : "Like")

            Button {
                Feedback.success()
                withAnimation(.spring(duration: 0.3)) { library.toggleSaved(article) }
            } label: {
                Image(systemName: library.isSaved(article) ? "bookmark.fill" : "bookmark")
                    .foregroundStyle(library.isSaved(article) ? palette.accent : palette.ink)
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(library.isSaved(article) ? "Remove from Saved" : "Save")

            ShareStoryButton(article: article) {
                Image(systemName: "square.and.arrow.up")
                    .foregroundStyle(palette.ink)
            }
            .accessibilityLabel("Share")
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            SourceTag(article: article)
            Text(article.title)
                .font(palette.storyTitle)
                .foregroundStyle(palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                if let byline = article.byline, !byline.isEmpty {
                    Label(byline, systemImage: "person")
                        .lineLimit(1)
                }
                ReadingTime(article: article)
            }
            .font(.footnote)
            .foregroundStyle(palette.muted)
        }
    }

    // MARK: Summary

    private var summaryPart: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 14) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(palette.accent)
                    .frame(width: 4)
                VStack(alignment: .leading, spacing: 8) {
                    Label("THE CORE IDEA", systemImage: "lightbulb")
                        .font(palette.label)
                        .tracking(0.6)
                        .foregroundStyle(palette.muted)
                    Text(Highlighter.text(article.coreIdea, for: article, yellow: false, palette: palette))
                        .font(.system(.title3, design: palette.readingDesign).weight(.medium))
                        .foregroundStyle(palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .card(padding: 18)

            SectionLabel(text: "In short")
                .padding(.bottom, -10)
            Text(Highlighter.text(article.summary, for: article, yellow: false, palette: palette))
                .font(palette.reading)
                .foregroundStyle(palette.ink)
                .lineSpacing(6)

            if !article.yellowParts.isEmpty {
                SectionLabel(text: "Key sentences")
                    .padding(.bottom, -10)
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(article.yellowParts, id: \.self) { part in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "quote.opening")
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(palette.yellowBar)
                                .padding(.top, 3)
                            Text(Highlighter.text(part, for: article, yellow: true, palette: palette))
                                .font(.system(.callout, design: palette.readingDesign))
                                .foregroundStyle(palette.ink)
                                .lineSpacing(4)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .card(padding: 14)
                    }
                }
            }
        }
    }

    // MARK: Full text

    private var fullPart: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Array(article.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                Text(Highlighter.text(paragraph, for: article, yellow: true, palette: palette))
                    .font(palette.reading)
                    .foregroundStyle(palette.ink)
                    .lineSpacing(7)
            }
            if !article.fullText {
                NoticeBanner(text: "\(article.sourceName) only shares a short excerpt. Tap the button below to read the whole article.",
                             systemImage: "text.quote")
            }
        }
    }

    // MARK: Bottom

    @ViewBuilder
    private var originalLink: some View {
        if let link = article.link {
            if article.fullText {
                Link(destination: link) {
                    Label("Open on \(article.sourceName)", systemImage: "arrow.up.right")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(palette.muted)
                }
            } else {
                Link(destination: link) {
                    HStack {
                        Text("Read full article")
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(palette.accent, in: Capsule())
                }
            }
        }
    }

    /// A clear Share button at the end of the story, where people decide to pass it on.
    private var shareRow: some View {
        ShareStoryButton(article: article) {
            Label("Share this story", systemImage: "square.and.arrow.up")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(palette.accent.opacity(0.12), in: Capsule())
        }
    }

    private var legend: some View {
        HStack(spacing: 18) {
            HStack(spacing: 6) {
                Text("Blue")
                    .foregroundStyle(palette.blueWord)
                    .fontWeight(.semibold)
                Text("tap for meaning")
            }
            HStack(spacing: 6) {
                Text("Yellow")
                    .fontWeight(.semibold)
                    .padding(.horizontal, 4)
                    .background(palette.yellow.opacity(0.8), in: RoundedRectangle(cornerRadius: 3))
                Text("key sentence")
            }
        }
        .font(.caption)
        .foregroundStyle(palette.muted)
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    @ViewBuilder
    private var relatedPart: some View {
        let related = library.visible(store.related(to: article))
        if !related.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(text: "Related stories")
                ForEach(related) { other in
                    NavigationLink(value: other) {
                        StoryCard(article: other, isRead: library.isRead(other))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(.top, 12)
        }
    }
}

/// The card that slides up when you tap a blue word.
struct DefinitionSheet: View {
    let word: BlueWord
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Label("MEANING", systemImage: "character.book.closed")
                    .font(palette.label)
                    .tracking(0.6)
                    .foregroundStyle(palette.muted)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.muted)
                        .frame(width: 30, height: 30)
                        .background(palette.softFill, in: Circle())
                }
                .accessibilityLabel("Close")
            }
            Text(word.word)
                .font(.system(.title, design: palette.titleDesign).weight(.bold))
                .foregroundStyle(palette.blueWord)
            Text(word.definition)
                .font(.system(.title3, design: palette.readingDesign))
                .foregroundStyle(palette.ink)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.card.ignoresSafeArea())
    }
}
