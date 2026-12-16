import SwiftUI
import UIKit
import AudioToolbox

/// Rounded card with a hairline border, in the current style's colours.
struct CardStyle: ViewModifier {
    @Environment(\.palette) private var palette
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.card, in: RoundedRectangle(cornerRadius: palette.corner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: palette.corner, style: .continuous)
                    .strokeBorder(palette.cardBorder, lineWidth: 0.5)
            )
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View {
        modifier(CardStyle(padding: padding))
    }
}

/// The app's name with a little sunrise.
struct Logo: View {
    @Environment(\.palette) private var palette
    var big = true
    /// In publisher mode the sun turns into a pen.
    var publisher = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: publisher ? "pencil.and.outline" : "sunrise.fill")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(palette.accent)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: publisher)
            Text("Sunrise Press")
                .foregroundStyle(palette.ink)
        }
        .font(.system(big ? .largeTitle : .title2, design: palette.titleDesign).weight(.bold))
    }
}

/// Small grey capital-letter heading, like "MORE STORIES".
struct SectionLabel: View {
    @Environment(\.palette) private var palette
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(palette.label)
            .tracking(0.8)
            .foregroundStyle(palette.muted)
    }
}

/// "● BBC NEWS · SCIENCE"
struct SourceTag: View {
    @Environment(\.palette) private var palette
    let article: Article

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(palette.color(for: article.source))
                .frame(width: 7, height: 7)
            Text(article.sourceName.uppercased())
                .foregroundStyle(palette.color(for: article.source))
            if let section = article.section, !section.isEmpty {
                Text("·").foregroundStyle(palette.muted)
                Text(section.uppercased()).foregroundStyle(palette.muted)
            }
        }
        .font(palette.label)
        .tracking(0.6)
        .lineLimit(1)
    }
}

/// A story picture. If there isn't one (or it fails to load) it shows a
/// soft, blurry "photo" made of sunrise colours instead, so every story has a picture.
struct StoryImage: View {
    @Environment(\.palette) private var palette
    let article: Article

    var body: some View {
        Rectangle()
            .fill(palette.softFill)
            .overlay {
                if let url = article.image {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            BlurryPlaceholder(seed: article.id)
                        }
                    }
                } else {
                    BlurryPlaceholder(seed: article.id)
                }
            }
            .clipped()
    }
}

/// Three big blurred blobs of colour, placed a little differently for each story,
/// so the panels look like out-of-focus photos rather than flat gradients.
struct BlurryPlaceholder: View {
    @Environment(\.palette) private var palette
    let seed: String

    var body: some View {
        GeometryReader { geo in
            let size = max(geo.size.width, geo.size.height)
            let spots = Self.spots(for: seed)
            ZStack {
                LinearGradient(colors: [palette.accent.opacity(0.30), palette.yellowBar.opacity(0.22)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle()
                    .fill(palette.accent.opacity(0.55))
                    .frame(width: size * 0.7, height: size * 0.7)
                    .position(x: geo.size.width * spots[0], y: geo.size.height * spots[1])
                Circle()
                    .fill(palette.yellowBar.opacity(0.45))
                    .frame(width: size * 0.55, height: size * 0.55)
                    .position(x: geo.size.width * spots[2], y: geo.size.height * spots[3])
                Circle()
                    .fill(palette.ink.opacity(0.18))
                    .frame(width: size * 0.5, height: size * 0.5)
                    .position(x: geo.size.width * spots[4], y: geo.size.height * spots[5])
            }
            .blur(radius: size * 0.12)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .clipped()
    }

    /// Six numbers between 0.1 and 0.9 worked out from the story's id
    /// (the same story always gets the same picture).
    static func spots(for seed: String) -> [CGFloat] {
        var value: UInt64 = 1469598103934665603
        for byte in seed.utf8 {
            value = (value ^ UInt64(byte)) &* 1099511628211
        }
        return (0..<6).map { index in
            let bits = (value >> UInt64(index * 10)) & 1023
            return 0.1 + CGFloat(bits) / 1023 * 0.8
        }
    }
}

/// A one-line notice in a rounded box.
struct NoticeBanner: View {
    @Environment(\.palette) private var palette
    let text: String
    let systemImage: String
    var tint: Color? = nil

    var body: some View {
        let colour = tint ?? palette.muted
        Label {
            Text(text)
        } icon: {
            Image(systemName: systemImage)
        }
        .font(.footnote)
        .foregroundStyle(colour)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colour.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// "4 min read" or "Short excerpt".
struct ReadingTime: View {
    @Environment(\.palette) private var palette
    let article: Article

    var body: some View {
        Label {
            if article.fullText {
                Text("\(article.fullReadMinutes) min read")
            } else {
                Text("\(article.summaryReadMinutes) min · short excerpt")
            }
        } icon: {
            Image(systemName: "clock")
        }
        .font(.caption)
        .foregroundStyle(palette.muted)
        .labelStyle(.titleAndIcon)
        .accessibilityLabel(article.fullText
            ? "About \(article.fullReadMinutes) minutes to read"
            : "About \(article.summaryReadMinutes) minute read, short excerpt only")
    }
}

/// A Share button for one story. It shares the link to the original article,
/// with the headline as the message and a small "via Sunrise Press".
struct ShareStoryButton<Label: View>: View {
    let article: Article
    @ViewBuilder let label: () -> Label

    var body: some View {
        if let link = article.link {
            ShareLink(item: link,
                      subject: Text(article.title),
                      message: Text("\(article.title)\n\nvia Sunrise Press"),
                      preview: SharePreview(article.title)) {
                label()
            }
        }
    }
}

/// Press and hold a story card for Save, Share and Mark as read.
struct StoryMenu: ViewModifier {
    @Environment(Library.self) private var library
    let article: Article

    func body(content: Content) -> some View {
        content.contextMenu {
            Button {
                library.toggleSaved(article)
            } label: {
                if library.isSaved(article) {
                    Label("Remove from Saved", systemImage: "bookmark.slash")
                } else {
                    Label("Save", systemImage: "bookmark")
                }
            }
            ShareStoryButton(article: article) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            Button {
                if library.isRead(article) { library.markUnread(article) } else { library.markRead(article) }
            } label: {
                if library.isRead(article) {
                    Label("Mark as unread", systemImage: "circle")
                } else {
                    Label("Mark as read", systemImage: "checkmark.circle")
                }
            }
        }
    }
}

extension View {
    func storyMenu(_ article: Article) -> some View { modifier(StoryMenu(article: article)) }
}

/// Cards shrink a touch when pressed.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// Little taps and clicks, if they're switched on in Settings.
enum Feedback {
    static func tap() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "hapticsOn") as? Bool ?? true {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        if defaults.object(forKey: "soundsOn") as? Bool ?? true {
            AudioServicesPlaySystemSound(1104)   // the soft keyboard click
        }
    }

    static func success() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "hapticsOn") as? Bool ?? true {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        if defaults.object(forKey: "soundsOn") as? Bool ?? true {
            AudioServicesPlaySystemSound(1104)
        }
    }
}
