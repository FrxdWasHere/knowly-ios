import SwiftUI

// Account (UI draft 2.2 + 2.17): optional email/password sign-in,
// session expiry, honest sync status, account-switch safeguard,
// privacy entry, account deletion. Google OAuth does not exist in
// Knowly and Sign in with Apple is proposed only — both are drawn
// as proposed, never as existing features.

struct AccountView: View {
    @EnvironmentObject private var cloud: CloudStore
    @State private var email = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var creatingAccount = false
    @State private var confirmingSignOut = false
    @State private var showingPrivacy = false

    var body: some View {
        LearningScreen("Account") {
            if let notice = cloud.notice {
                ErrorBanner(message: notice)
            }
            switch cloud.authState {
            case .unconfigured(let message):
                EmptyStateView(
                    title: "Cloud not set up",
                    message: message)
                proposedProviders
                demoEntry
            case .signedOut:
                signInForm(expiredEmail: nil)
            case .sessionExpired(let expiredEmail):
                ErrorBanner(
                    message: "Your session expired. Sign in again "
                        + "to resume sync. Your library on this "
                        + "device is untouched.")
                signInForm(expiredEmail: expiredEmail)
            case .switchGuard(let user, let ownerEmail):
                SwitchGuardView(user: user, ownerEmail: ownerEmail)
            case .signedIn(let user):
                signedIn(user)
            }
        }
        .sheet(isPresented: $showingPrivacy) {
            SocialPrivacyView()
        }
    }

    // MARK: Signed out

