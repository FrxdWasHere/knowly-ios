import SwiftUI
import UIKit

@main
struct KnowlyApp: App {
    @StateObject private var environment = AppEnvironment()
    @StateObject private var deviceSettings = DeviceLocalSettings()

    init() {
        // Space Grotesk large titles (bundled, OFL); system fallback if absent.
        if let font = UIFont(name: "SpaceGrotesk-Bold", size: 32) {
            let appearance = UINavigationBarAppearance()
            appearance.configureWithDefaultBackground()
            appearance.largeTitleTextAttributes = [.font: font]
            UINavigationBar.appearance().standardAppearance = appearance
            UINavigationBar.appearance().scrollEdgeAppearance = appearance
        }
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
            // Signed-out landing/onboarding (draft 2.1) is Phase 7
            // auth territory; until then it is reachable for Fred's
            // screenshot gallery via launch argument only, never as
            // the default root. Sign-in inside it is the real draft
            // 2.2 screen, also reachable via More > Profile.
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
                    .preferredColorScheme(colorScheme)
            } else {
            AppShellView()
                .environmentObject(environment)
                .environmentObject(environment.learningStore)
                .environmentObject(environment.courseStore)
                .environmentObject(environment.notebookStore)
                .environmentObject(environment.productivityStore)
                .environmentObject(deviceSettings)
                .preferredColorScheme(colorScheme)
            }
        }
    }
}
