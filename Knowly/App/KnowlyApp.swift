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

    var body: some Scene {
        WindowGroup {
            AppShellView()
                .environmentObject(environment)
                .environmentObject(environment.learningStore)
                .environmentObject(environment.courseStore)
                .environmentObject(environment.notebookStore)
                .environmentObject(deviceSettings)
        }
    }
}
