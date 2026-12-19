import SwiftUI

// Social hub (UI draft 2.16): Feed | Friends | Rooms | Duels |
// Leagues, chat under Friends, Privacy always reachable.
// Signed-out gate is plain; local study is never blocked.
// Demo mode is labelled and fully offline.

struct SocialView: View {
    var title: String = "Social"
    @State private var segment: Int
    @EnvironmentObject private var cloud: CloudStore
    @State private var showingPrivacy = false
    @State private var showingFirstPrivacy = false

    init(title: String = "Social", initialSegment: Int = 0) {
        self.title = title
        _segment = State(initialValue: initialSegment)
    }

    private var gated: Bool {
        !cloud.isSignedIn && !cloud.demoSocialActive
    }

    var body: some View {
        LearningScreen(title) {
            if cloud.demoSocialActive {
                DemoBanner()
            }
            if let notice = cloud.notice, !gated {
                ErrorBanner(message: notice)
            }
            if gated {
                EmptyStateView(
                    title: "Social needs an account",
                    message: "Social features need an account. "
                        + "Studying doesn't.")
                NavigationLink { AccountView() } label: {
                    Text("Sign in")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(K.coralInk.color)
                        .foregroundStyle(K.onAccent.color)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .accessibilityIdentifier("social.signIn")
            } else {
                Picker("Section", selection: $segment) {
                    Text("Feed").tag(0)
                    Text("Friends").tag(1)
                    Text("Rooms").tag(2)
                    Text("Duels").tag(3)
                    Text("Leagues").tag(4)
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                switch segment {
                case 0: FeedView()
                case 1: FriendsView()
                case 2: RoomsView()
                case 3: DuelsView()
                default: LeaguesView()
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Privacy") { showingPrivacy = true }
                    .accessibilityIdentifier("social.privacy")
            }
        }
        .sheet(isPresented: $showingPrivacy) {
            SocialPrivacyView()
        }
        .sheet(isPresented: $showingFirstPrivacy) {
            SocialPrivacyView()
        }
        .task {
            if cloud.isSignedIn {
                if !cloud.privacySheetSeen {
                    showingFirstPrivacy = true
                }
                await cloud.refreshSocial()
            }
        }
        .refreshable {
            if cloud.isSignedIn { await cloud.refreshSocial() }
        }
    }
}

func relativeTime(_ iso: String) -> String {
    guard let date = CloudTime.parse(iso) else { return "" }
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .abbreviated
    return formatter.localizedString(for: date, relativeTo: Date())
}

// MARK: Feed + bulletin

struct FeedView: View {
    @EnvironmentObject private var cloud: CloudStore
    @State private var bulletin: [BulletinPost] = []
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if cloud.feed.isEmpty {
                EmptyStateView(
                    title: "No activity yet",
                    message: "Add friends or join a room to see "
                        + "what people are studying.")
            } else {
                ForEach(cloud.feed) { event in
                    DraftRow(
                        title: "\(cloud.profileName(event.userID)) "
                            + event.feedText,
                        detail: relativeTime(event.createdAt)
                            + (event.xpEarned.map {
                                " · +\($0) XP" } ?? ""),
                        systemImage: "bolt")
                    .accessibilityIdentifier("social.feedRow")
                }
            }
            SectionHead(title: "Bulletin")
            ForEach(bulletin) { post in
                VStack(alignment: .leading, spacing: 2) {
                    Text(post.body).foregroundStyle(K.ink.color)
                    MonoCount(
                        text: "\(cloud.profileName(post.authorID))"
                            + " · \(relativeTime(post.createdAt))",
                        size: .footnote)
                }
            }
            if cloud.isSignedIn {
                HStack {
                    TextField("Post to the bulletin", text: $draft)
                        .font(.callout).frame(minHeight: 44)
                    Button("Post") {
                        Task {
                            guard let social = cloud.social,
                                  let (user, token) = try? await
                                    cloud.token() else { return }
                            try? await social.postBulletin(
                                authorID: user.id, body: draft,
                                token: token)
                            draft = ""
                            await loadBulletin()
                        }
                    }
                    .frame(minHeight: 44)
                    .disabled(draft.isEmpty)
                }
            }
        }
        .task { await loadBulletin() }
    }

    private func loadBulletin() async {
        guard cloud.isSignedIn, let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        bulletin = (try? await social.bulletin(token: token)) ?? []
    }
}

// MARK: Friends + chat list

struct FriendsView: View {
    @EnvironmentObject private var cloud: CloudStore
    @State private var lookup = ""
    @State private var lookupResult: SocialProfile?
    @State private var lookupMessage: String?

