import SwiftUI

// Draft screens 2.16 (Social) remain Phase 7. Phase 6 replaced the
// 2.13 Prompt Forge, 2.14 Print studio, 2.15 Progress, 2.17
// Settings and 2.18 Focus Timer drafts with real screens in
// Features/PromptForge, Features/Print and Features/Productivity.

struct SocialView: View {
    var title: String = "Social"
    @State private var segment: Int
    init(title: String = "Social", initialSegment: Int = 0) {
        self.title = title
        _segment = State(initialValue: initialSegment)
    }
    var body: some View {
        DraftScreen(title) {
            ErrorBanner(message: "Social features need an account. Studying doesn't.",
                        actionTitle: "Sign in")
            Picker("Section", selection: $segment) {
                Text("Feed").tag(0); Text("Friends").tag(1); Text("Rooms").tag(2)
                Text("Duels").tag(3); Text("Leagues").tag(4)
            }
            .pickerStyle(.segmented).frame(minHeight: 44)
            switch segment {
            case 0:
                DraftRow(title: "Alex studied Biology (demo)", detail: "2h ago", systemImage: "person.circle")
            case 1:
                NavigationLink { ChatThreadView() } label: {
                    DraftRow(title: "Alex (demo)", detail: "Online · last message 14:02", systemImage: "message")
                }
                DraftRow(title: "Friend requests (demo)", detail: "1 pending", systemImage: "person.badge.plus")
            case 2:
                MonoCount(text: "ROOM42", size: .largeTitle)
                Text("Room code (demo). Join with code, live multiplayer review lobby.")
                    .foregroundStyle(K.mutedInk.color)
                PrimaryButton(title: "Create room")
                SecondaryButton(title: "Join with code")
            case 3:
                DraftRow(title: "Your turn (demo)", detail: "Async duel · Biology 101", systemImage: "bolt")
            default:
                DraftRow(title: "Weekly league (demo)", detail: "Rank 3 · 420 XP this week", systemImage: "trophy")
            }
            SectionHead(title: "Privacy")
            Text("Who can find me, message me, online status, typing, read receipts, profile visibility, leagues, share links. Proposed default: everything off until you choose [A34]. Chat push needs APNs — pending decision, in-app unread counts only.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            StatesShowcase(empty: "No activity yet. Add friends or join a room to see what people are studying.",
                           error: "Social couldn't be reached. Studying isn't affected.")
        }
    }
}

struct ChatThreadView: View {
    @State private var draft = ""
    var body: some View {
        DraftScreen("Alex") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Alex, 14:02, read").font(.caption).foregroundStyle(K.mutedInk.color)
                Text("Ready for the duel? (demo message)")
                    .padding(12)
                    .background(K.surface2.color)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(K.ink.color)
                Text("Alex is typing").font(.footnote).foregroundStyle(K.mutedInk.color)
            }
            HStack {
                Button {} label: { Image(systemName: "paperclip") }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel("Attach photo, file, or deck link")
                TextField("Message", text: $draft).font(.callout).frame(minHeight: 44)
                Button("Send") {}.frame(minHeight: 44)
            }
            .foregroundStyle(K.ink.color)
        }
    }
}

