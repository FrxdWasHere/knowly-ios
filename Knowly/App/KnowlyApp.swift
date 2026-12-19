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

    /// Device override wins; otherwise the account theme
    /// (light/dark/system). Imports never change the device value.
    private var colorScheme: ColorScheme? {
        switch deviceSettings.themeOverride {
        case .light: return .light
        case .dark: return .dark
        case .account:
            switch environment.productivityStore.settings.theme {
            case "dark": return .dark
            case "system": return nil
            default: return .light
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            // Signed-out landing (draft 2.1) is reachable via
            // launch argument for the screenshot gallery; the
            // default root stays the local-first shell (signed-out
            // use is first-class, spec 10.1). Sign-in inside it is
            // the real Phase 7 account screen.
            #if DEBUG
            let showLanding = ProcessInfo.processInfo.arguments
                .contains("-knowly-show-landing")
            #else
            let showLanding = false
            #endif
            if showLanding {
                NavigationStack { LandingView() }
                    .environmentObject(environment)
                    .environmentObject(environment.learningStore)
                    .environmentObject(environment.courseStore)
                    .environmentObject(environment.notebookStore)
                    .environmentObject(environment.productivityStore)
                    .environmentObject(deviceSettings)
                    .environmentObject(environment.cloudStore)
                    .preferredColorScheme(colorScheme)
            } else {
            AppShellView()
                .environmentObject(environment)
                .environmentObject(environment.learningStore)
                .environmentObject(environment.courseStore)
                .environmentObject(environment.notebookStore)
                .environmentObject(environment.productivityStore)
                .environmentObject(deviceSettings)
                .environmentObject(environment.cloudStore)
                .preferredColorScheme(colorScheme)
                .task { await environment.cloudStore.restoreSession() }
                .onOpenURL { url in
                    Task {
                        await environment.cloudStore
                            .handleAuthDeepLink(url)
                    }
                }
            }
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
        // The appearance proxy only affects bars created later; bars
        // already on screen keep their launch-time font unless updated
        // in place when the content size category changes. Traversal
        // touches live UIKit views, so it runs on the main thread
        // (the proxy above is already set synchronously either way).
        let updateExistingBars = {
            for scene in UIApplication.shared.connectedScenes {
                guard let windowScene = scene as? UIWindowScene else { continue }
                for window in windowScene.windows {
                    Self.updateNavigationBars(in: window, appearance: appearance)
                }
            }
        }
        if Thread.isMainThread {
            updateExistingBars()
        } else {
            DispatchQueue.main.async(execute: updateExistingBars)
        }
    }

    private static func updateNavigationBars(in view: UIView,
                                             appearance: UINavigationBarAppearance) {
        if let bar = view as? UINavigationBar {
            bar.standardAppearance = appearance
            bar.scrollEdgeAppearance = appearance
            bar.compactAppearance = appearance
            bar.compactScrollEdgeAppearance = appearance
        }
        for subview in view.subviews {
            updateNavigationBars(in: subview, appearance: appearance)
        }
    }
}