    @ViewBuilder
    private func signInForm(expiredEmail: String?) -> some View {
        Text("Optional. Studying never needs an account.")
            .foregroundStyle(K.ink.color)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Email").font(.subheadline.weight(.semibold))
                TextField("you@example.com", text: $email)
                    .font(.callout)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .autocapitalization(.none)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("account.email")
                Rectangle().fill(K.hairline.color).frame(height: 1)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Password").font(.subheadline.weight(.semibold))
                HStack {
                    Group {
                        if showPassword {
                            TextField("Password", text: $password)
                        } else {
                            SecureField("Password", text: $password)
                        }
                    }
                    .font(.callout)
                    .textContentType(creatingAccount
                                     ? .newPassword : .password)
                    .accessibilityIdentifier("account.password")
                    Button(showPassword ? "Hide" : "Show") {
                        showPassword.toggle()
                    }
                    .accessibilityLabel(showPassword
                                        ? "Hide password"
                                        : "Show password")
                    .frame(minWidth: 44, minHeight: 44)
                }
                Rectangle().fill(K.hairline.color).frame(height: 1)
                if creatingAccount {
                    Text("At least 8 characters.")
                        .font(.footnote)
                        .foregroundStyle(K.mutedInk.color)
                }
            }
        }
        .foregroundStyle(K.ink.color)
        .onAppear {
            if email.isEmpty, let expiredEmail {
                email = expiredEmail
            }
        }
        PrimaryButton(
            title: cloud.isBusy
                ? (creatingAccount ? "Creating account…"
                                   : "Signing in…")
                : (creatingAccount ? "Create account" : "Sign in")) {
            Task {
                if creatingAccount {
                    _ = await cloud.signUp(email: email,
                                           password: password)
                } else {
                    await cloud.signIn(email: email,
                                       password: password)
                }
                password = ""
            }
        }
        .disabled(cloud.isBusy || email.isEmpty || password.isEmpty)
        .accessibilityIdentifier("account.submit")
        Button(creatingAccount ? "I already have an account"
                               : "Create account") {
            creatingAccount.toggle()
        }
        .frame(minHeight: 44)
        if !creatingAccount {
            Button("Forgot password") {
                Task { await cloud.requestPasswordReset(email: email) }
            }
            .frame(minHeight: 44)
            Button("Resend confirmation email") {
                Task { await cloud.resendConfirmation(email: email) }
            }
            .frame(minHeight: 44)
        }
        proposedProviders
        demoEntry
    }

    /// [P] Proposed only — not built as existing features.
    private var proposedProviders: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(["Sign in with Apple", "Sign in with Google"],
                    id: \.self) { title in
                HStack {
                    Image(systemName: title.contains("Apple")
                          ? "apple.logo" : "g.circle")
                    Text(title).font(.headline)
                    Spacer()
                    Text("Proposed")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(K.grape.color)
                }
                .padding(12)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(K.grape.color,
                            style: StrokeStyle(lineWidth: 1,
                                               dash: [5])))
                .foregroundStyle(K.mutedInk.color)
                .accessibilityLabel(
                    "\(title), proposed feature, not available")
            }
            Text("Email and password is the sign-in Knowly has "
                 + "today, on web and here.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
        }
    }

    private var demoEntry: some View {
        VStack(alignment: .leading, spacing: 8) {
            SecondaryButton(title: "Open the demo") {
                cloud.startDemoSocial()
            }
            Text("Demo social data stays on this device and never "
                 + "connects to the internet.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
        }
    }

    // MARK: Signed in

    @ViewBuilder
    private func signedIn(_ user: AuthUser) -> some View {
        HStack(spacing: 12) {
            Text(cloud.myProfile?.avatarEmoji ?? "🎓")
                .font(.largeTitle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(cloud.myProfile?.displayName ?? "Scholar")
                    .font(.headline).foregroundStyle(K.ink.color)
                Text(user.email ?? "")
                    .font(.subheadline)
                    .foregroundStyle(K.mutedInk.color)
                if let username = cloud.myProfile?.username {
                    MonoCount(text: "@\(username)", size: .footnote)
                }
            }
            Spacer()
        }
        SectionHead(title: "Sync")
        DraftRow(title: cloud.syncStatus.line,
                 detail: "Whole-library snapshot · 512 KiB chunks",
                 systemImage: "arrow.triangle.2.circlepath")
            .accessibilityIdentifier("account.syncStatus")
        Text("Sync uploads your whole library as one snapshot. "
             + "Changes made on two devices are not merged item "
             + "by item. Potato Mode and this device's theme "
             + "override never sync.")
            .font(.footnote).foregroundStyle(K.mutedInk.color)
        PrimaryButton(title: "Sync now") {
            Task { await cloud.syncNow() }
        }
        .accessibilityIdentifier("account.syncNow")
        if cloud.pendingConflict != nil {
            Text("This library changed on this device and "
                 + "elsewhere. Pick which copy wins — the other "
                 + "is replaced, with a recovery point saved "
                 + "first when downloading.")
                .font(.footnote).foregroundStyle(K.coralInk.color)
            SecondaryButton(title: "Keep this device's copy") {
                Task { await cloud.resolveConflictKeepLocal() }
            }
            SecondaryButton(title: "Keep the cloud copy") {
                Task { await cloud.resolveConflictKeepCloud() }
            }
        }
        SectionHead(title: "Social")
        NavigationLink { SocialView(title: "Social") } label: {
            DraftRow(title: "Social",
                     detail: "Friends · chat · rooms · duels",
                     systemImage: "person.2")
        }
        .buttonStyle(.plain)
        Button {
            showingPrivacy = true
        } label: {
            DraftRow(title: "Privacy",
                     detail: "Presence · typing · read receipts · "
                         + "activity · leagues",
                     systemImage: "hand.raised")
        }
        .buttonStyle(.plain)
        SectionHead(title: "Account")
        NavigationLink { ChangePasswordView() } label: {
            DraftRow(title: "Change password", detail: "Email sign-in",
                     systemImage: "key")
        }
        .buttonStyle(.plain)
        NavigationLink { ShareLinksView() } label: {
            DraftRow(title: "Share links",
                     detail: "\(cloud.shareLinks.count) active",
                     systemImage: "link")
        }
        .buttonStyle(.plain)
        Button(role: .destructive) {
            confirmingSignOut = true
        } label: {
            Text("Sign out").frame(minHeight: 44)
        }
        .confirmationDialog(
            "Sign out? Your library stays on this device.",
            isPresented: $confirmingSignOut,
            titleVisibility: .visible) {
            Button("Sign out", role: .destructive) {
                Task { await cloud.signOut() }
            }
            Button("Sign out everywhere", role: .destructive) {
                Task { await cloud.signOut(everywhere: true) }
            }
            Button("Cancel", role: .cancel) {}
        }
        NavigationLink { DeleteAccountView() } label: {
            Text("Delete account")
                .foregroundStyle(K.coralInk.color)
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("account.delete")
    }
}

struct ChangePasswordView: View {
    @EnvironmentObject private var cloud: CloudStore
    @State private var password = ""
    var body: some View {
        LearningScreen("Change password") {
            if let notice = cloud.notice {
                ErrorBanner(message: notice)
            }
            Text("At least 8 characters. Other devices stay "
                 + "signed in until their sessions expire; use "
                 + "Sign out everywhere to end them now.")
                .foregroundStyle(K.ink.color)
            SecureField("New password", text: $password)
                .font(.callout)
                .textContentType(.newPassword)
                .frame(minHeight: 44)
            Rectangle().fill(K.hairline.color).frame(height: 1)
            PrimaryButton(title: "Update password") {
                Task {
                    await cloud.updatePassword(password)
                    password = ""
                }
            }
            .disabled(password.count < 8)
        }
    }
}

/// Account-switch safeguard (draft 2.2): blocking, explicit, with
/// the destructive path gated on typing the target email.
struct SwitchGuardView: View {
    @EnvironmentObject private var cloud: CloudStore
    let user: AuthUser
    let ownerEmail: String?
    @State private var typedEmail = ""
    @State private var exported = false
    @EnvironmentObject private var environment: AppEnvironment

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHead(title: "Different account")
            Text("This device holds a library linked to "
                 + "\(ownerEmail ?? "another account"). Signing in "
                 + "as \(user.email ?? "this account") will not "
                 + "merge the two.")
                .foregroundStyle(K.ink.color)
            Text("Keep them separate to stash this library for its "
                 + "owner and load the new account's copy. Replace "
                 + "only if you mean to overwrite this device's "
                 + "library (a recovery point is saved first).")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            PrimaryButton(title: "Keep separate and continue") {
                Task { await cloud.switchGuardKeepSeparate() }
            }
            .accessibilityIdentifier("account.switchKeepSeparate")
            SecondaryButton(title: exported
                            ? "Backup exported"
                            : "Export a backup first") {
                Task {
                    if let data = try? await environment
                        .backupService.exportData() {
                        _ = try? environment.fileStorage.write(
                            data, area: .recovery,
                            name: "pre-account-switch"
                                + ".knowly-backup.json")
                        exported = true
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Type \(user.email ?? "the account email") "
                     + "to replace this library")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(K.ink.color)
                TextField("Email", text: $typedEmail)
                    .font(.callout)
                    .autocapitalization(.none)
                    .keyboardType(.emailAddress)
                    .frame(minHeight: 44)
                Rectangle().fill(K.hairline.color).frame(height: 1)
            }
            Button(role: .destructive) {
                Task { await cloud.switchGuardReplaceLibrary() }
            } label: {
                Text("Continue and replace this library")
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .disabled(typedEmail.lowercased()
                      != (user.email ?? "").lowercased())
            Button("Stay signed out") {
                Task { await cloud.switchGuardStaySignedOut() }
            }
            .frame(minHeight: 44)
        }
    }
}

/// Account deletion (draft 2.17): consequences, type-email
/// confirmation, final alert. Server RPC does the deletion;
/// missing RPC is reported honestly, never faked.
struct DeleteAccountView: View {
    @EnvironmentObject private var cloud: CloudStore
    @State private var typedEmail = ""
    @State private var confirming = false

    var body: some View {
        LearningScreen("Delete account") {
            if let notice = cloud.notice {
                ErrorBanner(message: notice)
            }
            Text("Deleting your account removes your profile, "
                 + "friends, chat, rooms, duels, leagues, share "
                 + "links, published decks and cloud sync copy "
                 + "from the server. This cannot be undone.")
                .foregroundStyle(K.ink.color)
            Text("Your library on this device stays until you "
                 + "delete the app. Reports about safety may be "
                 + "kept as a safety record.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            VStack(alignment: .leading, spacing: 4) {
                Text("Type your email to confirm")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(K.ink.color)
                TextField(cloud.currentUser?.email ?? "Email",
                          text: $typedEmail)
                    .font(.callout)
                    .autocapitalization(.none)
                    .keyboardType(.emailAddress)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("account.deleteEmail")
                Rectangle().fill(K.hairline.color).frame(height: 1)
            }
            Button(role: .destructive) {
                confirming = true
            } label: {
                Text("Delete account")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .stroke(K.coralInk.color, lineWidth: 2))
                    .foregroundStyle(K.coralInk.color)
            }
            .disabled(typedEmail.lowercased()
                      != (cloud.currentUser?.email ?? "")
                        .lowercased()
                      || cloud.isBusy)
            .accessibilityIdentifier("account.deleteConfirm")
            .alert("Delete your account permanently?",
                   isPresented: $confirming) {
                Button("Delete account", role: .destructive) {
                    Task { await cloud.deleteAccount() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Server data is deleted immediately. "
                     + "This cannot be undone.")
            }
        }
    }
}

/// Privacy controls (draft 2.16): visible, not buried. Defaults
/// preserve web behaviour (all on); turning one off stops this
/// device sending that signal. Device-local, never synced.
struct SocialPrivacyView: View {
    @EnvironmentObject private var cloud: CloudStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            LearningScreen("Privacy") {
                Text("Choose what others can see. You can change "
                     + "this any time. These choices live on this "
                     + "device and are never synced or backed up.")
                    .foregroundStyle(K.ink.color)
                privacyToggle(
                    "Show online status",
                    detail: "Friends see Online / last seen",
                    keyPath: \.showPresence)
                privacyToggle(
                    "Send typing indicators",
                    detail: "“Typing…” in chat threads",
                    keyPath: \.sendTyping)
                privacyToggle(
                    "Send read receipts",
                    detail: "Friends see Seen; off is reciprocal",
                    keyPath: \.sendReadReceipts)
                privacyToggle(
                    "Share activity",
                    detail: "Study milestones in the friends feed",
                    keyPath: \.shareActivity)
                privacyToggle(
                    "Appear in leagues",
                    detail: "Weekly XP in the friends league",
                    keyPath: \.joinLeagues)
                SectionHead(title: "Share links")
                NavigationLink { ShareLinksView() } label: {
                    DraftRow(title: "Active share links",
                             detail: "\(cloud.shareLinks.count) "
                                 + "active · revoke any time",
                             systemImage: "link")
                }
                .buttonStyle(.plain)
                Text("Chat notifications need Apple Push (APNs), "
                     + "which Knowly doesn't have yet — unread "
                     + "counts are in-app only, and no permission "
                     + "is requested.")
                    .font(.footnote)
                    .foregroundStyle(K.mutedInk.color)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        cloud.privacySheetSeen = true
                        dismiss()
                    }
                }
            }
        }
    }

    private func privacyToggle(
        _ title: String, detail: String,
        keyPath: WritableKeyPath<PrivacyPreferences, Bool>)
        -> some View {
        Toggle(isOn: Binding(
            get: { cloud.privacy[keyPath: keyPath] },
            set: { value in
                var prefs = cloud.privacy
                prefs[keyPath: keyPath] = value
                cloud.savePrivacy(prefs)
            })) {
            VStack(alignment: .leading) {
                Text(title)
                Text(detail).font(.footnote)
                    .foregroundStyle(K.mutedInk.color)
            }
        }
        .frame(minHeight: 56)
        .foregroundStyle(K.ink.color)
    }
}