    private var me: String {
        cloud.currentUser?.id ?? "demo-me"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !cloud.incomingRequests.isEmpty {
                SectionHead(title: "Requests")
                ForEach(cloud.incomingRequests) { request in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(cloud.profileName(request.requesterID))
                                .foregroundStyle(K.ink.color)
                            MonoCount(text: "wants to be friends",
                                      size: .footnote)
                        }
                        Spacer()
                        Button("Accept") {
                            Task { await respond(request, true) }
                        }
                        .frame(minHeight: 44)
                        Button("Decline") {
                            Task { await respond(request, false) }
                        }
                        .frame(minHeight: 44)
                    }
                }
            }
            SectionHead(title: "Friends")
            if cloud.friendIDs.isEmpty {
                EmptyStateView(
                    title: "No friends yet",
                    message: "Add a friend by username or invite "
                        + "code below.")
            }
            ForEach(cloud.friendIDs, id: \.self) { friendID in
                NavigationLink {
                    ProfileView(userID: friendID)
                } label: {
                    DraftRow(
                        title: cloud.profileName(friendID),
                        detail: presenceLine(friendID),
                        systemImage: "person.circle")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("social.friendRow")
            }
            SectionHead(title: "Chats")
            if cloud.threads.isEmpty {
                EmptyStateView(
                    title: "No chats yet",
                    message: "Open a friend's profile to start a "
                        + "conversation.")
            }
            ForEach(cloud.threads) { thread in
                NavigationLink {
                    ChatThreadView(thread: thread)
                } label: {
                    DraftRow(
                        title: threadTitle(thread),
                        detail: chatDetail(thread),
                        systemImage: thread.kind == "group"
                            ? "person.3" : "message")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("social.chatRow")
            }
            if cloud.isSignedIn {
                SectionHead(title: "Add friend")
                HStack {
                    TextField("Username or invite code",
                              text: $lookup)
                        .font(.callout)
                        .autocapitalization(.none)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("social.lookup")
                    Button("Find") { Task { await find() } }
                        .frame(minHeight: 44)
                        .disabled(lookup.isEmpty)
                }
                if let lookupMessage {
                    Text(lookupMessage).font(.footnote)
                        .foregroundStyle(K.mutedInk.color)
                }
                if let result = lookupResult {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(result.displayName)
                                .foregroundStyle(K.ink.color)
                            MonoCount(
                                text: "@\(result.username ?? "")"
                                    + " · \(result.totalXP) XP",
                                size: .footnote)
                        }
                        Spacer()
                        Button("Send request") {
                            Task { await sendRequest(to: result.id) }
                        }
                        .frame(minHeight: 44)
                    }
                }
                if let profile = cloud.myProfile {
                    MonoCount(
                        text: "Your username: "
                            + "@\(profile.username ?? "not set")"
                            + (profile.inviteCode.map {
                                " · invite \($0)" } ?? ""),
                        size: .footnote)
                }
            }
        }
    }

    private func presenceLine(_ userID: String) -> String {
        if !cloud.privacy.showPresence {
            return "Presence hidden on this device"
        }
        return cloud.onlineUserIDs.contains(userID)
            ? "Online" : "Offline"
    }

    private func threadTitle(_ thread: ChatThread) -> String {
        if thread.kind == "group" {
            return thread.title ?? "Group chat"
        }
        let other = cloud.memberships
            .filter { $0.threadID == thread.id && $0.userID != me }
            .first
        return other.map { cloud.profileName($0.userID) } ?? "Chat"
    }

    private func chatDetail(_ thread: ChatThread) -> String {
        guard let latest = cloud.latestByThread[thread.id] else {
            return "No messages yet"
        }
        let unread = cloud.unreadThreadCount > 0
            && latest.senderID != me
        return (unread ? "Unread · " : "")
            + String(latest.body.prefix(60))
    }

    private func respond(_ request: Friendship,
                         _ accept: Bool) async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.respondToRequest(
            id: request.id, me: user.id, accept: accept, token: token)
        await cloud.refreshSocial()
    }

    private func find() async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        lookupMessage = nil
        lookupResult = nil
        do {
            // Username first, then invite code (server-resolved).
            if let byName = try await social.lookupByUsername(
                lookup, token: token) {
                lookupResult = byName
            } else if let byCode = try await social
                .lookupByInviteCode(lookup, token: token) {
                lookupResult = byCode
            } else {
                lookupMessage = "No one found with that username "
                    + "or invite code."
            }
        } catch {
            lookupMessage = "Lookup failed. Try again."
        }
    }

    private func sendRequest(to userID: String) async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        do {
            try await social.sendFriendRequest(
                me: user.id, addresseeID: userID, token: token)
            lookupMessage = "Friend request sent."
            lookupResult = nil
            await cloud.refreshSocial()
        } catch let error as CloudSyncFailure {
            lookupMessage = error.text
        } catch {
            lookupMessage = "Could not send the friend request."
        }
    }
}

struct ProfileView: View {
    let userID: String
    @EnvironmentObject private var cloud: CloudStore
    @State private var message: String?
    @State private var reportReason = ""
    @State private var showingReport = false

    private var profile: SocialProfile? {
        cloud.profilesByID[userID]
            ?? (userID == cloud.currentUser?.id
                ? cloud.myProfile : nil)
    }

