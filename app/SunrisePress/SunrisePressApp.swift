import SwiftUI
import UserNotifications
import BackgroundTasks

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
                    // Ask iOS to let us check for news while the app is closed.
                    if phase == .background {
                        BackgroundCheck.scheduleNext()
                    }
                }
        }
        // iOS wakes the app now and then (it decides when) to look for news.
        .backgroundTask(.appRefresh(BackgroundCheck.identifier)) {
            await checkInBackground()
        }
    }

    /// Downloads the newest edition, alerts you about followed topics, and
    /// puts the real top headline into tonight's reminder.
    private func checkInBackground() async {
        BackgroundCheck.scheduleNext()
        await store.load()
        guard store.origin == .live else { return }
        await TopicAlerts.check(store.edition, library: library, notify: true)
        await Reminder.update(store: store, library: library)
    }
}

/// Asks iOS for background time to check the news. iOS decides the exact
/// moment, based on battery and how often you use the app.
enum BackgroundCheck {
    /// Must match BGTaskSchedulerPermittedIdentifiers in SunrisePress-Info.plist.
    static let identifier = "app.sunrisepress.refresh"

    static func scheduleNext() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date().addingTimeInterval(2 * 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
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
            Task {
                await refreshReminders()
                // You're in the app, so new stories in followed topics are
                // already in front of you: no alert needed for them later.
                await TopicAlerts.check(store.edition, library: library, notify: false)
            }
        }
        .fullScreenCover(isPresented: Binding(get: { !hasSeenTour }, set: { hasSeenTour = !$0 })) {
            WelcomeTour { hasSeenTour = true }
        }
    }

    private func refreshReminders() async {
        await Reminder.update(store: store, library: library)
    }
}
