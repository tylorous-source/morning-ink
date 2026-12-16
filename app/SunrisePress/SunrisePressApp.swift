import SwiftUI
import UserNotifications

@main
struct SunrisePressApp: App {
    @State private var store = NewsStore()
    @State private var library = Library()
    @State private var account = Account()
    @State private var likes = PublicLikes()
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("style") private var style = AppStyle.clean.rawValue
    @AppStorage("appearance") private var appearance = AppAppearance.system.rawValue

    init() {
        // Lets the reminder show even if the app happens to be open.
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(library)
                .environment(account)
                .environment(likes)
                .environment(\.palette, Palette.forStyle(AppStyle(rawValue: style) ?? .clean))
                .preferredColorScheme((AppAppearance(rawValue: appearance) ?? .system).colorScheme)
                .tint(Palette.forStyle(AppStyle(rawValue: style) ?? .clean).accent)
                .onChange(of: scenePhase) { _, phase in
                    // Check for new stories each time you come back to the app.
                    if phase == .active {
                        Task { await store.load() }
                        Task { await account.refresh() }
                    }
                }
        }
    }
}

/// Shows the reader tabs, or the publisher screens in publisher mode.
struct RootView: View {
    @Environment(Account.self) private var account

    var body: some View {
        ZStack {
            if account.publisherMode && account.canPublish {
                PublisherRoot()
                    .transition(.opacity)
            } else {
                ReaderRoot()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: account.publisherMode)
        .task { await account.refresh() }
    }
}

/// The reader's tabs along the bottom.
struct ReaderRoot: View {
    @Environment(NewsStore.self) private var store
    @Environment(Library.self) private var library
    @AppStorage("hasSeenTour") private var hasSeenTour = false
    @AppStorage("reminderOn") private var reminderOn = false
    @AppStorage("reminderMinutes") private var reminderMinutes = 20 * 60
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            HomeView()
                .tabItem { Label("Home", systemImage: "sunrise") }
                .tag(0)
            if Server.shared.isConfigured {
                PeopleView()
                    .tabItem { Label("People", systemImage: "person.2") }
                    .tag(4)
            }
            SearchView()
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
                .tag(1)
            SavedView()
                .tabItem { Label("Saved", systemImage: "bookmark") }
                .tag(2)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(3)
        }
        .onChange(of: tab) { _, _ in Feedback.tap() }
        .task {
            await store.load()
            await refreshReminders()
            await store.loadArchive()
        }
        .onChange(of: store.edition?.date) { _, _ in
            Task { await refreshReminders() }
        }
        .fullScreenCover(isPresented: Binding(get: { !hasSeenTour }, set: { hasSeenTour = !$0 })) {
            WelcomeTour { hasSeenTour = true }
        }
    }

    /// Keeps the next two weeks of reminders set, with a hint about the newest top story.
    private func refreshReminders() async {
        guard reminderOn else { return }
        let top = store.edition.flatMap { library.visible($0.articles).first }
        let hint = (top != nil && !library.isRead(top!)) ? top : nil
        await Reminder.schedule(atMinutes: reminderMinutes, hintFrom: hint)
    }
}
