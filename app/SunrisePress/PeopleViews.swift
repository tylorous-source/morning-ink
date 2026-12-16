import SwiftUI

// MARK: - Pictures from the server

/// A picture from the Sunrise Press server, with the soft sunrise placeholder while it loads.
struct ServerImage: View {
    let path: String
    var version = 0
    var seed = "people"

    @State private var image: UIImage?

    var body: some View {
        Rectangle()
            .fill(Color.clear)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    BlurryPlaceholder(seed: seed)
                }
            }
            .clipped()
            .task(id: "\(path)#\(version)") {
                image = await Server.shared.image(path, version: version)
            }
    }
}

/// A round profile picture, or the first letter of the name.
struct Avatar: View {
    @Environment(\.palette) private var palette
    let userID: Int
    let name: String
    let hasPhoto: Bool
    var size: CGFloat = 32
    var version = 0

    var body: some View {
        Group {
            if hasPhoto {
                ServerImage(path: "/users/\(userID)/photo", version: version, seed: name)
            } else {
                Text(String(name.prefix(1)).uppercased())
                    .font(.system(size: size * 0.45, weight: .bold, design: palette.titleDesign))
                    .foregroundStyle(palette.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.accent.opacity(0.15))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(palette.cardBorder, lineWidth: 0.5))
    }
}

/// "♥ 12" next to a heart.
struct LikeCount: View {
    @Environment(\.palette) private var palette
    let count: Int
    let liked: Bool

    var body: some View {
        Label("\(count)", systemImage: liked ? "heart.fill" : "heart")
            .font(.caption)
            .foregroundStyle(liked ? Color.pink : palette.muted)
            .labelStyle(.titleAndIcon)
    }
}

// MARK: - The "From the people" tab

struct PeopleView: View {
    @Environment(Account.self) private var account
    @Environment(PublicLikes.self) private var likes
    @Environment(\.palette) private var palette

    @State private var stories: [PeopleStory] = []
    @State private var problem: String?
    @State private var loading = false
    @State private var showSignIn = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionLabel(text: "By the people, for the people")
                        Text("From the people")
                            .font(palette.logo)
                            .foregroundStyle(palette.ink)
                        Text("Stories written by Sunrise Press readers. Each one is checked before it's published.")
                            .font(.subheadline)
                            .foregroundStyle(palette.muted)
                    }
                    .padding(.top, 12)

                    if let problem {
                        NoticeBanner(text: problem, systemImage: "wifi.exclamationmark", tint: .orange)
                    }
                    if !account.isSignedIn {
                        Button { showSignIn = true } label: {
                            NoticeBanner(text: "Sign in to like and report stories.", systemImage: "person.crop.circle")
                        }
                        .buttonStyle(.plain)
                    }