    var body: some View {
        LearningScreen(profile?.displayName ?? "Profile") {
            if let profile {
                HStack(spacing: 12) {
                    Text(profile.avatarEmoji).font(.largeTitle)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.displayName
                             + (profile.isVerified ? " ✓" : ""))
                            .font(.headline)
                            .foregroundStyle(K.ink.color)
                        MonoCount(
                            text: "@\(profile.username ?? "") · "
                                + "\(profile.totalXP) XP · "
                                + "\(profile.currentStreak)-day streak",
                            size: .footnote)
                        if !profile.school.isEmpty {
                            Text(profile.school).font(.footnote)
                                .foregroundStyle(K.mutedInk.color)
                        }
                    }
                    Spacer()
                }
                if let bio = profile.bio, !bio.isEmpty {
                    Text(bio).foregroundStyle(K.ink.color)
                }
            }
            if let message {
                ErrorBanner(message: message)
            }
            if cloud.isSignedIn, userID != cloud.currentUser?.id {
                PrimaryButton(title: "Message") {
                    Task { await openDM() }
                }
                SecondaryButton(title: "Challenge to a duel") {
                    message = "Pick a deck in the Duels tab to "
                        + "challenge \(cloud.profileName(userID))."
                }
                Button(role: .destructive) {
                    Task { await block() }
                } label: {
                    Text("Block").frame(minHeight: 44)
                }
                Button(role: .destructive) {
                    showingReport = true
                } label: {
                    Text("Report").frame(minHeight: 44)
                }
                .sheet(isPresented: $showingReport) {
                    NavigationStack {
                        LearningScreen("Report") {
                            Text("Reports go to the Knowly "
                                 + "moderator. The person is not "
                                 + "told who reported them.")
                                .foregroundStyle(K.ink.color)
                            TextField("Reason", text: $reportReason)
                                .font(.callout)
                                .frame(minHeight: 44)
                            PrimaryButton(title: "Send report") {
                                Task {
                                    await report()
                                    showingReport = false
                                }
                            }
                            .disabled(reportReason.count < 3)
                        }
                    }
                }
            }
        }
    }

    private func openDM() async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        do {
            _ = try await social.createDM(friendID: userID,
                                          token: token)
            await cloud.refreshSocial()
            message = "Chat opened — find it under Friends › Chats."
        } catch {
            message = "You can only message friends — send a "
                + "friend request first."
        }
    }

    private func block() async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.blockUser(me: user.id, otherID: userID,
                                    token: token)
        await cloud.refreshSocial()
        message = "Blocked. They can no longer message you or "
            + "send friend requests."
    }

    private func report() async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.report(
            reporterID: user.id, reportedUserID: userID,
            messageID: nil, threadID: nil, reason: reportReason,
            token: token)
        message = "Report sent."
    }
}

// MARK: Rooms (study + live)

struct RoomsView: View {
    @EnvironmentObject private var cloud: CloudStore
    @EnvironmentObject private var learning: LearningStore
    @State private var joinCode = ""
    @State private var roomTitle = ""
    @State private var message: String?
    @State private var createdCode: String?
    @State private var joinedLiveRoom: LiveRoom?
    @State private var joinedStudyRoom: StudyRoom?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let message { ErrorBanner(message: message) }
            if let createdCode {
                VStack(alignment: .leading, spacing: 4) {
                    MonoCount(text: createdCode, size: .largeTitle)
                        .accessibilityIdentifier("social.roomCode")
                    Text("Share this code so friends can join.")
                        .font(.footnote)
                        .foregroundStyle(K.mutedInk.color)
                    ShareLink(item: "Join my Knowly room: "
                              + createdCode) {
                        Label("Share code",
                              systemImage: "square.and.arrow.up")
                            .frame(minHeight: 44)
                    }
                }
            }
            SectionHead(title: "Study rooms")
            if cloud.studyRooms.isEmpty {
                EmptyStateView(
                    title: "No rooms",
                    message: "Create one or enter a room code.")
            }
            ForEach(cloud.studyRooms) { room in
                NavigationLink {
                    StudyRoomView(room: room)
                } label: {
                    DraftRow(
                        title: room.title,
                        detail: "\(room.code) · "
                            + "\(room.focusMinutes) min focus",
                        systemImage: "person.3")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("social.studyRoomRow")
            }
            if let joinedLiveRoom {
                NavigationLink {
                    LiveRoomView(room: joinedLiveRoom)
                } label: {
                    DraftRow(title: "Open live room \(joinedLiveRoom.code)",
                             detail: joinedLiveRoom.deckTitle,
                             systemImage: "bolt")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("social.openLiveRoom")
            }
            if let joinedStudyRoom {
                NavigationLink {
                    StudyRoomView(room: joinedStudyRoom)
                } label: {
                    DraftRow(title: "Open \(joinedStudyRoom.title)",
                             detail: joinedStudyRoom.code,
                             systemImage: "person.3")
                }
                .buttonStyle(.plain)
            }
            if cloud.isSignedIn {
                TextField("New study room title", text: $roomTitle)
                    .font(.callout).frame(minHeight: 44)
                PrimaryButton(title: "Create study room") {
                    Task { await createStudyRoom() }
                }
                .disabled(roomTitle.isEmpty)
                SectionHead(title: "Live multiplayer")
                Text("Race friends through a deck together. Live "
                     + "rooms award no XP.")
                    .font(.footnote)
                    .foregroundStyle(K.mutedInk.color)
                if let deck = learning.decks.first {
                    SecondaryButton(
                        title: "Create live room · \(deck.title)") {
                        Task { await createLiveRoom(deck: deck) }
                    }
                } else {
                    Text("Add a deck first to host a live room.")
                        .font(.footnote)
                        .foregroundStyle(K.mutedInk.color)
                }
                SectionHead(title: "Join with code")
                HStack {
                    TextField("ROOM42", text: $joinCode)
                        .font(.callout)
                        .textInputAutocapitalization(.characters)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("social.joinCode")
                    Button("Join study") {
                        Task { await join(study: true) }
                    }
                    .frame(minHeight: 44)
                    Button("Join live") {
                        Task { await join(study: false) }
                    }
                    .frame(minHeight: 44)
                }
                .disabled(joinCode.isEmpty)
            }
        }
    }

