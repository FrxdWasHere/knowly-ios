import SwiftUI
import UIKit

@main
struct KnowlyApp: App {
    @StateObject private var environment = AppEnvironment()
    @StateObject private var deviceSettings = DeviceLocalSettings()

    init() {
        LaunchMetrics.markLaunchStart()
        // Space Grotesk large titles (bundled, OFL); system fallback if absent.
        if let font = UIFont(name: "SpaceGrotesk-Bold", size: 32) {
            let appearance = UINavigationBarAppearance()
            appearance.configureWithDefaultBackground()
            appearance.largeTitleTextAttributes = [.font: font]
            UINavigationBar.appearance().standardAppearance = appearance
            UINavigationBar.appearance().scrollEdgeAppearance = appearance
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(environment)
                .environmentObject(environment.learningStore)
                .environmentObject(environment.courseStore)
                .environmentObject(environment.notebookStore)
                .environmentObject(environment.productivityStore)
                .environmentObject(deviceSettings)
                .environmentObject(environment.cloudStore)
        }
    }
}

/// Root wrapper observing account settings + device settings so theme,
/// density, font scale, high-contrast and colorblind-safe palette
/// apply live across every screen (Phase 8; stored-but-unapplied in
/// Phase 6). Also owns session-recovery marking: marker on active,
/// cleared on clean backgrounding, so only a foreground crash or
/// force-quit is reported on next launch.
struct RootView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var productivity: ProductivityStore
    @EnvironmentObject private var deviceSettings: DeviceLocalSettings
    @Environment(\.colorSchemeContrast) private var osContrast
    @Environment(\.dynamicTypeSize) private var osDynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var previousExitAbnormal = false
    @State private var recoveryChecked = false

    /// Device override wins; otherwise the account theme
    /// (light/dark/system). Imports never change the device value.
    private var colorScheme: ColorScheme? {
        switch deviceSettings.themeOverride {
        case .light: return .light
        case .dark: return .dark
        case .account:
            switch productivity.settings.theme {
            case "dark": return .dark
            case "system": return nil
            default: return .light
            }
        }
    }

    private var appearancePolicy: AppearancePolicy {
        let settings = productivity.settings
        return AppearancePolicy(
            density: AppearancePolicy.Density(
                accountValue: deviceSettings.forcedDensity
                    ?? settings.density),
            fontScale: deviceSettings.forcedFontScale
                ?? settings.fontScale,
            highContrast: deviceSettings.forcedHighContrast
                || settings.highContrast || osContrast == .increased,
            colorblindSafe: deviceSettings.forcedColorblind
                || settings.colorblindPalette,
            focusIndicators: settings.focusIndicators)
    }

    var body: some View {
        // Colour tokens resolve through the current policy; setting it
        // here, before content builds, keeps every K.<token>.color
        // call site correct without threading the policy everywhere.
        let policy = appearancePolicy
        AppearancePolicy.current = policy
        // Signed-out landing (draft 2.1) is reachable via launch
        // argument for the screenshot gallery; the default root stays
        // the local-first shell (signed-out use is first-class, spec
        // 10.1). Sign-in inside it is the real Phase 7 account screen.
        #if DEBUG
        let showLanding = ProcessInfo.processInfo.arguments
            .contains("-knowly-show-landing")
        #else
        let showLanding = false
        #endif
        return Group {
            if showLanding {
                NavigationStack { LandingView() }
            } else {
                AppShellView(previousExitAbnormal: previousExitAbnormal)
                    .task { await environment.cloudStore.restoreSession() }
                    .onOpenURL { url in
                        Task {
                            await environment.cloudStore
                                .handleAuthDeepLink(url)
                        }
                    }
            }
        }
        .environment(\.appearancePolicy, policy)
        // Font scale shifts relative to the user's iOS text size; it
        // never replaces it (accessibility sizes stay reachable).
        .dynamicTypeSize(policy.shiftedDynamicTypeSize(
            from: osDynamicTypeSize))
        .preferredColorScheme(colorScheme)
        .task {
            guard !recoveryChecked else { return }
            recoveryChecked = true
            let recovery = SessionRecovery(files: environment.fileStorage)
            previousExitAbnormal = recovery.previousExit() == .abnormal
            recovery.sweepOrphanedTempFiles()
            recovery.markActive()
            LaunchMetrics.markFirstFrame()
        }
        .onChange(of: scenePhase) { phase in
            let recovery = SessionRecovery(files: environment.fileStorage)
            switch phase {
            case .background:
                // Clean backgrounding: iOS killing the app after this
                // is normal, not a crash.
                recovery.markCleanBackground()
            case .active:
                // Only after the startup task has read the previous
                // marker: an initial .active callback must never
                // create the marker it is about to be judged by.
                if recoveryChecked { recovery.markActive() }
            default:
                break
            }
        }
    }
}
