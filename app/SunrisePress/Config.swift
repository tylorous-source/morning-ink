import Foundation

/// The one setting you may need to change.
enum Config {
    /// Where the app downloads the news from (your GitHub Pages "news" folder).
    /// Leave it empty ("") to use the built-in sample news.
    /// The app adds "latest.json", "index.json" and "<date>.json" by itself.
    static let newsAddress = "https://tylorous-source.github.io/morning-ink/news/"

    /// How many days of past editions to keep for Search and Past editions.
    static let archiveDays = 31

    /// The Sunrise Press server (sign-ins, "From the people", likes and reports).
    /// Leave it empty ("") to switch those features off.
    static let serverAddress = "https://ty.longwalk.io/api"
}
