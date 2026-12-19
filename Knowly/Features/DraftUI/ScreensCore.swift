import SwiftUI

// Draft screen 2.1 (landing). Sign-in is the real Phase 7 account
// screen; demo social is labelled and fully offline. Screens 2.3-2.8 are real Phase 3 screens in
// Features/Learning. Navigation Option C governs tab structure.

struct LandingView: View {
    @EnvironmentObject private var deviceSettings: DeviceLocalSettings
    @EnvironmentObject private var cloud: CloudStore
    @State private var showingDemoSocial = false
    var body: some View {
        DraftScreen("Knowly") {
            ZStack(alignment: .leading) {
                DotGridBackground().frame(height: 150)
                VStack(alignment: .leading, spacing: 8) {
                Text("Knowly").font(DesignTokens.Typography.display(34)).accessibilityAddTraits(.isHeader)
                Rectangle().fill(K.coralInk.color).frame(width: 72, height: 3)
                Text("Decks, courses, cheat sheets and handwritten notebooks. Free, and it works offline with no account.")
                }
            }
            .foregroundStyle(K.ink.color)
            HStack(spacing: 12) {
                AccentBlock(title: "Free forever", detail: "NO ADS · NO TRACKING")
                AccentBlock(title: "Offline first", detail: "NO ACCOUNT NEEDED", grape: true)
            }
            // Labelled screenshot placeholders; production uses real captures.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(["Daily Review", "Course reader", "Notebook"], id: \.self) { name in
                        VStack {
                            Image(systemName: "photo").font(.largeTitle)
                            Text("Screenshot: \(name)").font(.caption)
                        }
                        .frame(width: 180, height: 240)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(K.hairline.color))
                        .foregroundStyle(K.mutedInk.color)
                        .accessibilityLabel("Screenshot: \(name)")
                    }
                }
            }
            Toggle(isOn: $deviceSettings.potatoMode) {
                VStack(alignment: .leading) {
                    Text("Potato Mode")
                    Text("Turns off animation and texture on this device.")
                        .font(.footnote).foregroundStyle(K.mutedInk.color)
                }
            }
            .frame(minHeight: 56)
            PrimaryButton(title: "Start without an account")
            SecondaryButton(title: "Open the demo") {
                cloud.startDemoSocial()
                showingDemoSocial = true
            }
            NavigationLink(isActive: $showingDemoSocial) {
                SocialView(title: "Social (demo)")
            } label: { EmptyView() }
            .hidden()
            NavigationLink("Sign in") { SignInView() }
                .frame(minHeight: 44)
            MonoCount(text: "Free · no ads · no tracking", size: .caption)
            StatesShowcase(empty: "Signed-out root; no empty state.",
                           error: "The demo couldn't be opened. Start without an account instead.")
        }
    }
}

/// Sign-in/account is the real Phase 7 screen (draft 2.2).
struct SignInView: View {
    var body: some View { AccountView() }
}