    private func createStudyRoom() async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        do {
            let room = try await social.createStudyRoom(
                me: user.id,
                displayName: cloud.myProfile?.displayName
                    ?? "Scholar",
                title: roomTitle, focusMinutes: 25, token: token)
            createdCode = room?.code
            joinedStudyRoom = room
            roomTitle = ""
            await cloud.refreshSocial()
        } catch {
            message = "Could not create the room."
        }
    }

    private func createLiveRoom(deck: DeckModel) async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        do {
            // Deck travels as a share snapshot id: publish the
            // deck payload under a scoped share link first.
            let payload = SharePayload.deck(deck)
            let link = try await social.saveShareLink(
                ownerID: user.id, resourceType: "deck",
                resourceID: deck.id, title: deck.title,
                payload: payload, visibility: "anyone",
                allowedEmails: [], customSlug: nil,
                existingToken: cloud.shareLinks.first {
                    $0.resourceID == deck.id
                }?.shareToken,
                expiresAt: CloudTime.string(
                    Date().addingTimeInterval(86_400)),
                token: token)
            let room = try await social.createLiveRoom(
                me: user.id,
                displayName: cloud.myProfile?.displayName
                    ?? "Scholar",
                deckSnapshotID: link.shareToken,
                deckTitle: deck.title,
                questionCount: min(20, deck.questions.count),
                token: token)
            createdCode = room?.code
            joinedLiveRoom = room
            message = "Live room created. Share the code, then "
                + "open the room below."
        } catch let error as CloudSyncFailure {
            message = error.text
        } catch {
            message = "Could not create the live room."
        }
    }

    private func join(study: Bool) async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        do {
            if study {
                let room = try await social.joinStudyRoom(
                    code: joinCode, me: user.id,
                    displayName: cloud.myProfile?.displayName
                        ?? "Scholar",
                    token: token)
                joinedStudyRoom = room
                message = room.map {
                    "Joined \($0.title). Open it below."
                } ?? "Room not found."
            } else {
                let room = try await social.joinLiveRoom(
                    code: joinCode, me: user.id,
                    displayName: cloud.myProfile?.displayName
                        ?? "Scholar",
                    token: token)
                joinedLiveRoom = room
                message = room.map {
                    "Joined live room \($0.code) · \($0.deckTitle)."
                } ?? "Room not found."
            }
            await cloud.refreshSocial()
        } catch {
            message = "That code didn't work. Check it and "
                + "try again."
        }
    }
}

struct StudyRoomView: View {
    let room: StudyRoom
    @EnvironmentObject private var cloud: CloudStore
    @State private var members: [StudyRoomMember] = []
    @State private var studying = ""
    @State private var message: String?

    var body: some View {
        LearningScreen(room.title) {
            MonoCount(text: room.code, size: .largeTitle)
            Text("\(room.focusMinutes) minute focus blocks"
                 + (room.focusStartedAt != nil
                    ? " · focus running" : ""))
                .foregroundStyle(K.mutedInk.color)
            if let message { ErrorBanner(message: message) }
            SectionHead(title: "In the room")
            ForEach(members, id: \.userID) { member in
                DraftRow(
                    title: member.displayName,
                    detail: (member.isAway ? "Away" : "Here")
                        + (member.studying.isEmpty
                           ? "" : " · \(member.studying)"),
                    systemImage: "person.circle")
            }
            if cloud.isSignedIn {
                HStack {
                    TextField("What are you studying?",
                              text: $studying)
                        .font(.callout).frame(minHeight: 44)
                    Button("Update") {
                        Task { await updateStudying() }
                    }
                    .frame(minHeight: 44)
                }
                if room.hostID == cloud.currentUser?.id {
                    PrimaryButton(title: "Start focus block") {
                        Task { await startFocus() }
                    }
                    SecondaryButton(title: "Close room") {
                        Task { await close() }
                    }
                }
                Button(role: .destructive) {
                    Task { await leave() }
                } label: {
                    Text("Leave room").frame(minHeight: 44)
                }
            }
        }
        .task { await loadMembers() }
        .refreshable { await loadMembers() }
    }

