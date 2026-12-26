import AppKit
import CoreText

/// Excalifont (https://plus.excalidraw.com/excalifont, OFL-1.1), bundled and registered for this process only.
enum Fonts {
    private static let excalifontName = "Excalifont-Regular"

    static func registerBundled() {
        for url in candidateURLs() where FileManager.default.fileExists(atPath: url.path) {
            var error: Unmanaged<CFError>?
            if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) { return }
        }
        NSLog("Scrawl: Excalifont not found, falling back to the system font")
    }

    static func excalifont(size: CGFloat) -> NSFont {
        NSFont(name: excalifontName, size: size) ?? .systemFont(ofSize: size, weight: .medium)
    }

    private static func candidateURLs() -> [URL] {
        var urls: [URL] = []
        if let bundled = Bundle.main.url(forResource: excalifontName, withExtension: "woff2") {
            urls.append(bundled)
        }
        // `swift run` has no app bundle, so read it from the repo.
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        urls.append(repo.appendingPathComponent("Resources/Fonts/\(excalifontName).woff2"))
        return urls
    }
}
