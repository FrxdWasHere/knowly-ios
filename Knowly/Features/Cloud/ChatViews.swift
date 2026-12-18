import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// Chat thread (draft 2.16): bubbles with sender/time/read state,
// composer with attachment button, typing indicator (static text
// under Potato/Reduce Motion), reactions, edit/delete-for-me/pin,
// group management, block/report in the menu. Attachments live in
// the private bucket; signed URLs are fetched per view and never
// persisted. Offline: composer disabled with plain copy.

struct ChatThreadView: View {
    let thread: ChatThread
    @EnvironmentObject private var cloud: CloudStore
    @EnvironmentObject private var deviceSettings: DeviceLocalSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var messages: [ChatMessage] = []
    @State private var members: [ChatThreadMember] = []
    @State private var reactions: [ChatReaction] = []
    @State private var draft = ""
    @State private var message: String?
    @State private var photoItem: PhotosPickerItem?
    @State private var showingPhotoPicker = false
    @State private var showingFileImporter = false
    @State private var signedURLs: [String: URL] = [:]
    @State private var editingMessage: ChatMessage?
    @State private var editDraft = ""

    private var me: String { cloud.currentUser?.id ?? "demo-me" }
    private var title: String {
        if thread.kind == "group" { return thread.title ?? "Group" }
        let other = members.first { $0.userID != me }
        return other.map { cloud.profileName($0.userID) } ?? "Chat"
    }
    private var typingNames: [String] {
        (cloud.typingByThread[thread.id] ?? [])
            .map { cloud.profileName($0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let message {
                            ErrorBanner(message: message)
                        }
                        if messages.isEmpty {
                            EmptyStateView(
                                title: "No messages yet",
                                message: "Say hello below.")
                        }
                        ForEach(visibleMessages) { chatMessage in
                            bubble(chatMessage)
                                .id(chatMessage.id)
                        }
                        if !typingNames.isEmpty {
                            Text(typingLabel)
                                .font(.footnote)
                                .foregroundStyle(K.mutedInk.color)
                                .accessibilityLabel(typingLabel)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                }
                .onChange(of: messages.count) { _ in
                    if let last = visibleMessages.last {
                        withAnimation(
                            deviceSettings.potatoMode || reduceMotion
                                ? nil : .easeOut(duration: 0.2)) {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }
            composer
        }
        .background(K.paper.color.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(K.paper.color, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if thread.kind == "group" {
                        NavigationLink("Group members") {
                            GroupMembersView(thread: thread,
                                             members: members)
                        }
                    }
                    Button(muted ? "Unmute thread" : "Mute thread") {
                        Task { await toggleMute() }
                    }
                    if let other = members.first(
                        where: { $0.userID != me }) {
                        Button("Block", role: .destructive) {
                            Task { await block(other.userID) }
                        }
                        Button("Report", role: .destructive) {
                            Task { await report(other.userID) }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Conversation options")
            }
        }
        .task {
            cloud.subscribeThreadPresence(threadID: thread.id)
            await load()
            await markRead()
        }
        .onDisappear {
            cloud.sendTyping(threadID: thread.id, isTyping: false)
            cloud.unsubscribeThreadPresence(threadID: thread.id)
        }
        .refreshable { await load() }
        .photosPicker(isPresented: $showingPhotoPicker,
                      selection: $photoItem, matching: .images)
        .fileImporter(isPresented: $showingFileImporter,
                      allowedContentTypes: [.item]) { result in
            if case .success(let url) = result {
                Task { await sendFile(url) }
            }
        }
        .onChange(of: photoItem) { item in
            guard let item else { return }
            Task { await sendPhoto(item) }
        }
        .sheet(item: $editingMessage) { chatMessage in
            NavigationStack {
                LearningScreen("Edit message") {
                    TextField("Message", text: $editDraft)
                        .font(.callout).frame(minHeight: 44)
                    PrimaryButton(title: "Save") {
                        Task {
                            await edit(chatMessage)
                            editingMessage = nil
                        }
                    }
                }
            }
        }
    }

    private var muted: Bool {
        members.first { $0.userID == me }?.muted ?? false
    }

    private var visibleMessages: [ChatMessage] {
        messages.filter { !$0.deletedFor.contains(me) }
    }

    private var typingLabel: String {
        switch typingNames.count {
        case 1: return "\(typingNames[0]) is typing"
        case 2: return "\(typingNames[0]) and "
            + "\(typingNames[1]) are typing"
        default: return "Several people are typing"
        }
    }

    @ViewBuilder
    private func bubble(_ chatMessage: ChatMessage) -> some View {
        let mine = chatMessage.senderID == me
        VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
            Text("\(cloud.profileName(chatMessage.senderID)), "
                 + "\(timeLine(chatMessage))"
                 + (chatMessage.editedAt != nil ? ", edited" : "")
                 + (chatMessage.pinnedAt != nil ? ", pinned" : ""))
                .font(.caption)
                .foregroundStyle(K.mutedInk.color)
            if chatMessage.kind != "text",
               let marker = chatMessage.attachmentURL {
                attachmentView(marker: marker,
                               name: chatMessage.attachmentName)
            }
            if !chatMessage.body.isEmpty {
                Text(chatMessage.body)
                    .padding(12)
                    .background(mine ? K.coralInk.color
                                     : K.surface2.color)
                    .foregroundStyle(mine ? K.onAccent.color
                                          : K.ink.color)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            let messageReactions = reactions.filter {
                $0.messageID == chatMessage.id
            }
            if !messageReactions.isEmpty {
                Text(messageReactions.map(\.emoji).joined(separator: " "))
                    .font(.footnote)
                    .accessibilityLabel(
                        "Reactions: "
                        + messageReactions.map(\.emoji)
                            .joined(separator: ", "))
            }
            if mine {
                Text(readState(chatMessage))
                    .font(.caption)
                    .foregroundStyle(K.mutedInk.color)
            }
        }
        .frame(maxWidth: .infinity,
               alignment: mine ? .trailing : .leading)
        .contextMenu {
            Button("React ❤️") {
                Task { await react(chatMessage, emoji: "❤️") }
            }
            Button("React 👍") {
                Task { await react(chatMessage, emoji: "👍") }
            }
            Button(chatMessage.pinnedAt == nil ? "Pin" : "Unpin") {
                Task { await pin(chatMessage) }
            }
            if mine {
                Button("Edit") {
                    editDraft = chatMessage.body
                    editingMessage = chatMessage
                }
                Button("Unsend", role: .destructive) {
                    Task { await unsend(chatMessage) }
                }
            }
            Button("Delete for me", role: .destructive) {
                Task { await deleteForMe(chatMessage) }
            }
            Button("Report", role: .destructive) {
                Task {
                    await report(chatMessage.senderID,
                                 messageID: chatMessage.id)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(cloud.profileName(chatMessage.senderID)), "
            + "\(timeLine(chatMessage)), \(chatMessage.body)"
            + (mine ? ", \(readState(chatMessage))" : ""))
    }

    @ViewBuilder
    private func attachmentView(marker: String,
                                name: String?) -> some View {
        if let url = signedURLs[marker] {
            Link(destination: url) {
                Label(name ?? "Attachment",
                      systemImage: "paperclip")
                    .frame(minHeight: 44)
            }
        } else {
            Button {
                Task { await resolveAttachment(marker) }
            } label: {
                Label(name ?? "Load attachment",
                      systemImage: "paperclip")
                    .frame(minHeight: 44)
            }
        }
    }

    private var composer: some View {
        HStack(spacing: 8) {
            Menu {
                Button {
                    showingPhotoPicker = true
                } label: {
                    Label("Photo", systemImage: "photo")
                }
                Button {
                    showingFileImporter = true
                } label: {
                    Label("File", systemImage: "doc")
                }
            } label: {
                Image(systemName: "paperclip")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Attach photo or file")
            .disabled(!cloud.isSignedIn)
            TextField(cloud.isSignedIn
                      ? "Message"
                      : "Offline. Messages can't be sent.",
                      text: $draft)
                .font(.callout)
                .frame(minHeight: 44)
                .disabled(!cloud.isSignedIn)
                .accessibilityIdentifier("chat.composer")
                .onChange(of: draft) { value in
                    cloud.sendTyping(threadID: thread.id,
                                     isTyping: !value.isEmpty)
                }
            Button("Send") { Task { await send() } }
                .frame(minHeight: 44)
                .disabled(draft.trimmingCharacters(
                    in: .whitespaces).isEmpty || !cloud.isSignedIn)
                .accessibilityIdentifier("chat.send")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(K.paper.color)
        .overlay(Rectangle().fill(K.hairline.color).frame(height: 1),
                 alignment: .top)
        .foregroundStyle(K.ink.color)
    }

    private func timeLine(_ chatMessage: ChatMessage) -> String {
        guard let date = CloudTime.parse(chatMessage.createdAt)
        else { return "" }
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: date)
    }

    /// Read state from members' last_read_at (receipts are
    /// reciprocal: with receipts off we neither send nor claim).
    private func readState(_ chatMessage: ChatMessage) -> String {
        guard cloud.privacy.sendReadReceipts else { return "Sent" }
        guard let sent = CloudTime.parse(chatMessage.createdAt)
        else { return "Sent" }
        let others = members.filter { $0.userID != me }
        let readers = others.filter {
            (CloudTime.parse($0.lastReadAt) ?? .distantPast) >= sent
        }
        if !others.isEmpty, readers.count == others.count {
            return "Read"
        }
        return readers.isEmpty ? "Sent" : "Read by some"
    }

    // MARK: Actions

    private func load() async {
        if cloud.demoSocialActive {
            members = cloud.memberships.filter {
                $0.threadID == thread.id
            }
            messages = [ChatMessage(row: .object([
                "id": .string("demo-message"),
                "thread_id": .string(thread.id),
                "sender_id": .string("demo-alex"),
                "body": .string("Ready for the duel? (demo)"),
                "created_at": .string(CloudTime.string(Date())),
            ]))].compactMap { $0 }
            return
        }
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            message = "Social couldn't be reached. "
                + "Studying isn't affected."
            return
        }
        do {
            members = try await social.threadMembers(
                threadID: thread.id, token: token)
            messages = try await social.messages(
                threadID: thread.id, token: token)
            reactions = try await social.reactions(
                threadMessageIDs: messages.map(\.id), token: token)
        } catch {
            message = "Social couldn't be reached. "
                + "Studying isn't affected."
        }
    }

    private func markRead() async {
        guard cloud.privacy.sendReadReceipts,
              let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        _ = try? await social.markThreadRead(
            threadID: thread.id, token: token)
    }

    private func send() async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        let body = draft
        draft = ""
        cloud.sendTyping(threadID: thread.id, isTyping: false)
        do {
            _ = try await social.sendMessage(
                threadID: thread.id, senderID: user.id, body: body,
                token: token)
            await load()
            await cloud.refreshSocial()
        } catch let error as CloudSyncFailure {
            message = error.text
            draft = body
        } catch {
            message = "Message could not be sent."
            draft = body
        }
    }

    private func sendPhoto(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(
            type: Data.self) else { return }
        await sendAttachment(data: data, ext: "jpg",
                             contentType: "image/jpeg",
                             kind: "image", name: "Photo")
    }

    private func sendFile(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        guard let data = try? Data(contentsOf: url) else {
            message = "That file could not be read."
            return
        }
        let type = UTType(filenameExtension: url.pathExtension)
        await sendAttachment(
            data: data, ext: url.pathExtension,
            contentType: type?.preferredMIMEType
                ?? "application/octet-stream",
            kind: "file", name: url.lastPathComponent)
    }

    private func sendAttachment(data: Data, ext: String,
                                contentType: String, kind: String,
                                name: String) async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        do {
            let marker = try await social.uploadChatAttachment(
                threadID: thread.id, userID: user.id, data: data,
                fileExtension: ext, contentType: contentType,
                token: token)
            _ = try await social.sendMessage(
                threadID: thread.id, senderID: user.id, body: "",
                kind: kind, attachmentMarker: marker,
                attachmentName: name, token: token)
            await load()
        } catch let error as CloudSyncFailure {
            message = error.text
        } catch {
            message = "Attachment could not be sent."
        }
    }

    private func resolveAttachment(_ marker: String) async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        // Signed URLs expire (1 h) and are kept only in memory.
        if let url = try? await social.signedAttachmentURL(
            marker: marker, token: token) {
            signedURLs[marker] = url
        } else {
            message = "That attachment isn't available."
        }
    }

    private func react(_ chatMessage: ChatMessage,
                       emoji: String) async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.toggleReaction(
            messageID: chatMessage.id, userID: user.id,
            emoji: emoji, token: token)
        await load()
    }

    private func pin(_ chatMessage: ChatMessage) async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        try? await social.setMessagePin(
            id: chatMessage.id,
            pinned: chatMessage.pinnedAt == nil, token: token)
        await load()
    }

    private func edit(_ chatMessage: ChatMessage) async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        try? await social.editMessage(
            id: chatMessage.id, body: editDraft, token: token)
        await load()
    }

    private func unsend(_ chatMessage: ChatMessage) async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.deleteOwnMessage(
            id: chatMessage.id, senderID: user.id, token: token)
        await load()
    }

