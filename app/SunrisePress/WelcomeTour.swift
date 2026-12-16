import SwiftUI

/// A short welcome tour, shown the first time the app opens.
struct WelcomeTour: View {
    let done: () -> Void
    @Environment(\.palette) private var palette
    @State private var page = 0

    private struct Page {
        let symbol: String
        let title: String
        let text: String
    }

    private static let pages = [
        Page(symbol: "sunrise.fill",
             title: "Welcome to Sunrise Press",
             text: "A fresh edition every morning: the day's top stories, explained simply."),
        Page(symbol: "lightbulb.fill",
             title: "Short or long, you choose",
             text: "Each story opens on its core idea and a short summary. Switch to the full article any time."),
        Page(symbol: "highlighter",
             title: "Blue and yellow",
             text: "Tap a blue word to see what it means. Yellow marks the most important sentences."),
        Page(symbol: "bookmark.fill",
             title: "Keep what you like",
             text: "Save stories for later, like your favourites, and keep your reading streak going."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Skip") { finish() }
                    .foregroundStyle(palette.muted)
                    .padding()
            }

            TabView(selection: $page) {
                ForEach(Self.pages.indices, id: \.self) { index in
                    let item = Self.pages[index]
                    VStack(spacing: 24) {
                        Spacer()
                        Image(systemName: item.symbol)
                            .font(.system(size: 72))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(palette.accent)
                            .frame(width: 150, height: 150)
                            .background(palette.accent.opacity(0.12), in: Circle())
                            .background {
                                // A soft glow behind the circle.
                                Circle()
                                    .fill(RadialGradient(colors: [palette.accent.opacity(0.30), .clear],
                                                         center: .center, startRadius: 60, endRadius: 150))
                                    .frame(width: 300, height: 300)
                                    .blur(radius: 20)
                            }
                        Text(item.title)
                            .font(.system(.title, design: palette.titleDesign).weight(.bold))
                            .foregroundStyle(palette.ink)
                            .multilineTextAlignment(.center)
                        Text(item.text)
                            .font(.body)
                            .foregroundStyle(palette.muted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Spacer()
                        Spacer()
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button {
                Feedback.tap()
                if page < Self.pages.count - 1 {
                    withAnimation { page += 1 }
                } else {
                    finish()
                }
            } label: {
                Text(page < Self.pages.count - 1 ? "Next" : "Start reading")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(palette.accent, in: Capsule())
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(palette.background.ignoresSafeArea())
    }

    private func finish() {
        Feedback.success()
        done()
    }
}
