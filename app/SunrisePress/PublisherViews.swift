import SwiftUI
import PhotosUI

// MARK: - Publisher mode

/// What you see in publisher mode: your stories, the review queue (editor only) and the people feed.
struct PublisherRoot: View {
    @Environment(Account.self) private var account
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            MyStoriesView()
                .tabItem { Label("Write", systemImage: "square.and.pencil") }
                .tag(0)
            if account.isEditor {
                ReviewView()
                    .tabItem { Label("Review", systemImage: "checkmark.seal") }
                    .tag(1)
            }
            PeopleView()
                .tabItem { Label("People", systemImage: "person.2") }
                .tag(2)
        }
        .onChange(of: tab) { _, _ in Feedback.tap() }
    }
}

/// The small button under the logo that switches between reader and publisher.
struct ModeSwitchButton: View {
    @Environment(Account.self) private var account
    @Environment(\.palette) private var palette
    @State private var showSignIn = false
    @State private var problem: String?

    var body: some View {
        Button {
            Feedback.tap()
            if account.publisherMode {
                withAnimation(.spring(duration: 0.4)) { account.setPublisherMode(false) }
            } else if !account.isSignedIn {
                showSignIn = true
            } else if !account.canPublish {
                problem = "Writing stories isn't open to everyone yet. It will be soon."
            } else {
                Task {
                    do {
                        try await account.switchToPublisher()
                    } catch {
                        problem = error.localizedDescription
                    }
                }
            }
        } label: {
            Label(account.publisherMode ? "Back to reading" : "Write a story",
                  systemImage: account.publisherMode ? "book" : "square.and.pencil")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(palette.accent.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showSignIn) { SignInView() }
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }
}

// MARK: - Your stories

struct MyStoriesView: View {
    @Environment(Account.self) private var account
    @Environment(\.palette) private var palette