                    if stories.isEmpty && loading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                    } else if stories.isEmpty {
                        ContentUnavailableView("No stories yet", systemImage: "person.2",
                                               description: Text("Stories from readers will appear here."))
                            .padding(.top, 30)
                    }

                    ForEach(stories) { story in
                        NavigationLink(value: story) {
                            PeopleStoryCard(story: story,
                                            likeCount: likes.count(story.item),
                                            liked: likes.isLiked(story.item))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .background(palette.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: PeopleStory.self) { story in
                PeopleStoryView(storyID: story.id)
            }
            .refreshable { await load() }
            .task { await load() }
            .sheet(isPresented: $showSignIn) { SignInView() }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            stories = try await Server.shared.peopleFeed()
            problem = nil
            await likes.load(stories.map(\.item))
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// A card in the "From the people" list.
struct PeopleStoryCard: View {
    @Environment(\.palette) private var palette
    let story: PeopleStory
    var likeCount = 0
    var liked = false
    var showStatus = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if story.hasPhoto {
                ServerImage(path: "/stories/\(story.id)/photo", version: story.updatedAt, seed: story.item)
                    .frame(height: 170)
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Avatar(userID: story.authorId, name: story.authorName, hasPhoto: story.authorHasPhoto, size: 24)
                    Text(story.authorName)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.ink)
                    if let date = story.publishedDate {
                        Text("·").foregroundStyle(palette.muted)
                        Text(date, format: .relative(presentation: .named))
                            .font(.footnote)
                            .foregroundStyle(palette.muted)
                    }
                    Spacer(minLength: 0)
                }
                .lineLimit(1)
                Text(story.title.isEmpty ? "Untitled story" : story.title)
                    .font(palette.cardTitle)
                    .foregroundStyle(palette.ink)
                    .multilineTextAlignment(.leading)
                if let preview = story.preview, !preview.isEmpty {
                    Text(preview)
                        .font(.subheadline)
                        .foregroundStyle(palette.muted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                HStack(spacing: 12) {
                    if showStatus {
                        Label(story.statusTitle, systemImage: story.statusSymbol)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(story.status == "published" ? palette.accent : palette.muted)
                    } else {
                        LikeCount(count: likeCount, liked: liked)
                    }
                    Label("\(story.readingMinutes) min read", systemImage: "clock")
                        .font(.caption)
                        .foregroundStyle(palette.muted)
                    if story.chapterCount > 1 {
                        Label("\(story.chapterCount) chapters", systemImage: "list.number")
                            .font(.caption)
                            .foregroundStyle(palette.muted)
                    }
                }
                .labelStyle(.titleAndIcon)
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.card)
        .clipShape(RoundedRectangle(cornerRadius: palette.corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: palette.corner, style: .continuous)
                .strokeBorder(palette.cardBorder, lineWidth: 0.5)
        )
    }
}

// MARK: - Reading one story

/// One reader-written story. The editor also gets Publish / Reject / Hide buttons here.
struct PeopleStoryView: View {
    let storyID: Int
    var reviewing = false
    var reports: [StoryReport] = []
    var onReviewed: (() -> Void)? = nil

    @Environment(Account.self) private var account
    @Environment(PublicLikes.self) private var likes
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @AppStorage("readingSize") private var readingSize = ReadingSize.normal.rawValue

    @State private var story: PeopleStory?
    @State private var problem: String?
    @State private var showSignIn = false
    @State private var showReport = false
    @State private var thanks: String?
    @State private var askRejectNote = false
    @State private var rejectNote = ""
    @State private var working = false

    var body: some View {
        ScrollView {
            if let story {
                content(story)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 40)
                    .dynamicTypeSize((ReadingSize(rawValue: readingSize) ?? .normal).dynamicType)
            } else if let problem {
                ContentUnavailableView("Can't open this story", systemImage: "exclamationmark.triangle",
                                       description: Text(problem))
                    .padding(.top, 60)
            } else {
                ProgressView().padding(.top, 80)
            }
        }
        .scrollIndicators(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(palette.background, for: .navigationBar)
        .toolbar { toolbar }
        .safeAreaInset(edge: .bottom) {
            if reviewing, story != nil { reviewBar }
        }
        .task { await load() }
        .sheet(isPresented: $showSignIn) { SignInView() }
        .confirmationDialog("Why are you reporting this story?", isPresented: $showReport, titleVisibility: .visible) {
            ForEach(["It isn't true", "It's hateful or bullying", "It's about a private person", "It's spam"], id: \.self) { reason in
                Button(reason) { Task { await report(reason) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Stories are hidden after several reports, then checked again.")
        }
        .alert("Not published", isPresented: $askRejectNote) {
            TextField("A short note for the writer", text: $rejectNote)
            Button("Reject", role: .destructive) { Task { await decide("reject", note: rejectNote) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The writer sees this note and can fix the story and send it again.")
        }
        .alert(thanks ?? "", isPresented: Binding(get: { thanks != nil }, set: { if !$0 { thanks = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func content(_ story: PeopleStory) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            if story.hasPhoto {
                ServerImage(path: "/stories/\(story.id)/photo", version: story.updatedAt, seed: story.item)
                    .frame(height: 230)
                    .clipShape(RoundedRectangle(cornerRadius: palette.corner, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 12) {
                Label("FROM THE PEOPLE", systemImage: "person.2.fill")
                    .font(palette.label)
                    .tracking(0.6)
                    .foregroundStyle(palette.accent)
                Text(story.title.isEmpty ? "Untitled story" : story.title)
                    .font(palette.storyTitle)
                    .foregroundStyle(palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Avatar(userID: story.authorId, name: story.authorName, hasPhoto: story.authorHasPhoto, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(story.authorName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.ink)
                        HStack(spacing: 6) {
                            if let date = story.publishedDate {
                                Text(date, format: .dateTime.day().month().year())
                            }
                            Text("\(story.readingMinutes) min read")
                        }
                        .font(.caption)
                        .foregroundStyle(palette.muted)
                    }
                }
            }

            if story.status != "published" {
                NoticeBanner(text: statusLine(story), systemImage: story.statusSymbol, tint: .orange)
            }
            if reviewing, !reports.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel(text: "Reports (\(reports.count))")
                    ForEach(Array(reports.enumerated()), id: \.offset) { _, report in
                        Text("• " + (report.reason.isEmpty ? "No reason given" : report.reason))
                            .font(.footnote)
                            .foregroundStyle(palette.ink)
                    }
                }
                .card()
            }

            ForEach(story.chapters ?? []) { chapter in
                VStack(alignment: .leading, spacing: 10) {
                    if !chapter.title.isEmpty {
                        Text(chapter.title)
                            .font(.system(.title3, design: palette.titleDesign).weight(.semibold))
                            .foregroundStyle(palette.ink)
                    }
                    ForEach(Array(paragraphs(chapter.text).enumerated()), id: \.offset) { _, paragraph in
                        Text(StoryText.styled(paragraph))
                            .font(palette.reading)
                            .foregroundStyle(palette.ink)
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if !reviewing && story.status == "published" && story.authorId != account.user?.id {
                Button {
                    if account.isSignedIn { showReport = true } else { showSignIn = true }
                } label: {
                    Label("Report this story", systemImage: "flag")
                        .font(.footnote)
                        .foregroundStyle(palette.muted)
                }
                .padding(.top, 10)
            }
        }
    }

    private func statusLine(_ story: PeopleStory) -> String {
        story.reviewNote.isEmpty ? story.statusTitle : story.statusTitle + ": " + story.reviewNote
    }

    private func paragraphs(_ text: String) -> [String] {
        text.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if let story, story.status == "published" {
                Button {
                    guard account.isSignedIn else { showSignIn = true; return }
                    Feedback.success()
                    let liked = !likes.isLiked(story.item)
                    Task { try? await likes.set(story.item, liked: liked) }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: likes.isLiked(story.item) ? "heart.fill" : "heart")
                            .contentTransition(.symbolEffect(.replace))
                        if likes.count(story.item) > 0 {
                            Text("\(likes.count(story.item))").font(.footnote.monospacedDigit())
                        }
                    }
                    .foregroundStyle(likes.isLiked(story.item) ? Color.pink : palette.ink)
                }
                .accessibilityLabel(likes.isLiked(story.item) ? "Unlike" : "Like")
            }
        }
    }

    private var reviewBar: some View {
        HStack(spacing: 10) {
            Button { Task { await decide("publish", note: "") } } label: {
                Label("Publish", systemImage: "checkmark").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            Button { rejectNote = ""; askRejectNote = true } label: {
                Label("Reject", systemImage: "xmark").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            if story?.status == "published" || story?.status == "waiting" {
                Button { Task { await decide("hide", note: "Hidden by the editor.") } } label: {
                    Label("Hide", systemImage: "eye.slash").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .controlSize(.large)
        .disabled(working)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func load() async {
        do {
            let loaded = try await Server.shared.story(storyID)
            story = loaded
            problem = nil
            if loaded.status == "published" { await likes.load([loaded.item]) }
        } catch {
            problem = error.localizedDescription
        }
    }

    private func report(_ reason: String) async {
        do {
            try await Server.shared.reportStory(storyID, reason: reason)
            thanks = "Thanks for telling us. We'll take a look."
        } catch {
            thanks = error.localizedDescription
        }
    }

    private func decide(_ decision: String, note: String) async {
        working = true
        defer { working = false }
        do {
            story = try await Server.shared.review(storyID, decision: decision, note: note)
            Feedback.success()
            onReviewed?()
            dismiss()
        } catch {
            thanks = error.localizedDescription
        }
    }
}

/// Turns **bold** and *italic* into styled text.
enum StoryText {
    static func styled(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

// MARK: - Sign in

struct SignInView: View {
    @Environment(Account.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var creating = false
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var problem: String?
    @State private var working = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("", selection: $creating) {
                        Text("Sign in").tag(false)
                        Text("Create account").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                }
                Section {
                    if creating {
                        TextField("Your name", text: $name)
                            .textContentType(.name)
                    }
                    TextField("Email", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField(creating ? "Password (8 or more characters)" : "Password", text: $password)
                        .textContentType(creating ? .newPassword : .password)
                } footer: {
                    if let problem {
                        Text(problem).foregroundStyle(.red)
                    } else if creating {
                        Text("Your name and picture are shown on stories you write. Your email is never shown.")
                    }
                }
                .listRowBackground(palette.card)

                Section {
                    Button {
                        Task { await go() }
                    } label: {
                        HStack {
                            Spacer()
                            if working { ProgressView() } else {
                                Text(creating ? "Create account" : "Sign in").bold()
                            }
                            Spacer()
                        }
                    }
                    .disabled(working || email.isEmpty || password.isEmpty || (creating && name.isEmpty))
                }
                .listRowBackground(palette.card)
            }
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(creating ? "Create account" : "Sign in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func go() async {
        working = true
        defer { working = false }
        do {
            if creating {
                try await account.signUp(name: name, email: email, password: password)
            } else {
                try await account.signIn(email: email, password: password)
            }
            Feedback.success()
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