    private func loadMembers() async {
        guard cloud.isSignedIn, let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            members = [StudyRoomMember(row: .object([
                "room_id": .string(room.id),
                "user_id": .string("demo-alex"),
                "display_name": .string("Alex Rivera (demo)"),
                "studying": .string("Biology (demo)"),
                "last_seen": .string(CloudTime.string(Date())),
            ]))].compactMap { $0 }
            return
        }
        members = (try? await social.studyRoomMembers(
            roomID: room.id, token: token)) ?? []
    }

    private func updateStudying() async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.updateStudying(
            roomID: room.id, me: user.id, studying: studying,
            token: token)
        await loadMembers()
    }

    private func startFocus() async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        try? await social.updateStudyRoom(
            id: room.id,
            patch: ["focus_started_at": .string(
                CloudTime.string(Date()))],
            token: token)
        message = "Focus block started."
    }

    private func close() async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        try? await social.updateStudyRoom(
            id: room.id, patch: ["status": .string("closed")],
            token: token)
        await cloud.refreshSocial()
        message = "Room closed."
    }

    private func leave() async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.leaveStudyRoom(
            roomID: room.id, me: user.id, token: token)
        await cloud.refreshSocial()
        message = "Left the room."
    }
}

// MARK: Duels

struct DuelsView: View {
    @EnvironmentObject private var cloud: CloudStore
    @EnvironmentObject private var learning: LearningStore
    @State private var message: String?

    private var me: String { cloud.currentUser?.id ?? "demo-me" }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let message { ErrorBanner(message: message) }
            let mine = cloud.duels.filter { $0.isMyTurn(me: me) }
            let theirs = cloud.duels.filter {
                ($0.status == "pending" || $0.status == "active")
                    && !$0.isMyTurn(me: me)
            }
            let finished = cloud.duels.filter {
                $0.status == "completed" || $0.status == "declined"
                    || $0.status == "expired"
            }
            duelSection("Your turn", mine)
            duelSection("Their turn", theirs)
            duelSection("Finished", finished)
            if cloud.duels.isEmpty {
                EmptyStateView(
                    title: "No duels yet",
                    message: "Challenge a friend below. Same "
                        + "questions, same seed — score, then "
                        + "time, then hints decides.")
            }
            if cloud.isSignedIn, let deck = learning.decks.first {
                SectionHead(title: "Challenge a friend")
                ForEach(cloud.friendIDs, id: \.self) { friendID in
                    HStack {
                        Text(cloud.profileName(friendID))
                            .foregroundStyle(K.ink.color)
                        Spacer()
                        Button("Challenge · \(deck.title)") {
                            Task {
                                await challenge(friendID, deck: deck)
                            }
                        }
                        .frame(minHeight: 44)
                    }
                }
                if cloud.friendIDs.isEmpty {
                    Text("Add a friend first.")
                        .font(.footnote)
                        .foregroundStyle(K.mutedInk.color)
                }
            }
        }
    }

    @ViewBuilder
    private func duelSection(_ title: String,
                             _ duels: [Duel]) -> some View {
        if !duels.isEmpty {
            SectionHead(title: title)
            ForEach(duels) { duel in
                NavigationLink {
                    DuelPlayView(duel: duel)
                } label: {
                    DraftRow(
                        title: "\(duel.deckTitle) vs "
                            + cloud.profileName(
                                duel.opponentID(me: me)),
                        detail: duelDetail(duel),
                        systemImage: "bolt")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("social.duelRow")
            }
        }
    }

    private func duelDetail(_ duel: Duel) -> String {
        switch duel.status {
        case "completed":
            if duel.winnerID == me { return "You won" }
            if duel.winnerID == nil { return "Draw" }
            return "\(cloud.profileName(duel.opponentID(me: me))) won"
        case "declined": return "Declined"
        case "expired": return "Expired"
        default:
            return duel.isMyTurn(me: me) ? "Your turn"
                                         : "Waiting for them"
        }
    }

    private func challenge(_ friendID: String,
                           deck: DeckModel) async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        do {
            let payload = SharePayload.deck(deck)
            let link = try await social.saveShareLink(
                ownerID: user.id, resourceType: "deck",
                resourceID: deck.id, title: deck.title,
                payload: payload, visibility: "anyone",
                allowedEmails: [], customSlug: nil,
                existingToken: cloud.shareLinks.first {
                    $0.resourceID == deck.id
                }?.shareToken,
                expiresAt: CloudTime.string(
                    Date().addingTimeInterval(7 * 86_400)),
                token: token)
            _ = try await social.createDuel(
                me: user.id, challengedID: friendID,
                deckSnapshotID: link.shareToken,
                deckTitle: deck.title,
                questionCount: min(20, deck.questions.count),
                token: token)
            message = "Challenge sent."
            await cloud.refreshSocial()
        } catch let error as CloudSyncFailure {
            message = error.text
        } catch {
            message = "Could not create the duel."
        }
    }
}

