import UIKit

/// Everything you might want to change lives here.
enum AppConfig {
    /// The page the app opens on.
    static let startURL = URL(string: "https://abwaab.com/ar-OM")!

    /// Text shown when the page cannot load (Arabic).
    static let offlineTitle = "تعذّر فتح الصفحة"
    static let offlineMessage = "تأكد من اتصالك بالإنترنت ثم حاول مرة أخرى."
    static let retryTitle = "إعادة المحاولة"
    static let okTitle = "حسناً"
    static let cancelTitle = "إلغاء"

    /// Zoom lock: no pinch zoom, no double-tap zoom, no auto-zoom when tapping a text field.
    static let disableZoom = true
    /// Extra guarantee against focus auto-zoom: iOS zooms into fields whose text is
    /// smaller than 16px, so this makes inputs 16px. Set false if it changes the look.
    static let forceInputFontSize = true

    /// Brand-neutral accent color used for the progress bar and buttons.
    static let accent = UIColor(red: 0.07, green: 0.47, blue: 0.55, alpha: 1)

    /// Appended to WebKit's own user agent so sites (and Google/Apple sign-in)
    /// treat the app like Mobile Safari on the same iOS version.
    static var userAgentSuffix: String {
        let major = UIDevice.current.systemVersion.split(separator: ".").first.map(String.init) ?? "12"
        return "Version/\(major).0 Mobile/15E148 Safari/604.1"
    }
}