    private func deleteForMe(_ chatMessage: ChatMessage) async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        try? await social.deleteMessageForMe(
            id: chatMessage.id, token: token)
        await load()
    }

    private func toggleMute() async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        try? await social.setThreadMuted(
            threadID: thread.id, muted: !muted, token: token)
        await load()
    }

    private func block(_ userID: String) async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.blockUser(me: user.id, otherID: userID,
                                    token: token)
        await cloud.refreshSocial()
        message = "Blocked."
    }

    private func report(_ userID: String,
                        messageID: String? = nil) async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.report(
            reporterID: user.id, reportedUserID: userID,
            messageID: messageID, threadID: thread.id,
            reason: "Reported from chat", token: token)
        message = "Report sent."
    }
}

struct GroupMembersView: View {
    let thread: ChatThread
    let members: [ChatThreadMember]
    @EnvironmentObject private var cloud: CloudStore
    @State private var newTitle = ""
    @State private var message: String?

    private var me: String { cloud.currentUser?.id ?? "" }
    private var iAmAdmin: Bool {
        members.first { $0.userID == me }?.role == "admin"
    }

    var body: some View {
        LearningScreen("Group members") {
            if let message { ErrorBanner(message: message) }
            ForEach(members, id: \.userID) { member in
                HStack {
                    DraftRow(
                        title: cloud.profileName(member.userID),
                        detail: member.role,
                        systemImage: "person.circle")
                    if iAmAdmin, member.userID != me {
                        Button("Remove", role: .destructive) {
                            Task { await remove(member.userID) }
                        }
                        .frame(minHeight: 44)
                    }
                }
            }
            if cloud.isSignedIn {
                SectionHead(title: "Add a friend")
                ForEach(cloud.friendIDs.filter { friendID in
                    !members.contains { $0.userID == friendID }
                }, id: \.self) { friendID in
                    HStack {
                        Text(cloud.profileName(friendID))
                            .foregroundStyle(K.ink.color)
                        Spacer()
                        Button("Add") {
                            Task { await add(friendID) }
                        }
                        .frame(minHeight: 44)
                    }
                }
                if iAmAdmin {
                    SectionHead(title: "Group settings")
                    HStack {
                        TextField("Group name", text: $newTitle)
                            .font(.callout).frame(minHeight: 44)
                        Button("Rename") {
                            Task { await rename() }
                        }
                        .frame(minHeight: 44)
                        .disabled(newTitle.isEmpty)
                    }
                    Button(role: .destructive) {
                        Task { await deleteGroup() }
                    } label: {
                        Text("Delete group").frame(minHeight: 44)
                    }
                }
                Button(role: .destructive) {
                    Task { await leave() }
                } label: {
                    Text("Leave group").frame(minHeight: 44)
                }
            }
        }
    }

    private func add(_ userID: String) async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        do {
            try await social.addGroupMember(
                threadID: thread.id, userID: userID, token: token)
            message = "Member added."
            await cloud.refreshSocial()
        } catch {
            message = "You can only add friends to a group."
        }
    }

    private func remove(_ userID: String) async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        try? await social.removeGroupMember(
            threadID: thread.id, userID: userID, token: token)
        await cloud.refreshSocial()
    }

    private func rename() async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        try? await social.renameGroup(
            threadID: thread.id, title: newTitle, token: token)
        await cloud.refreshSocial()
        message = "Group renamed."
    }

    private func deleteGroup() async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        try? await social.deleteGroup(threadID: thread.id,
                                      token: token)
        await cloud.refreshSocial()
        message = "Group deleted."
    }

    private func leave() async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        try? await social.leaveGroup(threadID: thread.id,
                                     token: token)
        await cloud.refreshSocial()
        message = "Left the group."
    }
}