/// Play a duel: questions come from the shared deck snapshot both
/// sides hold (seeded order), answers post my score/time/hints;
/// the server guard recomputes the winner. +25 XP win bonus is
/// local-only per Fred's rule and is not claimed here.
struct DuelPlayView: View {
    let duel: Duel
    @EnvironmentObject private var cloud: CloudStore
    @State private var questions: [JSONValue] = []
    @State private var index = 0
    @State private var correct = 0
    @State private var startedAt = Date()
    @State private var message: String?
    @State private var finished = false

    private var me: String { cloud.currentUser?.id ?? "demo-me" }

    var body: some View {
        LearningScreen(duel.deckTitle) {
            if let message { ErrorBanner(message: message) }
            if finished {
                EmptyStateView(
                    title: "Result posted",
                    message: "Score \(correct) of "
                        + "\(questions.count). The winner is "
                        + "decided on the server once both sides "
                        + "have played.")
            } else if questions.isEmpty {
                EmptyStateView(
                    title: "Loading questions",
                    message: "Fetching the shared deck snapshot…")
            } else if index < questions.count {
                let question = questions[index]
                MonoCount(
                    text: "Question \(index + 1) of "
                        + "\(questions.count)",
                    size: .footnote)
                Text(question["question"]?.stringValue ?? "")
                    .font(.headline).foregroundStyle(K.ink.color)
                ForEach(options(question), id: \.self) { option in
                    SecondaryButton(title: option) {
                        answer(option, question: question)
                    }
                }
            }
            if duel.status == "pending",
               duel.challengedID == me, !finished {
                Button(role: .destructive) {
                    Task { await decline() }
                } label: {
                    Text("Decline duel").frame(minHeight: 44)
                }
            }
        }
        .task { await loadQuestions() }
    }

    private func options(_ question: JSONValue) -> [String] {
        var options = question["options"]?.arrayValue?
            .compactMap(\.stringValue) ?? []
        if options.isEmpty,
           let answer = question["answer"]?.stringValue {
            options = [answer]
        }
        return options
    }

    private func answer(_ option: String, question: JSONValue) {
        if option == question["answer"]?.stringValue {
            correct += 1
        }
        index += 1
        if index >= questions.count {
            Task { await submit() }
        }
    }

    private func loadQuestions() async {
        guard cloud.isSignedIn, let social = cloud.social else {
            questions = [.object([
                "question": .string("Demo question?"),
                "answer": .string("Yes"),
                "options": .array([.string("Yes"), .string("No")]),
            ])]
            startedAt = Date()
            return
        }
        do {
            let (_, token) = try await cloud.token()
            let shared = try await social.readSharedResource(
                identifier: duel.deckSnapshotID, token: token)
            var all = shared?.payload["questions"]?.arrayValue ?? []
            // Seeded order: stable hash of seed+question id so
            // both sides face the same questions.
            all.sort {
                seededKey($0) < seededKey($1)
            }
            questions = Array(all.prefix(
                max(1, duel.questionCount)))
            startedAt = Date()
            if questions.isEmpty {
                message = "The shared deck snapshot is unavailable."
            }
        } catch {
            message = "Could not load the duel questions."
        }
    }

    private func seededKey(_ question: JSONValue) -> String {
        SyncCodec.sha256Hex(Data(
            (duel.seed + (question["id"]?.stringValue ?? ""))
                .utf8))
    }

    private func submit() async {
        finished = true
        guard cloud.isSignedIn, let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        do {
            try await social.submitDuelResult(
                duel: duel, me: user.id, score: correct,
                timeMs: Int(Date().timeIntervalSince(startedAt)
                            * 1000),
                hints: 0, token: token)
            await cloud.refreshSocial()
        } catch {
            message = "Could not post your result."
        }
    }

    private func decline() async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.setDuelStatus(
            id: duel.id, status: "declined",
            extraFilters: [.eq("challenged_id", user.id),
                           .eq("status", "pending")],
            token: token)
        await cloud.refreshSocial()
        finished = true
        message = "Duel declined."
    }
}

// MARK: Leagues + streak races

struct LeaguesView: View {
    @EnvironmentObject private var cloud: CloudStore
    @State private var message: String?