    @State private var stories: [PeopleStory] = []
    @State private var problem: String?
    @State private var path = NavigationPath()
    @State private var confirmDelete: PeopleStory?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel(text: "Publisher")
                        Logo(publisher: true)
                        ModeSwitchButton()
                    }
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)

                    Button {
                        Feedback.tap()
                        path.append(EditorRoute.new)
                    } label: {
                        Label("New story", systemImage: "plus")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))

                    Text(helpLine)
                        .font(.footnote)
                        .foregroundStyle(palette.muted)
                        .listRowBackground(Color.clear)

                    if let problem {
                        NoticeBanner(text: problem, systemImage: "wifi.exclamationmark", tint: .orange)
                            .listRowBackground(Color.clear)
                    }
                }
                .listRowSeparator(.hidden)

                if !stories.isEmpty {
                    Section("Your stories") {
                        ForEach(stories) { story in
                            Button {
                                path.append(story.canEdit ? EditorRoute.edit(story.id) : EditorRoute.view(story.id))
                            } label: {
                                PeopleStoryCard(story: story, showStatus: true)
                            }
                            .buttonStyle(PressableStyle())
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                            .swipeActions {
                                Button("Delete", role: .destructive) { confirmDelete = story }
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: EditorRoute.self) { route in
                switch route {
                case .new: StoryEditorView(storyID: nil)
                case .edit(let id): StoryEditorView(storyID: id)
                case .view(let id): PeopleStoryView(storyID: id)
                }
            }
            .refreshable { await load() }
            .task { await load() }
            .onChange(of: path.count) { _, count in
                if count == 0 { Task { await load() } }
            }
            .confirmationDialog("Delete this story?", isPresented: Binding(get: { confirmDelete != nil },
                                                                           set: { if !$0 { confirmDelete = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let story = confirmDelete { Task { await delete(story) } }
                }
            } message: {
                Text("This can't be undone.")
            }
        }
    }

    private var helpLine: String {
        if account.isEditor && !account.factCheckByClaude {
            return "You're the editor, so your stories publish straight away. Stories from other writers wait for you in Review."
        }
        if account.factCheckByClaude {
            return "Every story gets a fact check before it's published. You can send in \(account.storiesPerDay) a day."
        }
        return "The editor checks every story before it's published. You can send in \(account.storiesPerDay) a day."
    }

    private func load() async {
        do {
            stories = try await Server.shared.myStories()
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    private func delete(_ story: PeopleStory) async {
        do {
            try await Server.shared.deleteStory(story.id)
            stories.removeAll { $0.id == story.id }
        } catch {
            problem = error.localizedDescription
        }
    }
}

enum EditorRoute: Hashable {
    case new
    case edit(Int)
    case view(Int)
}

// MARK: - The writing tool

/// Write a story: title, photo and chapters. Saves by itself as you type.
struct StoryEditorView: View {
    @State var storyID: Int?

    @Environment(Account.self) private var account
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var chapters: [Chapter] = [Chapter(title: "", text: "")]
    @State private var photo: UIImage?
    @State private var hasServerPhoto = false
    @State private var photoVersion = 0
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var reviewNote = ""
    @State private var loaded = false
    @State private var saveState = ""
    @State private var saveTask: Task<Void, Never>?
    @State private var problem: String?
    @State private var confirmSend = false
    @State private var result: PeopleStory?

    private var wordCount: Int {
        chapters.reduce(0) { $0 + $1.text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !reviewNote.isEmpty {
                    NoticeBanner(text: "Not published: " + reviewNote + " Fix it and send it again.",
                                 systemImage: "xmark.octagon", tint: .orange)
                }
                if let problem {
                    NoticeBanner(text: problem, systemImage: "exclamationmark.triangle", tint: .orange)
                }

                photoPicker

                TextField("Headline", text: $title, axis: .vertical)
                    .font(palette.storyTitle)
                    .foregroundStyle(palette.ink)

                ForEach($chapters) { $chapter in
                    chapterCard($chapter)
                }

                Button {
                    withAnimation { chapters.append(Chapter(title: "", text: "")) }
                } label: {
                    Label("Add a chapter", systemImage: "plus.circle")
                }
                .disabled(chapters.count >= 30)

                Text("Tip: put **two stars** around words for bold, and *one star* for italic.")
                    .font(.footnote)
                    .foregroundStyle(palette.muted)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle(storyID == nil ? "New story" : "Edit story")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .status) {
                Text("\(wordCount) words \(saveState.isEmpty ? "" : "· " + saveState)")
                    .font(.caption)
                    .foregroundStyle(palette.muted)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(account.isEditor && !account.factCheckByClaude ? "Publish" : "Send") {
                    confirmSend = true
                }
                .bold()
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || wordCount == 0)
            }
        }
        .toolbar(.visible, for: .bottomBar)
        .task { await load() }
        .onChange(of: title) { _, _ in scheduleSave() }
        .onChange(of: chapters) { _, _ in scheduleSave() }
        .onChange(of: pickedPhoto) { _, item in
            if let item { Task { await usePhoto(item) } }
        }
        .onDisappear {
            saveTask?.cancel()
            Task { await save() }
        }
        .confirmationDialog(sendTitle, isPresented: $confirmSend, titleVisibility: .visible) {
            Button(account.isEditor && !account.factCheckByClaude ? "Publish now" : "Send for review") {
                Task { await send() }
            }
        } message: {
            Text("You can't change the story while it's being checked.")
        }
        .alert(resultTitle, isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil; dismiss() } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(result?.reviewNote ?? "")
        }
    }

    private var sendTitle: String {
        account.isEditor && !account.factCheckByClaude ? "Publish this story?" : "Send this story to be checked?"
    }

    private var resultTitle: String {
        switch result?.status {
        case "published": return "Published!"
        case "waiting": return "Sent. The editor will check it soon."
        case "rejected": return "This story didn't pass the check"
        default: return "Sent"
        }
    }

    // MARK: Pieces

    private var photoPicker: some View {
        PhotosPicker(selection: $pickedPhoto, matching: .images) {
            ZStack {
                if let photo {
                    Image(uiImage: photo).resizable().scaledToFill()
                } else if hasServerPhoto, let id = storyID {
                    ServerImage(path: "/stories/\(id)/photo", version: photoVersion, seed: "draft\(id)")
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.badge.plus").font(.title)
                        Text("Add a photo").font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(palette.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.softFill)
                }
            }
            .frame(height: 190)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: palette.corner, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func chapterCard(_ chapter: Binding<Chapter>) -> some View {
        let number = (chapters.firstIndex { $0.id == chapter.wrappedValue.id } ?? 0) + 1
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(text: "Chapter \(number)")
                Spacer()
                if chapters.count > 1 {
                    Menu {
                        Button("Move up", systemImage: "arrow.up") { move(chapter.wrappedValue.id, by: -1) }
                            .disabled(number == 1)
                        Button("Move down", systemImage: "arrow.down") { move(chapter.wrappedValue.id, by: 1) }
                            .disabled(number == chapters.count)
                        Button("Delete chapter", systemImage: "trash", role: .destructive) {
                            let id = chapter.wrappedValue.id
                            withAnimation { chapters.removeAll { $0.id == id } }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle").foregroundStyle(palette.muted)
                    }
                }
            }
            TextField("Chapter title (optional)", text: chapter.title)
                .font(.system(.headline, design: palette.titleDesign))
            TextEditor(text: chapter.text)
                .font(palette.reading)
                .frame(minHeight: 160)
                .scrollContentBackground(.hidden)
                .overlay(alignment: .topLeading) {
                    if chapter.wrappedValue.text.isEmpty {
                        Text("Write here…")
                            .font(palette.reading)
                            .foregroundStyle(palette.muted.opacity(0.7))
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
        }
        .card()
    }

    private func move(_ id: UUID, by offset: Int) {
        guard let index = chapters.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard chapters.indices.contains(target) else { return }
        withAnimation { chapters.swapAt(index, target) }
    }

    // MARK: Loading and saving

    private func load() async {
        guard !loaded else { return }
        defer { loaded = true }
        guard let storyID else { return }
        do {
            let story = try await Server.shared.story(storyID)
            title = story.title
            chapters = (story.chapters ?? []).isEmpty ? [Chapter(title: "", text: "")] : (story.chapters ?? [])
            hasServerPhoto = story.hasPhoto
            photoVersion = story.updatedAt
            reviewNote = story.status == "rejected" ? story.reviewNote : ""
            saveState = "Saved"
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Saves a second and a half after you stop typing.
    private func scheduleSave() {
        guard loaded else { return }
        saveState = "Editing…"
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await save()
        }
    }

    private func save() async {
        let isEmpty = title.trimmingCharacters(in: .whitespaces).isEmpty && wordCount == 0 && photo == nil
        if storyID == nil && isEmpty { return }
        saveState = "Saving…"
        do {
            if let storyID {
                _ = try await Server.shared.saveStory(storyID, title: title, chapters: chapters)
            } else {
                storyID = try await Server.shared.createStory(title: title, chapters: chapters).id
            }
            saveState = "Saved"
            problem = nil
        } catch {
            saveState = "Not saved"
            problem = error.localizedDescription
        }
    }

    private func usePhoto(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let jpeg = PhotoPrep.jpeg(from: data) else {
            problem = "That photo couldn't be used. Please try another one."
            return
        }
        photo = UIImage(data: jpeg)
        if storyID == nil { await save() }
        guard let storyID else { return }
        do {
            try await Server.shared.uploadStoryPhoto(storyID, jpeg: jpeg)
            hasServerPhoto = true
            saveState = "Saved"
        } catch {
            problem = error.localizedDescription
        }
    }

    private func send() async {
        saveTask?.cancel()
        await save()
        guard let storyID else { return }
        do {
            result = try await Server.shared.submitStory(storyID)
            Feedback.success()
        } catch {
            problem = error.localizedDescription
        }
    }
}

// MARK: - The editor's review queue

struct ReviewView: View {
    @Environment(\.palette) private var palette
    @State private var stories: [PeopleStory] = []
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionLabel(text: "Editor")
                        Text("Review")
                            .font(palette.logo)
                            .foregroundStyle(palette.ink)
                        Text("New stories from writers, and stories hidden after reports. Read each one, then publish or reject it.")
                            .font(.subheadline)
                            .foregroundStyle(palette.muted)
                    }
                    .padding(.top, 12)

                    if let problem {
                        NoticeBanner(text: problem, systemImage: "wifi.exclamationmark", tint: .orange)
                    }
                    if stories.isEmpty {
                        ContentUnavailableView("All checked", systemImage: "checkmark.seal",
                                               description: Text("Nothing is waiting for you."))
                            .padding(.top, 30)
                    }
                    ForEach(stories) { story in
                        NavigationLink(value: story) {
                            PeopleStoryCard(story: story, showStatus: true)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .background(palette.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: PeopleStory.self) { story in
                PeopleStoryView(storyID: story.id, reviewing: true, reports: story.reports ?? []) {
                    Task { await load() }
                }
            }
            .refreshable { await load() }
            .task { await load() }
        }
    }

    private func load() async {
        do {
            stories = try await Server.shared.reviewQueue()
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}
