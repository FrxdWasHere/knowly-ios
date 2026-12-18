import SwiftUI

// Draft screens 2.1-2.2 (landing/sign-in; auth is Phase 7). Demo data
// only, labelled. Screens 2.3-2.8 are real Phase 3 screens in
// Features/Learning. Navigation Option C governs tab structure.

struct LandingView: View {
    @EnvironmentObject private var deviceSettings: DeviceLocalSettings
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
            SecondaryButton(title: "Open the demo")
            NavigationLink("Sign in") { SignInView() }
                .frame(minHeight: 44)
            MonoCount(text: "Free · no ads · no tracking", size: .caption)
            StatesShowcase(empty: "Signed-out root; no empty state.",
                           error: "The demo couldn't be opened. Start without an account instead.")
        }
    }
}

struct SignInView: View {
    @State private var email = ""
    @State private var password = ""
    @State private var showPassword = false
    var body: some View {
        DraftScreen("Account") {
            Text("Optional. Studying never needs an account.")
                .foregroundStyle(K.ink.color)
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Email").font(.subheadline.weight(.semibold))
                    TextField("you@example.com", text: $email)
                        .font(.callout)
                        .textContentType(.emailAddress)
                        .autocapitalization(.none)
                        .frame(minHeight: 44)
                    Rectangle().fill(K.hairline.color).frame(height: 1)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Password").font(.subheadline.weight(.semibold))
                    HStack {
                        Group {
                            if showPassword { TextField("Password", text: $password) }
                            else { SecureField("Password", text: $password) }
                        }
                        .font(.callout)
                        .textContentType(.password)
                        Button(showPassword ? "Hide" : "Show") { showPassword.toggle() }
                            .accessibilityLabel(showPassword ? "Hide password" : "Show password")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    Rectangle().fill(K.hairline.color).frame(height: 1)
                }
            }
            .foregroundStyle(K.ink.color)
            PrimaryButton(title: "Sign in")
            Button("Create account") {}.frame(minHeight: 44)
            // [P] Proposed only — not built as an existing feature.
            HStack {
                Image(systemName: "apple.logo")
                Text("Sign in with Apple").font(.headline)
                Spacer()
                Text("Proposed").font(.caption.weight(.bold)).foregroundStyle(K.grape.color)
            }
            .padding(12)
            .overlay(RoundedRectangle(cornerRadius: 6)
                .stroke(K.grape.color, style: StrokeStyle(lineWidth: 1, dash: [5])))
            .foregroundStyle(K.mutedInk.color)
            .accessibilityLabel("Sign in with Apple, proposed feature, not available")
            SectionHead(title: "Signed in (demo)")
            DraftRow(title: "Demo profile", detail: "Synced · last snapshot today 14:02 (demo)",
                     systemImage: "person.circle")
            Text("Sync uploads your whole library as one snapshot. Changes made on two devices are not merged item by item.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            SecondaryButton(title: "Sync now")
            Button("Sign out", role: .destructive) {}.frame(minHeight: 44)
            StatesShowcase(empty: "No account needed for local study.",
                           error: "Email or password is incorrect.")
        }
    }
}
