import AppKit
import CoreText

/// Excalifont (https://plus.excalidraw.com/excalifont, OFL-1.1), bundled and registered for this process only.
enum Fonts {
    private static let excalifontName = "Excalifont-Regular"

    static func registerBundled() {
        guard let url = Assets.url(excalifontName, "woff2") else {
            NSLog("Scrawl: Excalifont not found, falling back to the system font")
            return
        }
        var error: Unmanaged<CFError>?
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
    }

    static func excalifont(size: CGFloat) -> NSFont {
        NSFont(name: excalifontName, size: size) ?? .systemFont(ofSize: size, weight: .medium)
    }
}
