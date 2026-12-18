import SwiftUI
import UIKit

@main
struct KnowlyApp: App {
    @StateObject private var environment = AppEnvironment()
    @StateObject private var deviceSettings = DeviceLocalSettings()

    init() {
        // Space Grotesk large titles (bundled, OFL); system fallback if absent.
        LargeTitleAppearance.shared.apply()
    }

    var body: some Scene {
        WindowGroup {
            AppShellView()
                .environmentObject(environment)
                .environmentObject(deviceSettings)
        }
    }
}

/// Large-title font scaled with Dynamic Type: UIFontMetrics against the
/// .largeTitle text style, reapplied whenever the content size category
/// changes while the app runs (PR #2 CodeRabbit follow-up).
private final class LargeTitleAppearance {
    static let shared = LargeTitleAppearance()

    private init() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(apply),
            name: UIContentSizeCategory.didChangeNotification, object: nil)
    }

    @objc func apply() {
        guard let base = UIFont(name: "SpaceGrotesk-Bold", size: 34) else { return }
        let font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: base)
        let appearance = UINavigationBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.largeTitleTextAttributes = [.font: font]
        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
    }
}
