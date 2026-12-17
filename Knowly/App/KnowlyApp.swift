import SwiftUI

@main
struct KnowlyApp: App {
    @StateObject private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            AppShellView()
                .environmentObject(environment)
        }
    }
}