    private var me: String { cloud.currentUser?.id ?? "demo-me" }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let message { ErrorBanner(message: message) }
            SectionHead(title: "Weekly league")
            if !cloud.privacy.joinLeagues {
                EmptyStateView(
                    title: "You're not in leagues",
                    message: "League appearance is off in "
                        + "Privacy on this device.")
            } else if cloud.standings.isEmpty {
                EmptyStateView(
                    title: "No league XP yet",
                    message: "Study this week and sync to appear "
                        + "here with your friends.")
            } else {
                ForEach(cloud.standings) { standing in
                    DraftRow(
                        title: "#\(standing.rank) "
                            + cloud.profileName(standing.userID),
                        detail: "\(standing.xp) XP this week",
                        systemImage: "trophy")
                    .accessibilityIdentifier("social.leagueRow")
                }
            }
            Text("Week starts Monday. "
                 + "Resets \(resetLine()).")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            SectionHead(title: "Streak races")
            if cloud.races.isEmpty {
                EmptyStateView(
                    title: "No streak races",
                    message: "Race a friend to study every day "
                        + "for 7, 14 or 30 days. First missed "
                        + "day loses.")
            }
            ForEach(cloud.races) { race in
                VStack(alignment: .leading, spacing: 6) {
                    DraftRow(
                        title: "\(race.durationDays)-day race vs "
                            + cloud.profileName(
                                race.opponentID(me: me)),
                        detail: race.status.capitalized,
                        systemImage: "flame")
                    if cloud.isSignedIn {
                        HStack {
                            if race.status == "pending",
                               race.playerBID == me {
                                Button("Accept race") {
                                    Task { await accept(race) }
                                }
                                .frame(minHeight: 44)
                            }
                            if race.status == "active" {
                                Button("I studied today") {
                                    Task { await markDay(race) }
                                }
                                .frame(minHeight: 44)
                            }
                            if race.status == "pending"
                                || race.status == "active" {
                                Button("Cancel", role: .destructive) {
                                    Task { await cancel(race) }
                                }
                                .frame(minHeight: 44)
                            }
                        }
                    }
                }
            }
            if cloud.isSignedIn, !cloud.friendIDs.isEmpty {
                SectionHead(title: "Start a race")
                ForEach(cloud.friendIDs, id: \.self) { friendID in
                    HStack {
                        Text(cloud.profileName(friendID))
                            .foregroundStyle(K.ink.color)
                        Spacer()
                        ForEach([7, 14, 30], id: \.self) { days in
                            Button("\(days)d") {
                                Task {
                                    await createRace(
                                        friendID, days: days)
                                }
                            }
                            .frame(minWidth: 44, minHeight: 44)
                        }
                    }
                }
            }
        }
    }

    private func resetLine() -> String {
        let start = SocialService.currentWeekStart()
        return "after the week of \(start)"
    }

    private func accept(_ race: StreakRace) async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        try? await social.acceptStreakRace(race: race, token: token)
        await cloud.refreshSocial()
    }

    private func markDay(_ race: StreakRace) async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.markRaceDayStudied(
            raceID: race.id, me: user.id, token: token)
        message = "Today counted. Keep the streak alive."
    }

    private func cancel(_ race: StreakRace) async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        try? await social.cancelStreakRace(id: race.id,
                                           token: token)
        await cloud.refreshSocial()
    }

    private func createRace(_ friendID: String, days: Int) async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.createStreakRace(
            me: user.id, opponentID: friendID, durationDays: days,
            token: token)
        message = "Race challenge sent."
        await cloud.refreshSocial()
    }
}

// MARK: Share links + published decks

/// ShareSnapshot payload builder (web share-content.ts shape).
enum SharePayload {
    static func deck(_ deck: DeckModel) -> JSONValue {
        .object([
            "resourceType": .string("deck"),
            "title": .string(deck.title),
            "subject": .string(deck.subject),
            "description": .string(deck.deckDescription ?? ""),
            "color": .string(deck.color),
            "tags": .array(deck.tags.map(JSONValue.string)),
            "questions": deck.payload["questions"] ?? .array([]),
        ])
    }
}

struct ShareLinksView: View {
    @EnvironmentObject private var cloud: CloudStore
    @EnvironmentObject private var learning: LearningStore
    @State private var message: String?
    @State private var openIdentifier = ""
    @State private var openedTitle: String?

    var body: some View {
        LearningScreen("Share links") {
            if let message { ErrorBanner(message: message) }
            if cloud.shareLinks.isEmpty {
                EmptyStateView(
                    title: "No share links",
                    message: "Share a deck below; anyone with "
                        + "the link can preview it, and you can "
                        + "revoke it any time.")
            }
            ForEach(cloud.shareLinks) { link in
                VStack(alignment: .leading, spacing: 6) {
                    DraftRow(
                        title: link.title,
                        detail: "\(link.resourceType) · "
                            + "\(link.visibility)"
                            + (link.customSlug.map {
                                " · /\($0)" } ?? ""),
                        systemImage: "link")
                    HStack {
                        ShareLink(
                            item: "https://sols-knowly.vercel.app"
                                + "/share/\(link.customSlug ?? link.shareToken)") {
                            Label("Share",
                                  systemImage:
                                    "square.and.arrow.up")
                                .frame(minHeight: 44)
                        }
                        Spacer()
                        Button("Revoke", role: .destructive) {
                            Task { await revoke(link) }
                        }
                        .frame(minHeight: 44)
                    }
                }
                .accessibilityIdentifier("social.shareLinkRow")
            }
            if cloud.isSignedIn, let deck = learning.decks.first {
                SectionHead(title: "Share a deck")
                PrimaryButton(title: "Share \(deck.title)") {
                    Task { await share(deck) }
                }
            }
            SectionHead(title: "Open a shared link")
            HStack {
                TextField("Token or custom slug",
                          text: $openIdentifier)
                    .font(.callout)
                    .autocapitalization(.none)
                    .frame(minHeight: 44)
                Button("Open") { Task { await open() } }
                    .frame(minHeight: 44)
                    .disabled(openIdentifier.isEmpty)
            }
            if let openedTitle {
                DraftRow(title: openedTitle,
                         detail: "Shared resource preview",
                         systemImage: "eye")
            }
            NavigationLink { PublishedDecksView() } label: {
                DraftRow(title: "Published decks",
                         detail: "Public library · remix",
                         systemImage: "books.vertical")
            }
            .buttonStyle(.plain)
        }
        .task {
            if cloud.isSignedIn { await cloud.refreshSocial() }
        }
    }

