import SwiftUI

@main
struct KnowlyApp: App {
    @StateObject private var environment = AppEnvironment()
    @StateObject private var deviceSettings = DeviceLocalSettings()

    var body: some Scene {
        WindowGroup {
            AppShellView()
                .environmentObject(environment)
                .environmentObject(deviceSettings)
        }
    }
}
