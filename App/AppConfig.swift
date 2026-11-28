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

    /// On iPad the page is laid out this wide (like a desktop browser) and scaled to fit,
    /// so the site does not look zoomed-in. 0 = use the screen width.
    static let iPadLayoutWidth = 1024

    /// Inject Web/polyfills.js (core-js + ResizeObserver + IntersectionObserver + shims)
    /// so sites written for newer Safari can run on iOS 12.
    static let injectPolyfills = true

    static let reloadTitle = "إعادة تحميل الصفحة"
    static let diagnosticsTitle = "تشخيص المشكلة"
    static let copyTitle = "نسخ"
    static let brokenPageBanner = "الصفحة ما اكتمل تحميلها - اضغط هنا لعرض التشخيص"
    static let closeTitle = "إغلاق"

    /// Page-size menu (three-finger tap).
    static let sizeMenuTitle = "حجم الصفحة"
    static let sizeHint = "لتغيير حجم الصفحة أو فتح التشخيص: المس الشاشة بثلاث أصابع."
    static let sizeOptions: [(String, String)] = [
        ("ملاءمة تلقائية (مستحسن)", "auto"),
        ("120٪", "1.2"),
        ("100٪", "1"),
        ("90٪", "0.9"),
        ("80٪", "0.8"),
        ("70٪", "0.7"),
        ("60٪", "0.6"),
    ]

    /// Brand-neutral accent color used for the progress bar and buttons.
    static let accent = UIColor(red: 0.07, green: 0.47, blue: 0.55, alpha: 1)

    /// Appended to WebKit's own user agent so sites (and Google/Apple sign-in)
    /// treat the app like Mobile Safari on the same iOS version.
    static var userAgentSuffix: String {
        let major = UIDevice.current.systemVersion.split(separator: ".").first.map(String.init) ?? "12"
        return "Version/\(major).0 Mobile/15E148 Safari/604.1"
    }
}
