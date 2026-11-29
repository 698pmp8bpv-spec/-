import UIKit

// Classic AppDelegate + UIWindow (no UIScene / SwiftUI) so it runs on iOS 12.
@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Arabic, right-to-left layout everywhere.
        UIView.appearance().semanticContentAttribute = .forceRightToLeft
        UINavigationBar.appearance().semanticContentAttribute = .forceRightToLeft
        UINavigationBar.appearance().tintColor = UIColor(red: 0.12, green: 0.25, blue: 0.55, alpha: 1)
        UINavigationBar.appearance().titleTextAttributes = [.font: UIFont.boldSystemFont(ofSize: 18)]

        let nav = UINavigationController(rootViewController: GradesViewController())
        nav.navigationBar.isTranslucent = false

        let window = UIWindow(frame: UIScreen.main.bounds)
        window.backgroundColor = .white
        window.rootViewController = nav
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}