    private func share(_ deck: DeckModel) async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        do {
            _ = try await social.saveShareLink(
                ownerID: user.id, resourceType: "deck",
                resourceID: deck.id, title: deck.title,
                payload: SharePayload.deck(deck),
                visibility: "anyone", allowedEmails: [],
                customSlug: nil,
                existingToken: cloud.shareLinks.first {
                    $0.resourceID == deck.id
                }?.shareToken,
                expiresAt: nil, token: token)
            message = "Share link ready above."
            await cloud.refreshSocial()
        } catch let error as CloudSyncFailure {
            message = error.text
        } catch {
            message = "Could not create the share link."
        }
    }

    private func revoke(_ link: ShareLinkRow) async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.deleteShareLink(
            ownerID: user.id, resourceType: link.resourceType,
            resourceID: link.resourceID, token: token)
        await cloud.refreshSocial()
    }

    private func open() async {
        guard let social = cloud.social else {
            message = "Sharing isn't set up in this build."
            return
        }
        let token = try? await cloud.token().token
        do {
            if let shared = try await social.readSharedResource(
                identifier: openIdentifier.trimmingCharacters(
                    in: .whitespaces),
                token: token) {
                openedTitle = shared.title
                message = nil
            } else {
                openedTitle = nil
                message = "That link isn't available — it may "
                    + "have expired or been revoked."
            }
        } catch {
            message = "Could not load the shared resource."
        }
    }
}

struct PublishedDecksView: View {
    @EnvironmentObject private var cloud: CloudStore
    @EnvironmentObject private var learning: LearningStore
    @State private var decks: [PublishedDeckRow] = []
    @State private var search = ""
    @State private var message: String?

    var body: some View {
        LearningScreen("Published decks") {
            if let message { ErrorBanner(message: message) }
            HStack {
                TextField("Search published decks", text: $search)
                    .font(.callout).frame(minHeight: 44)
                Button("Search") { Task { await load() } }
                    .frame(minHeight: 44)
            }
            if decks.isEmpty {
                EmptyStateView(
                    title: "Nothing published yet",
                    message: "Published decks from the community "
                        + "appear here.")
            }
            ForEach(decks) { deck in
                VStack(alignment: .leading, spacing: 6) {
                    DraftRow(
                        title: deck.title,
                        detail: "\(deck.subject) · "
                            + "\(deck.questionCount) cards · "
                            + "\(deck.remixCount) remixes",
                        systemImage: "books.vertical")
                    if cloud.isSignedIn {
                        HStack {
                            Button("Remix into my library") {
                                Task { await remix(deck) }
                            }
                            .frame(minHeight: 44)
                            if deck.ownerID == cloud.currentUser?.id {
                                Spacer()
                                Button("Unpublish",
                                       role: .destructive) {
                                    Task { await unpublish(deck) }
                                }
                                .frame(minHeight: 44)
                            }
                        }
                    }
                }
            }
            if cloud.isSignedIn, let deck = learning.decks.first {
                SectionHead(title: "Publish")
                PrimaryButton(title: "Publish \(deck.title)") {
                    Task { await publish(deck) }
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard cloud.isSignedIn, let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        decks = (try? await social.publishedDecks(
            search: search.isEmpty ? nil : search,
            token: token)) ?? []
    }

    private func publish(_ deck: DeckModel) async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.publishDeck(
            ownerID: user.id, title: deck.title,
            subject: deck.subject,
            description: deck.deckDescription ?? "",
            tags: deck.tags, questionCount: deck.questions.count,
            payload: SharePayload.deck(deck),
            sourceDeckID: deck.id, token: token)
        message = "Published."
        await load()
    }

    private func unpublish(_ deck: PublishedDeckRow) async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.unpublishDeck(
            id: deck.id, ownerID: user.id, token: token)
        await load()
    }

    private func remix(_ deck: PublishedDeckRow) async {
        // Import the snapshot as a new local deck through the
        // learning store's payload path; count bump is
        // best-effort and server-guarded against self-remix.
        var payload = deck.payload
        payload.set("id", .string(UUID().uuidString))
        payload.set("title", .string(deck.title))
        payload.set("subject", .string(deck.subject))
        payload.set("questions",
                    deck.payload["questions"] ?? .array([]))
        payload.set("resourceType", nil)
        if let json = try? payload.serializedData(),
           let text = String(data: json, encoding: .utf8) {
            _ = await learning.importDeck(json: text)
        }
        if let social = cloud.social,
           let (_, token) = try? await cloud.token() {
            await social.incrementRemixCount(
                publishedID: deck.id, token: token)
        }
        message = "Remixed into your library."
    }
}
