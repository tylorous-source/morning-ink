import SwiftUI

/// The Settings tab.
struct SettingsView: View {
    @Environment(NewsStore.self) private var store
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette

    @AppStorage("style") private var style = AppStyle.clean.rawValue
    @AppStorage("appearance") private var appearance = AppAppearance.system.rawValue
    @AppStorage("readingSize") private var readingSize = ReadingSize.normal.rawValue
    @AppStorage("reminderOn") private var reminderOn = false
    @AppStorage("reminderMinutes") private var reminderMinutes = 20 * 60  // 8:00 pm
    @AppStorage("soundsOn") private var soundsOn = true
    @AppStorage("hapticsOn") private var hapticsOn = true
    @AppStorage("hasSeenTour") private var hasSeenTour = false
    @State private var message: String?
    @State private var alertsMessage: String?

    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: reminderMinutes / 60,
                                  minute: reminderMinutes % 60,
                                  second: 0, of: Date()) ?? Date()
        } set: { newValue in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            reminderMinutes = (parts.hour ?? 20) * 60 + (parts.minute ?? 0)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if Server.shared.isConfigured {
                    AccountSection()
                }
                lookSection
                reminderSection
                alertsSection
                topicsSection
                feelSection
                aboutSection
            }
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("Settings")
            .onChange(of: reminderOn) { _, _ in Task { await applyReminder() } }
            .onChange(of: reminderMinutes) { _, _ in Task { await applyReminder() } }
        }
    }

    // MARK: Look

    private var lookSection: some View {
        Section {
            Picker(selection: $appearance) {
                ForEach(AppAppearance.allCases) { option in
                    Text(option.title).tag(option.rawValue)
                }
            } label: {
                Label("Light or dark", systemImage: "circle.lefthalf.filled")
            }

            Picker(selection: $style) {
                ForEach(AppStyle.allCases) { option in
                    Text(option.title).tag(option.rawValue)
                }
            } label: {
                Label("Style", systemImage: "paintpalette")
            }

            Picker(selection: $readingSize) {
                ForEach(ReadingSize.allCases) { option in
                    Text(option.title).tag(option.rawValue)
                }
            } label: {
                Label("Story text size", systemImage: "textformat.size")
            }
        } header: {
            Text("Look")
        }
        .listRowBackground(palette.card)
    }

    // MARK: Reminder

    private var reminderSection: some View {
        Section {
            Toggle(isOn: $reminderOn) {
                Label("Daily reminder", systemImage: "bell.badge")
            }
            if reminderOn {
                DatePicker(selection: reminderTime, displayedComponents: .hourAndMinute) {
                    Label("Time", systemImage: "clock")
                }
            }
            if let message {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Reminder")
        } footer: {
            Text("A plain notification. When the day's news is already on your phone, it shows the top story's headline, word for word. It comes from this iPhone, so no server is needed.")
        }
        .listRowBackground(palette.card)
    }

    // MARK: Topic alerts

    private var alertsSection: some View {
        Section {
            if store.allTopics.isEmpty {
                Text("Topics appear here once stories have loaded.")
                    .font(.footnote)
                    .foregroundStyle(palette.muted)
            }
            ForEach(store.allTopics, id: \.self) { topic in
                Toggle(isOn: Binding(
                    get: { library.isFollowed(topic) },
                    set: { on in Task { await follow(topic, on) } }
                )) {
                    Label(topic, systemImage: TopicChip.symbol(for: topic))
                }
            }
            if let alertsMessage {
                Label(alertsMessage, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Alerts for topics")
        } footer: {
            Text("Get a notification with the headline when a new story arrives in a topic you switch on. Your iPhone checks for news in the background a few times a day, so an alert can come a few hours after the story is out.")
        }
        .listRowBackground(palette.card)
    }

    private func follow(_ topic: String, _ on: Bool) async {
        let allowed = on ? await TopicAlerts.askPermission() : true
        if !allowed {
            alertsMessage = "Notifications are off for Sunrise Press. To allow them, open the iPhone's Settings app, tap Notifications, then Sunrise Press."
            return
        }
        alertsMessage = nil
        library.setFollowed(topic, on)
        // Stories already in today's edition don't need an alert.
        await TopicAlerts.check(store.edition, library: library, notify: false)
    }

    // MARK: Topics

    private var topicsSection: some View {
        Section {
            if store.allTopics.isEmpty {
                Text("Topics appear here once stories have loaded.")
                    .font(.footnote)
                    .foregroundStyle(palette.muted)
            }
            ForEach(store.allTopics, id: \.self) { topic in
                Toggle(topic, isOn: Binding(
                    get: { !library.isHidden(topic) },
                    set: { library.setHidden(topic, !$0) }
                ))
            }
        } header: {
            Text("Topics to show")
        } footer: {
            Text("Switch off a topic to hide its stories everywhere in the app.")
        }
        .listRowBackground(palette.card)
    }

    // MARK: Sounds and haptics

    private var feelSection: some View {
        Section {
            Toggle(isOn: $soundsOn) {
                Label("Sounds", systemImage: "speaker.wave.2")
            }
            Toggle(isOn: $hapticsOn) {
                Label("Haptics (little taps)", systemImage: "hand.tap")
            }
        } header: {
            Text("Sounds and haptics")
        }
        .listRowBackground(palette.card)
    }

    // MARK: About

    private var aboutSection: some View {
        Section {
            Button {
                hasSeenTour = false
            } label: {
                Label("Show the welcome tour again", systemImage: "sparkles")
            }
            if let url = store.baseURL {
                Label {
                    Text(url.host() ?? url.absoluteString)
                        .font(.footnote)
                        .foregroundStyle(palette.muted)
                } icon: {
                    Image(systemName: "globe")
                }
            }
            VStack(spacing: 4) {
                Logo(big: false)
                Text("Version 2.2")
                    .font(.caption)
                    .foregroundStyle(palette.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
        } header: {
            Text("About")
        }
        .listRowBackground(palette.card)
    }

    private func applyReminder() async {
        guard reminderOn else {
            await Reminder.cancelAll()
            message = nil
            return
        }
        if await Reminder.update(store: store, library: library) {
            message = nil
        } else {
            reminderOn = false
            message = "Notifications are off for Sunrise Press. To allow them, open the iPhone's Settings app, tap Notifications, then Sunrise Press."
        }
    }
}
