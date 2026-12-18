import SwiftUI

/// Phase 8 in-app privacy, licence and release-readiness screens.
/// Copy here is the user-facing version of docs/phase8/04 and 08;
/// keep the two in sync. No analytics, tracking, ads, subscriptions
/// or in-app AI service — stated plainly because it is true.
struct PrivacyLicencesView: View {
    var body: some View {
        LearningScreen("Privacy & licences") {
            SectionHead(title: "Your data")
            Text("Knowly is local-first. Decks, courses, notebooks and "
                 + "progress live on this device and work fully "
                 + "signed out, and signed out nothing is uploaded. "
                 + "Signing in starts sync automatically: your "
                 + "library is uploaded to your account so your "
                 + "devices stay in step, and social features send "
                 + "what you choose to share.")
            Text("There is no analytics, no tracking, no advertising, "
                 + "no subscription and no in-app AI service. Prompt "
                 + "Forge builds prompts you paste into a tool of "
                 + "your choice; Knowly itself calls no AI API.")
            Text("Microphone and photo access are used only for voice "
                 + "notes and chat attachments you choose to add. "
                 + "Recordings and photos stay on this device unless "
                 + "you export or sync your library, or send them in "
                 + "chat.")
            Text("If you delete your account, your cloud data is "
                 + "deleted with it. Your local library on this "
                 + "device is yours and remains until you delete the "
                 + "app or restore over it.")

            SectionHead(title: "Licences")
            DraftRow(title: "Knowly",
                     detail: "MIT licence · see LICENSE in the "
                         + "source repository",
                     systemImage: "doc.text")
            DraftRow(title: "Space Grotesk",
                     detail: "SIL Open Font License 1.1",
                     systemImage: "textformat")
            DraftRow(title: "DM Sans",
                     detail: "SIL Open Font License 1.1",
                     systemImage: "textformat")
            DraftRow(title: "JetBrains Mono",
                     detail: "SIL Open Font License 1.1",
                     systemImage: "textformat")
            Text("Font licence texts ship in the app bundle "
                 + "(Resources/Fonts). Knowly bundles no third-party "
                 + "code libraries; cloud access uses direct HTTPS "
                 + "to your configured Supabase project.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
        }
        .accessibilityIdentifier("release.privacyLicences")
    }
}

/// Honest release state, in-app: what CI verified, what still needs
/// the physical iPhone 8 Plus, and what awaits Fred's rulings. This
/// screen must never claim device validation that has not happened.
struct ReleaseReadinessView: View {
    var body: some View {
        LearningScreen("Release readiness") {
            SectionHead(title: "Version")
            DraftRow(
                title: "Knowly "
                    + (Bundle.main.infoDictionary?[
                        "CFBundleShortVersionString"] as? String
                        ?? "1.0.0"),
                detail: "Build "
                    + (Bundle.main.infoDictionary?[
                        "CFBundleVersion"] as? String ?? "8")
                    + " · iOS 16.0 minimum",
                systemImage: "info.circle")

            SectionHead(title: "Verified in CI")
            Text("Build for iOS 16, unit and UI tests on an iOS 18.6 "
                 + "simulator, backup-v2 round-trips, Core Data "
                 + "migration, accessibility contrast pairings and "
                 + "the unsigned IPA package.")
            SectionHead(title: "Still outstanding")
            Text("Physical iPhone 8 Plus validation on iOS 16.7.x: "
                 + "launch and study performance, VoiceOver and "
                 + "Dynamic Type walk, backgrounding, audio and "
                 + "storage pressure. Simulator results do not "
                 + "establish this.")
            Text("Distribution route, push notifications and "
                 + "Apple/Google sign-in are pending decisions; this "
                 + "build is distributed as an unsigned IPA for "
                 + "Sideloadly, re-signed with your own Apple ID.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
        }
        .accessibilityIdentifier("release.readiness")
    }
}
