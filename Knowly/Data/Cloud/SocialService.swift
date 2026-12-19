import Foundation

// Social data service: friends/profiles, chat + attachments,
// activity, study rooms, live multiplayer, duels, leagues, streak
// races, share links, published decks, bulletin, reports/blocks.
// Every call carries the session token; RLS + guard triggers are
// the authorization boundary (client ids are never trusted).
// RPC argument names match the web call sites exactly.

final class SocialService {
    private let client: SupabaseClient
    init(client: SupabaseClient) { self.client = client }

    typealias Filter = SupabaseClient.Filter

    // MARK: Profiles

    func myProfile(userID: String, token: String) async throws
        -> SocialProfile? {
        let row = try await client.selectOne(
            table: "profiles", filters: [.eq("id", userID)],
            accessToken: token)
        return row.flatMap(SocialProfile.init(row:))
    }

    func profiles(ids: [String], token: String) async throws
        -> [SocialProfile] {
        guard !ids.isEmpty else { return [] }
        let rows = try await client.select(
            table: "profiles", filters: [.in("id", ids)],
            accessToken: token)
        return rows.compactMap(SocialProfile.init(row:))
    }

    /// Create/refresh my profile row from local settings + showcase
    /// stats. is_verified is never sent (server guard freezes it).
    func upsertMyProfile(userID: String, displayName: String,
                         gradeLevel: String, school: String,
                         totalXP: Int, currentStreak: Int,
                         longestStreak: Int,
                         token: String) async throws {
        let row = JSONValue.object([
            "id": .string(userID),
            "display_name": .string(
                displayName.isEmpty ? "Scholar" : displayName),
            "grade_level": .string(gradeLevel),
            "school": .string(school),
            "total_xp": .number(Double(totalXP)),
            "current_streak": .number(Double(currentStreak)),
            "longest_streak": .number(Double(longestStreak)),
            "updated_at": .string(CloudTime.string(Date())),
        ])
        try await client.insert(table: "profiles", rows: [row],
                                onConflict: "id", returning: false,
                                accessToken: token)
    }

    func updateProfileFields(userID: String,
                             fields: [String: JSONValue],
                             token: String) async throws {
        var patch = fields
        patch["updated_at"] = .string(CloudTime.string(Date()))
        _ = try await client.update(
            table: "profiles", patch: .object(patch),
            filters: [.eq("id", userID)], accessToken: token)
    }

    func claimUsername(userID: String, username: String,
                       token: String) async throws {
        let normalized = username.trimmingCharacters(
            in: .whitespaces).lowercased()
        guard (3...24).contains(normalized.count),
              normalized.allSatisfy({
                  ($0.isLetter && $0.isLowercase) || $0.isNumber
                      || $0 == "_" || $0 == "."
              }) else {
            throw CloudSyncFailure.message(
                "Usernames are 3–24 characters: lowercase letters, "
                + "numbers, underscores or dots.")
        }
        try await updateProfileFields(
            userID: userID, fields: ["username": .string(normalized)],
            token: token)
    }

    func lookupByUsername(_ username: String, token: String)
        async throws -> SocialProfile? {
        let result = try await client.rpc(
            "lookup_profile_by_username",
            args: .object(["p_username": .string(
                username.trimmingCharacters(in: .whitespaces)
                    .lowercased())]),
            accessToken: token)
        return result.arrayValue?.first
            .flatMap(SocialProfile.init(row:))
    }

    func lookupByInviteCode(_ code: String, token: String)
        async throws -> SocialProfile? {
        let result = try await client.rpc(
            "lookup_profile_by_invite_code",
            args: .object(["p_code": .string(
                RoomCode.normalize(code))]),
            accessToken: token)
        return result.arrayValue?.first
            .flatMap(SocialProfile.init(row:))
    }

    // MARK: Friendships

    private func friendships(filter: Filter, token: String)
        async throws -> [Friendship] {
        let rows = try await client.select(
            table: "friendships", filters: [filter],
            order: "created_at.desc", accessToken: token)
        return rows.compactMap(Friendship.init(row:))
    }

    func allFriendships(userID: String, token: String) async throws
        -> [Friendship] {
        try await friendships(
            filter: .or("requester_id.eq.\(userID),"
                        + "addressee_id.eq.\(userID)"),
            token: token)
    }

    func sendFriendRequest(me: String, addresseeID: String,
                           token: String) async throws {
        guard addresseeID != me else {
            throw CloudSyncFailure.message(
                "You can't send a friend request to yourself.")
        }
        // Revive a declined row instead of inserting a duplicate
        // (guard trigger permits declined -> pending).
        let existing = try await allFriendships(userID: me,
                                                token: token)
            .first { $0.otherID(me: me) == addresseeID }
        if let existing {
            switch existing.status {
            case "accepted":
                throw CloudSyncFailure.message("You're already friends.")
            case "pending":
                throw CloudSyncFailure.message(
                    "A friend request between you already exists.")
            case "blocked":
                throw CloudSyncFailure.message(
                    "You can't send a friend request to this person.")
            case "declined":
                _ = try await client.update(
                    table: "friendships",
                    patch: .object(["status": .string("pending")]),
                    filters: [.eq("id", existing.id),
                              .eq("status", "declined")],
                    accessToken: token)
                return
            default:
                break
            }
        }
        _ = try await client.insert(
            table: "friendships",
            rows: [.object([
                "requester_id": .string(me),
                "addressee_id": .string(addresseeID),
                "status": .string("pending"),
            ])], accessToken: token)
    }

    func respondToRequest(id: String, me: String, accept: Bool,
                          token: String) async throws {
        let rows = try await client.update(
            table: "friendships",
            patch: .object(["status": .string(
                accept ? "accepted" : "declined")]),
            filters: [.eq("id", id), .eq("addressee_id", me),
                      .eq("status", "pending")],
            accessToken: token)
        guard !rows.isEmpty else {
            throw CloudSyncFailure.message(
                "That request is no longer pending.")
        }
    }

    func removeFriendship(id: String, token: String) async throws {
        try await client.delete(table: "friendships",
                                filters: [.eq("id", id)],
                                accessToken: token)
    }

    func blockUser(me: String, otherID: String,
                   token: String) async throws {
        let existing = try await allFriendships(userID: me,
                                                token: token)
            .first { $0.otherID(me: me) == otherID }
        if let existing {
            _ = try await client.update(
                table: "friendships",
                patch: .object(["status": .string("blocked")]),
                filters: [.eq("id", existing.id)],
                accessToken: token)
        } else {
            _ = try await client.insert(
                table: "friendships",
                rows: [.object([
                    "requester_id": .string(me),
                    "addressee_id": .string(otherID),
                    "status": .string("blocked"),
                ])], accessToken: token)
        }
    }

    func unblockUser(me: String, otherID: String,
                     token: String) async throws {
        let existing = try await allFriendships(userID: me,
                                                token: token)
            .first { $0.otherID(me: me) == otherID
                && $0.status == "blocked" }
        guard let existing else { return }
        // Only the blocker may delete a blocked row (guard trigger).
        try await client.delete(table: "friendships",
                                filters: [.eq("id", existing.id)],
                                accessToken: token)
    }

    // MARK: Chat

    func myThreadMemberships(userID: String, token: String)
        async throws -> [ChatThreadMember] {
        let rows = try await client.select(
            table: "chat_thread_members",
            filters: [.eq("user_id", userID)], accessToken: token)
        return rows.compactMap(ChatThreadMember.init(row:))
    }

    func threads(ids: [String], token: String) async throws
        -> [ChatThread] {
        guard !ids.isEmpty else { return [] }
        let rows = try await client.select(
            table: "chat_threads", filters: [.in("id", ids)],
            order: "updated_at.desc", accessToken: token)
        return rows.compactMap(ChatThread.init(row:))
    }

    func threadMembers(threadID: String, token: String) async throws
        -> [ChatThreadMember] {
        let rows = try await client.select(
            table: "chat_thread_members",
            filters: [.eq("thread_id", threadID)],
            accessToken: token)
        return rows.compactMap(ChatThreadMember.init(row:))
    }

    /// Latest message per thread via RPC; falls back to a bounded
    /// direct read when the RPC is missing (web parity).
    func latestMessages(threadIDs: [String], token: String)
        async throws -> [ChatMessage] {
        guard !threadIDs.isEmpty else { return [] }
        do {
            let result = try await client.rpc(
                "latest_chat_messages_for_threads",
                args: .object(["p_thread_ids": .array(
                    threadIDs.map(JSONValue.string))]),
                accessToken: token)
            return (result.arrayValue ?? [])
                .compactMap(ChatMessage.init(row:))
        } catch let error as SupabaseError where error.isMissingFunction {
            let rows = try await client.select(
                table: "chat_messages",
                filters: [.in("thread_id", threadIDs)],
                order: "created_at.desc", limit: 200,
                accessToken: token)
            var seen = Set<String>()
            return rows.compactMap(ChatMessage.init(row:)).filter {
                seen.insert($0.threadID).inserted
            }
        }
    }

    func messages(threadID: String, token: String,
                  limit: Int = 100) async throws -> [ChatMessage] {
        let rows = try await client.select(
            table: "chat_messages",
            filters: [.eq("thread_id", threadID)],
            order: "created_at.desc", limit: limit,
            accessToken: token)
        return rows.compactMap(ChatMessage.init(row:)).reversed()
    }

    @discardableResult
    func sendMessage(threadID: String, senderID: String, body: String,
                     kind: String = "text",
                     attachmentMarker: String? = nil,
                     attachmentName: String? = nil,
                     replyToID: String? = nil,
                     token: String) async throws -> ChatMessage? {
        let trimmed = body.trimmingCharacters(in: .whitespaces)
        guard kind != "text" || (1...2000).contains(trimmed.count)
        else {
            throw CloudSyncFailure.message(
                "Messages are 1–2000 characters.")
        }
        var fields: [String: JSONValue] = [
            "thread_id": .string(threadID),
            "sender_id": .string(senderID),
            "body": .string(trimmed),
            "kind": .string(kind),
        ]
        if let attachmentMarker {
            fields["attachment_url"] = .string(attachmentMarker)
        }
        if let attachmentName {
            fields["attachment_meta"] = .object(
                ["name": .string(attachmentName)])
        }
        if let replyToID {
            fields["reply_to_message_id"] = .string(replyToID)
        }
        let rows = try await client.insert(
            table: "chat_messages", rows: [.object(fields)],
            accessToken: token)
        return rows.first.flatMap(ChatMessage.init(row:))
    }

    func createDM(friendID: String, token: String) async throws
        -> ChatThread? {
        let result = try await client.rpc(
            "create_dm_thread",
            args: .object(["p_friend_id": .string(friendID)]),
            accessToken: token)
        return threadFromRPC(result)
    }

    func createGroup(title: String, memberIDs: [String],
                     token: String) async throws -> ChatThread? {
        let result = try await client.rpc(
            "create_group_thread",
            args: .object([
                "p_title": .string(title),
                "p_member_ids": .array(memberIDs.map(JSONValue.string)),
            ]), accessToken: token)
        return threadFromRPC(result)
    }

    private func threadFromRPC(_ result: JSONValue) -> ChatThread? {
        if let row = result.arrayValue?.first {
            return ChatThread(row: row)
        }
        return ChatThread(row: result)
    }

    func addGroupMember(threadID: String, userID: String,
                        token: String) async throws {
        _ = try await client.rpc(
            "add_group_member",
            args: .object(["p_thread_id": .string(threadID),
                           "p_user_id": .string(userID)]),
            accessToken: token)
    }

    func removeGroupMember(threadID: String, userID: String,
                           token: String) async throws {
        _ = try await client.rpc(
            "remove_group_member",
            args: .object(["p_thread_id": .string(threadID),
                           "p_user_id": .string(userID)]),
            accessToken: token)
    }

    func leaveGroup(threadID: String, token: String) async throws {
        _ = try await client.rpc(
            "leave_group_thread",
            args: .object(["p_thread_id": .string(threadID)]),
            accessToken: token)
    }

    func renameGroup(threadID: String, title: String,
                     token: String) async throws {
        _ = try await client.rpc(
            "rename_group_thread",
            args: .object(["p_thread_id": .string(threadID),
                           "p_title": .string(title)]),
            accessToken: token)
    }

    func deleteGroup(threadID: String, token: String) async throws {
        _ = try await client.rpc(
            "delete_group_thread",
            args: .object(["p_thread_id": .string(threadID)]),
            accessToken: token)
    }

    func setGroupIcon(threadID: String, iconURL: String?,
                      token: String) async throws {
        _ = try await client.rpc(
            "set_group_icon",
            args: .object([
                "p_thread_id": .string(threadID),
                "p_icon_image": iconURL.map(JSONValue.string) ?? .null,
            ]), accessToken: token)
    }

    func editMessage(id: String, body: String,
                     token: String) async throws {
        _ = try await client.rpc(
            "edit_message",
            args: .object(["p_message_id": .string(id),
                           "p_body": .string(body)]),
            accessToken: token)
    }

    func deleteMessageForMe(id: String, token: String) async throws {
        _ = try await client.rpc(
            "delete_message_for_me",
            args: .object(["p_message_id": .string(id)]),
            accessToken: token)
    }

    /// Unsend: delete own message row (RLS scopes to sender).
    func deleteOwnMessage(id: String, senderID: String,
                          token: String) async throws {
        try await client.delete(
            table: "chat_messages",
            filters: [.eq("id", id), .eq("sender_id", senderID)],
            accessToken: token)
    }

    func setMessagePin(id: String, pinned: Bool,
                       token: String) async throws {
        _ = try await client.rpc(
            "set_message_pin",
            args: .object(["p_message_id": .string(id),
                           "p_pinned": .bool(pinned)]),
            accessToken: token)
    }

    func setThreadMuted(threadID: String, muted: Bool,
                        token: String) async throws {
        _ = try await client.rpc(
            "set_thread_muted",
            args: .object(["p_thread_id": .string(threadID),
                           "p_muted": .bool(muted)]),
            accessToken: token)
    }

    /// Read receipt. Missing RPC = pre-migration DB: the local
    /// marker is the receipt (web parity), reported as server=false.
    @discardableResult
    func markThreadRead(threadID: String, token: String) async throws
        -> Bool {
        do {
            _ = try await client.rpc(
                "mark_thread_read",
                args: .object(["p_thread_id": .string(threadID)]),
                accessToken: token)
            return true
        } catch let error as SupabaseError where error.isMissingFunction {
            return false
        }
    }

    func reactions(threadMessageIDs: [String], token: String)
        async throws -> [ChatReaction] {
        guard !threadMessageIDs.isEmpty else { return [] }
        let rows = try await client.select(
            table: "chat_message_reactions",
            filters: [.in("message_id", threadMessageIDs)],
            accessToken: token)
        return rows.compactMap(ChatReaction.init(row:))
    }

    func toggleReaction(messageID: String, userID: String,
                        emoji: String, token: String) async throws {
        let existing = try await client.selectOne(
            table: "chat_message_reactions",
            filters: [.eq("message_id", messageID),
                      .eq("user_id", userID),
                      .eq("emoji", emoji)],
            accessToken: token)
        if existing != nil {
            try await client.delete(
                table: "chat_message_reactions",
                filters: [.eq("message_id", messageID),
                          .eq("user_id", userID),
                          .eq("emoji", emoji)],
                accessToken: token)
        } else {
            _ = try await client.insert(
                table: "chat_message_reactions",
                rows: [.object([
                    "message_id": .string(messageID),
                    "user_id": .string(userID),
                    "emoji": .string(emoji),
                ])], accessToken: token)
        }
    }

    func report(reporterID: String, reportedUserID: String?,
                messageID: String?, threadID: String?,
                reason: String, token: String) async throws {
        let trimmed = reason.trimmingCharacters(in: .whitespaces)
        guard (3...500).contains(trimmed.count) else {
            throw CloudSyncFailure.message(
                "Give a short reason (3–500 characters).")
        }
        var fields: [String: JSONValue] = [
            "reporter_id": .string(reporterID),
            "reason": .string(trimmed),
        ]
        if let reportedUserID {
            fields["reported_user_id"] = .string(reportedUserID)
        }
        if let messageID { fields["message_id"] = .string(messageID) }
        if let threadID { fields["thread_id"] = .string(threadID) }
        _ = try await client.insert(table: "chat_reports",
                                    rows: [.object(fields)],
                                    accessToken: token)
    }

    // MARK: Chat attachments (private bucket, signed URLs)

    static let chatBucket = "chat-attachments"
    static let imageBucket = "knowly-images"
    static let maxAttachmentBytes = 50 * 1024 * 1024
    static let maxImageBytes = 5 * 1024 * 1024

    /// Upload and return the marker stored on the message
    /// (chat-attachment://<thread>/<uploader>/<uuid>.<ext>).
    /// URLs are never stored.
    func uploadChatAttachment(threadID: String, userID: String,
                              data: Data, fileExtension: String,
                              contentType: String,
                              token: String) async throws -> String {
        guard data.count <= Self.maxAttachmentBytes else {
            throw CloudSyncFailure.message(
                "Attachments are limited to 50 MB.")
        }
        let ext = fileExtension.lowercased()
            .filter { $0.isLetter || $0.isNumber }
        let path = "\(threadID)/\(userID)/"
            + "\(UUID().uuidString.lowercased())"
            + (ext.isEmpty ? "" : ".\(ext)")
        try await client.uploadObject(
            bucket: Self.chatBucket, path: path, data: data,
            contentType: contentType, accessToken: token)
        return "chat-attachment://\(path)"
    }

    static func attachmentPath(marker: String?) -> String? {
        guard let marker,
              marker.hasPrefix("chat-attachment://") else { return nil }
        return String(marker.dropFirst("chat-attachment://".count))
    }

    func signedAttachmentURL(marker: String, token: String)
        async throws -> URL {
        guard let path = Self.attachmentPath(marker: marker) else {
            throw CloudSyncFailure.message("Not a chat attachment.")
        }
        return try await client.signedURL(
            bucket: Self.chatBucket, path: path, accessToken: token)
    }

    /// Public raster image (banner/group icon): 5 MiB, raster only.
    func uploadPublicImage(path: String, data: Data,
                           contentType: String,
                           token: String) async throws -> URL {
        guard ["image/jpeg", "image/png", "image/webp", "image/gif"]
            .contains(contentType) else {
            throw CloudSyncFailure.message(
                "Only JPEG, PNG, WebP or GIF images are allowed.")
        }
        guard data.count <= Self.maxImageBytes else {
            throw CloudSyncFailure.message("Images are limited to 5 MB.")
        }
        try await client.uploadObject(
            bucket: Self.imageBucket, path: path, data: data,
            contentType: contentType, accessToken: token)
        return client.publicURL(bucket: Self.imageBucket, path: path)
    }

    // MARK: Activity

    func friendsFeed(userIDs: [String], token: String) async throws
        -> [ActivityEvent] {
        guard !userIDs.isEmpty else { return [] }
        let rows = try await client.select(
            table: "activity_events",
            filters: [.in("user_id", userIDs)],
            order: "created_at.desc", limit: 50,
            accessToken: token)
        return rows.compactMap(ActivityEvent.init(row:))
    }

    func logActivity(userID: String, actionType: String,
                     deckTitle: String?, xpEarned: Int?,
                     token: String) async throws {
        var fields: [String: JSONValue] = [
            "user_id": .string(userID),
            "action_type": .string(actionType),
        ]
        if let deckTitle { fields["deck_title"] = .string(deckTitle) }
        if let xpEarned {
            fields["xp_earned"] = .number(Double(xpEarned))
        }
        _ = try await client.insert(table: "activity_events",
                                    rows: [.object(fields)],
                                    returning: false,
                                    accessToken: token)
    }

    func deleteActivityEvent(id: String, userID: String,
                             token: String) async throws {
        try await client.delete(
            table: "activity_events",
            filters: [.eq("id", id), .eq("user_id", userID)],
            accessToken: token)
    }

    // MARK: Bulletin

    func bulletin(token: String) async throws -> [BulletinPost] {
        let rows = try await client.select(
            table: "bulletin_posts", order: "created_at.desc",
            limit: 50, accessToken: token)
        return rows.compactMap(BulletinPost.init(row:))
    }

    func postBulletin(authorID: String, body: String,
                      token: String) async throws {
        let trimmed = body.trimmingCharacters(in: .whitespaces)
        guard (1...1000).contains(trimmed.count) else {
            throw CloudSyncFailure.message(
                "Bulletin posts are 1–1000 characters.")
        }
        _ = try await client.insert(
            table: "bulletin_posts",
            rows: [.object(["author_id": .string(authorID),
                            "body": .string(trimmed)])],
            accessToken: token)
    }

    // MARK: Duels

    func myDuels(userID: String, token: String) async throws
        -> [Duel] {
        let rows = try await client.select(
            table: "duels",
            filters: [.or("challenger_id.eq.\(userID),"
                          + "challenged_id.eq.\(userID)")],
            order: "created_at.desc", accessToken: token)
        return rows.compactMap(Duel.init(row:))
    }

    func createDuel(me: String, challengedID: String,
                    deckSnapshotID: String, deckTitle: String,
                    questionCount: Int, token: String) async throws
        -> Duel? {
        let rows = try await client.insert(
            table: "duels",
            rows: [.object([
                "challenger_id": .string(me),
                "challenged_id": .string(challengedID),
                "deck_snapshot_id": .string(deckSnapshotID),
                "deck_title": .string(deckTitle),
                "question_count": .number(Double(questionCount)),
                "seed": .string(UUID().uuidString),
                "status": .string("pending"),
            ])], accessToken: token)
        return rows.first.flatMap(Duel.init(row:))
    }

    /// Post my side's result. Only my own score/time/hints columns
    /// are written; the server guard recomputes the winner.
    func submitDuelResult(duel: Duel, me: String, score: Int,
                          timeMs: Int, hints: Int,
                          token: String) async throws {
        let side = me == duel.challengerID ? "challenger"
                                            : "challenged"
        let otherDone = (side == "challenger"
            ? duel.challengedScore : duel.challengerScore) != nil
        var patch: [String: JSONValue] = [
            "\(side)_score": .number(Double(score)),
            "\(side)_time_ms": .number(Double(timeMs)),
            "\(side)_hints_used": .number(Double(hints)),
            "\(side)_completed_at": .string(CloudTime.string(Date())),
            "status": .string(otherDone ? "completed" : "active"),
        ]
        patch["updated_at"] = .string(CloudTime.string(Date()))
        _ = try await client.update(
            table: "duels", patch: .object(patch),
            filters: [.eq("id", duel.id)], accessToken: token)
    }

    func setDuelStatus(id: String, status: String,
                       extraFilters: [Filter] = [],
                       token: String) async throws {
        _ = try await client.update(
            table: "duels",
            patch: .object(["status": .string(status)]),
            filters: [.eq("id", id)] + extraFilters,
            accessToken: token)
    }

    // MARK: Live rooms

    func createLiveRoom(me: String, displayName: String,
                        deckSnapshotID: String, deckTitle: String,
                        questionCount: Int, token: String)
        async throws -> LiveRoom? {
        for _ in 0..<5 {
            do {
                let rows = try await client.insert(
                    table: "live_rooms",
                    rows: [.object([
                        "code": .string(RoomCode.generate()),
                        "host_id": .string(me),
                        "deck_snapshot_id": .string(deckSnapshotID),
                        "deck_title": .string(deckTitle),
                        "question_count": .number(
                            Double(questionCount)),
                        "seed": .string(UUID().uuidString),
                        "status": .string("lobby"),
                    ])], accessToken: token)
                guard let room = rows.first
                    .flatMap(LiveRoom.init(row:)) else { return nil }
                _ = try await client.insert(
                    table: "live_room_players",
                    rows: [.object([
                        "room_id": .string(room.id),
                        "user_id": .string(me),
                        "display_name": .string(displayName),
                    ])], returning: false, accessToken: token)
                return room
            } catch let error as SupabaseError
                where error.code == "23505" {
                continue  // code collision: retry with a fresh code
            }
        }
        throw CloudSyncFailure.message(
            "Could not find a free room code — try again.")
    }

    func joinLiveRoom(code: String, me: String,
                      displayName: String, token: String)
        async throws -> LiveRoom? {
        let result = try await client.rpc(
            "join_live_room_by_code",
            args: .object([
                "p_code": .string(RoomCode.normalize(code)),
                "p_user_id": .string(me),
                "p_display_name": .string(displayName),
            ]), accessToken: token)
        if let row = result.arrayValue?.first {
            return LiveRoom(row: row)
        }
        return LiveRoom(row: result)
    }

    func liveRoom(id: String, token: String) async throws
        -> LiveRoom? {
        let row = try await client.selectOne(
            table: "live_rooms", filters: [.eq("id", id)],
            accessToken: token)
        return row.flatMap(LiveRoom.init(row:))
    }

    func liveRoomPlayers(roomID: String, token: String) async throws
        -> [LiveRoomPlayer] {
        let rows = try await client.select(
            table: "live_room_players",
            filters: [.eq("room_id", roomID)],
            order: "joined_at.asc", accessToken: token)
        return rows.compactMap(LiveRoomPlayer.init(row:))
    }

    func updateLiveRoom(id: String, patch: [String: JSONValue],
                        token: String) async throws {
        _ = try await client.update(
            table: "live_rooms", patch: .object(patch),
            filters: [.eq("id", id)], accessToken: token)
    }

    /// Score rule (web rooms.ts): 10 per correct + speed bonus up
    /// to 5. No XP is awarded for live rooms (Fred's rule).
    static func scoreLiveAnswer(correct: Bool, timeMs: Int,
                                questionTimeLimitMs: Int) -> Int {
        guard correct else { return 0 }
        let fraction = questionTimeLimitMs > 0
            ? max(0, 1 - Double(timeMs) / Double(questionTimeLimitMs))
            : 0
        return 10 + Int((fraction * 5).rounded())
    }

    func submitRoomAnswer(player: LiveRoomPlayer,
                          questionIndex: Int, correct: Bool,
                          timeMs: Int, questionTimeLimitMs: Int,
                          token: String) async throws {
        var answers = player.answers
        answers.append(.object([
            "questionIndex": .number(Double(questionIndex)),
            "correct": .bool(correct),
            "timeMs": .number(Double(timeMs)),
        ]))
        let points = Self.scoreLiveAnswer(
            correct: correct, timeMs: timeMs,
            questionTimeLimitMs: questionTimeLimitMs)
        _ = try await client.update(
            table: "live_room_players",
            patch: .object([
                "answers": .array(answers),
                "score": .number(Double(player.score + points)),
                "correct_count": .number(Double(
                    player.correctCount + (correct ? 1 : 0))),
                "last_seen_at": .string(CloudTime.string(Date())),
            ]),
            filters: [.eq("id", player.id)], accessToken: token)
    }

    func heartbeatLiveRoom(roomID: String, me: String,
                           token: String) async throws {
        _ = try await client.update(
            table: "live_room_players",
            patch: .object(["last_seen_at": .string(
                CloudTime.string(Date()))]),
            filters: [.eq("room_id", roomID), .eq("user_id", me)],
            accessToken: token)
    }

    func leaveLiveRoom(roomID: String, me: String,
                       token: String) async throws {
        _ = try await client.update(
            table: "live_room_players",
            patch: .object(["left_at": .string(
                CloudTime.string(Date()))]),
            filters: [.eq("room_id", roomID), .eq("user_id", me)],
            accessToken: token)
    }

    // MARK: Study rooms

    func openStudyRooms(token: String) async throws -> [StudyRoom] {
        let rows = try await client.select(
            table: "study_rooms", filters: [.eq("status", "open")],
            order: "created_at.desc", limit: 50,
            accessToken: token)
        return rows.compactMap(StudyRoom.init(row:))
    }

    func createStudyRoom(me: String, displayName: String,
                         title: String, focusMinutes: Int,
                         token: String) async throws -> StudyRoom? {
        let clamped = min(120, max(5, focusMinutes))
        for _ in 0..<5 {
            do {
                let rows = try await client.insert(
                    table: "study_rooms",
                    rows: [.object([
                        "code": .string(RoomCode.generate()),
                        "host_id": .string(me),
                        "title": .string(title),
                        "focus_minutes": .number(Double(clamped)),
                        "status": .string("open"),
                    ])], accessToken: token)
                guard let room = rows.first
                    .flatMap(StudyRoom.init(row:)) else { return nil }
                _ = try await client.insert(
                    table: "study_room_members",
                    rows: [.object([
                        "room_id": .string(room.id),
                        "user_id": .string(me),
                        "display_name": .string(displayName),
                        "studying": .string(""),
                    ])], returning: false, accessToken: token)
                return room
            } catch let error as SupabaseError
                where error.code == "23505" {
                continue
            }
        }
        throw CloudSyncFailure.message(
            "Could not find a free room code — try again.")
    }

    func joinStudyRoom(code: String, me: String,
                       displayName: String, token: String)
        async throws -> StudyRoom? {
        let result = try await client.rpc(
            "join_study_room_by_code",
            args: .object([
                "p_code": .string(RoomCode.normalize(code)),
                "p_user_id": .string(me),
                "p_display_name": .string(displayName),
            ]), accessToken: token)
        if let row = result.arrayValue?.first {
            return StudyRoom(row: row)
        }
        return StudyRoom(row: result)
    }

    func studyRoomMembers(roomID: String, token: String)
        async throws -> [StudyRoomMember] {
        let rows = try await client.select(
            table: "study_room_members",
            filters: [.eq("room_id", roomID)],
            order: "joined_at.asc", accessToken: token)
        return rows.compactMap(StudyRoomMember.init(row:))
    }

    func updateStudyRoom(id: String, patch: [String: JSONValue],
                         token: String) async throws {
        _ = try await client.update(
            table: "study_rooms", patch: .object(patch),
            filters: [.eq("id", id)], accessToken: token)
    }

    func updateStudying(roomID: String, me: String, studying: String,
                        token: String) async throws {
        _ = try await client.update(
            table: "study_room_members",
            patch: .object([
                "studying": .string(String(studying.prefix(200))),
                "last_seen": .string(CloudTime.string(Date())),
            ]),
            filters: [.eq("room_id", roomID), .eq("user_id", me)],
            accessToken: token)
    }

    func leaveStudyRoom(roomID: String, me: String,
                        token: String) async throws {
        try await client.delete(
            table: "study_room_members",
            filters: [.eq("room_id", roomID), .eq("user_id", me)],
            accessToken: token)
    }

    // MARK: Leagues (weekly XP, Monday week start)

    static func currentWeekStart(now: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2  // Monday
        let components = calendar.dateComponents(
            [.yearForWeekOfYear, .weekOfYear], from: now)
        let monday = calendar.date(from: components) ?? now
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: monday)
    }

    func syncWeeklyXP(me: String, xp: Int, token: String)
        async throws {
        _ = try await client.insert(
            table: "league_entries",
            rows: [.object([
                "user_id": .string(me),
                "week_start": .string(Self.currentWeekStart()),
                "xp": .number(Double(xp)),
                "updated_at": .string(CloudTime.string(Date())),
            ])], onConflict: "user_id,week_start",
            returning: false, accessToken: token)
    }

    /// Standings among me + friends; ties share a rank.
    func leagueStandings(userIDs: [String], token: String)
        async throws -> [LeagueStanding] {
        guard !userIDs.isEmpty else { return [] }
        let rows = try await client.select(
            table: "league_entries",
            filters: [.eq("week_start", Self.currentWeekStart()),
                      .in("user_id", userIDs)],
            order: "xp.desc", accessToken: token)
        var standings: [LeagueStanding] = []
        for row in rows {
            guard let user = row["user_id"]?.stringValue else {
                continue
            }
            let xp = Int(row["xp"]?.numberValue ?? 0)
            let rank = standings.last.map {
                $0.xp == xp ? $0.rank : standings.count + 1
            } ?? 1
            standings.append(LeagueStanding(userID: user, xp: xp,
                                            rank: rank))
        }
        return standings
    }

    // MARK: Streak races

    func myStreakRaces(userID: String, token: String) async throws
        -> [StreakRace] {
        let rows = try await client.select(
            table: "streak_races",
            filters: [.or("player_a_id.eq.\(userID),"
                          + "player_b_id.eq.\(userID)")],
            order: "created_at.desc", accessToken: token)
        return rows.compactMap(StreakRace.init(row:))
    }

    func createStreakRace(me: String, opponentID: String,
                          durationDays: Int, token: String)
        async throws {
        guard [7, 14, 30].contains(durationDays) else {
            throw CloudSyncFailure.message(
                "Streak races run 7, 14 or 30 days.")
        }
        _ = try await client.insert(
            table: "streak_races",
            rows: [.object([
                "player_a_id": .string(me),
                "player_b_id": .string(opponentID),
                "duration_days": .number(Double(durationDays)),
                "status": .string("pending"),
            ])], accessToken: token)
    }

    func acceptStreakRace(race: StreakRace, token: String)
        async throws {
        let start = Date()
        let end = start.addingTimeInterval(
            Double(race.durationDays) * 86_400)
        _ = try await client.update(
            table: "streak_races",
            patch: .object([
                "status": .string("active"),
                "started_at": .string(CloudTime.string(start)),
                "ends_at": .string(CloudTime.string(end)),
            ]),
            filters: [.eq("id", race.id), .eq("status", "pending")],
            accessToken: token)
    }

    func cancelStreakRace(id: String, token: String) async throws {
        _ = try await client.update(
            table: "streak_races",
            patch: .object(["status": .string("cancelled")]),
            filters: [.eq("id", id)], accessToken: token)
    }

    func markRaceDayStudied(raceID: String, me: String,
                            token: String) async throws {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        _ = try await client.insert(
            table: "streak_race_days",
            rows: [.object([
                "race_id": .string(raceID),
                "user_id": .string(me),
                "day": .string(formatter.string(from: Date())),
                "completed": .bool(true),
                "completed_at": .string(CloudTime.string(Date())),
            ])], onConflict: "race_id,user_id,day",
            returning: false, accessToken: token)
    }

    func raceDays(raceID: String, token: String) async throws
        -> [(userID: String, day: String, completed: Bool)] {
        let rows = try await client.select(
            table: "streak_race_days",
            filters: [.eq("race_id", raceID)],
            order: "day.asc", accessToken: token)
        return rows.compactMap { row in
            guard let user = row["user_id"]?.stringValue,
                  let day = row["day"]?.stringValue else { return nil }
            return (user, day, row["completed"]?.boolValue ?? false)
        }
    }

    // MARK: Share links

    func myShareLinks(ownerID: String, token: String) async throws
        -> [ShareLinkRow] {
        let rows = try await client.select(
            table: "share_links",
            columns: "id,resource_type,resource_id,title,visibility,"
                + "allowed_emails,share_token,custom_slug,expires_at",
            filters: [.eq("owner_id", ownerID)],
            order: "updated_at.desc", accessToken: token)
        return rows.compactMap(ShareLinkRow.init(row:))
    }

    /// Create or refresh a share link (web saveShareLink guards:
    /// title 1–200, restricted needs 1–50 valid emails, payload
    /// <= 10 MB, slug format; token preserved on refresh).
    @discardableResult
    func saveShareLink(ownerID: String, resourceType: String,
                       resourceID: String, title: String,
                       payload: JSONValue, visibility: String,
                       allowedEmails: [String], customSlug: String?,
                       existingToken: String?, expiresAt: String?,
                       token: String) async throws -> ShareLinkRow {
        let emails = visibility == "restricted"
            ? Array(Set(allowedEmails.map {
                $0.trimmingCharacters(in: .whitespaces).lowercased()
            })).sorted() : []
        let slug = customSlug.map(ShareValidation.normalizeSlug)
            .flatMap { $0.isEmpty ? nil : $0 }
        if let slug, !ShareValidation.isValidSlug(slug) {
            throw CloudSyncFailure.message(
                "Custom URLs must be 3–40 characters using "
                + "lowercase letters, numbers, or hyphens.")
        }
        if emails.contains(where: { !ShareValidation.isValidEmail($0) }) {
            throw CloudSyncFailure.message(
                "One or more invited email addresses are invalid.")
        }
        if visibility == "restricted", emails.isEmpty {
            throw CloudSyncFailure.message(
                "Add at least one email address for a restricted link.")
        }
        if emails.count > 50 {
            throw CloudSyncFailure.message(
                "A share link can be restricted to at most 50 people.")
        }
        let trimmedTitle = String(title.trimmingCharacters(
            in: .whitespaces).prefix(200))
        guard !trimmedTitle.isEmpty else {
            throw CloudSyncFailure.message(
                "Add a title before sharing this resource.")
        }
        guard payload["resourceType"]?.stringValue == resourceType
        else {
            throw CloudSyncFailure.message(
                "The shared content does not match this resource type.")
        }
        guard try payload.serializedData().count
                <= SyncConstants.maxPlainBytes else {
            throw CloudSyncFailure.message(
                "This is too large to share as a link (10 MB max).")
        }
        var fields: [String: JSONValue] = [
            "owner_id": .string(ownerID),
            "resource_type": .string(resourceType),
            "resource_id": .string(resourceID),
            "title": .string(trimmedTitle),
            "payload": payload,
            "visibility": .string(visibility),
            "allowed_emails": .array(emails.map(JSONValue.string)),
            "custom_slug": slug.map(JSONValue.string) ?? .null,
            "share_token": .string(existingToken
                                   ?? ShareValidation.makeToken()),
            "updated_at": .string(CloudTime.string(Date())),
        ]
        if let expiresAt {
            fields["expires_at"] = .string(expiresAt)
        }
        do {
            let rows = try await client.insert(
                table: "share_links", rows: [.object(fields)],
                onConflict: "owner_id,resource_type,resource_id",
                accessToken: token)
            guard let row = rows.first
                .flatMap(ShareLinkRow.init(row:)) else {
                throw CloudSyncFailure.message(
                    "The share link could not be saved.")
            }
            return row
        } catch let error as SupabaseError {
            if error.code == "23505",
               error.message.contains("custom_slug") {
                throw CloudSyncFailure.message(
                    "That custom URL is already in use. Choose another.")
            }
            if error.code == "23514" {
                throw CloudSyncFailure.message(
                    "Sharing this kind of content needs a database "
                    + "update that hasn't been run yet.")
            }
            throw error
        }
    }

    func deleteShareLink(ownerID: String, resourceType: String,
                         resourceID: String,
                         token: String) async throws {
        try await client.delete(
            table: "share_links",
            filters: [.eq("owner_id", ownerID),
                      .eq("resource_type", resourceType),
                      .eq("resource_id", resourceID)],
            accessToken: token)
    }

    /// Anon-capable read through the RPC (visibility/expiry enforced
    /// server-side). Nil = not found / not visible to the caller.
    func readSharedResource(identifier: String, token: String?)
        async throws -> (title: String, resourceType: String,
                         payload: JSONValue)? {
        guard ShareValidation.isValidToken(identifier)
                || ShareValidation.isValidSlug(identifier) else {
            return nil
        }
        let result = try await client.rpc(
            "read_shared_resource",
            args: .object(["p_token": .string(identifier)]),
            accessToken: token)
        guard let title = result["title"]?.stringValue,
              let type = result["resourceType"]?.stringValue,
              let payload = result["payload"],
              payload["resourceType"]?.stringValue == type else {
            return nil
        }
        return (title, type, payload)
    }

    // MARK: Published decks (public library)

    func publishedDecks(search: String?, token: String) async throws
        -> [PublishedDeckRow] {
        var filters: [Filter] = []
        if let search, !search.isEmpty {
            let escaped = search.replacingOccurrences(
                of: ",", with: " ")
            filters.append(.or(
                "title.ilike.*\(escaped)*,"
                + "description.ilike.*\(escaped)*"))
        }
        let rows = try await client.select(
            table: "published_decks", filters: filters,
            order: "created_at.desc", limit: 50,
            accessToken: token)
        return rows.compactMap(PublishedDeckRow.init(row:))
    }

    func publishDeck(ownerID: String, title: String, subject: String,
                     description: String, tags: [String],
                     questionCount: Int, payload: JSONValue,
                     sourceDeckID: String?, token: String)
        async throws {
        var fields: [String: JSONValue] = [
            "owner_id": .string(ownerID),
            "title": .string(title),
            "subject": .string(subject),
            "description": .string(description),
            "tags": .array(tags.map(JSONValue.string)),
            "question_count": .number(Double(questionCount)),
            "payload": payload,
        ]
        if let sourceDeckID {
            fields["source_deck_id"] = .string(sourceDeckID)
        }
        _ = try await client.insert(table: "published_decks",
                                    rows: [.object(fields)],
                                    accessToken: token)
    }

    func unpublishDeck(id: String, ownerID: String,
                       token: String) async throws {
        try await client.delete(
            table: "published_decks",
            filters: [.eq("id", id), .eq("owner_id", ownerID)],
            accessToken: token)
    }

    /// Remix count bump (best-effort; server ignores self-remix).
    func incrementRemixCount(publishedID: String,
                             token: String) async {
        _ = try? await client.rpc(
            "increment_remix_count",
            args: .object(["p_published_id": .string(publishedID)]),
            accessToken: token)
    }

    // MARK: Account deletion

    enum DeleteAccountOutcome {
        case deleted
        case notEnabled(String)
        case failed(String)
    }

    /// delete_my_account RPC; missing function is reported as
    /// not-enabled with the privacy-contact fallback, never as
    /// fake success (web parity).
    func deleteMyAccount(token: String) async -> DeleteAccountOutcome {
        do {
            _ = try await client.rpc("delete_my_account",
                                     accessToken: token)
            return .deleted
        } catch let error as SupabaseError {
            if error.isMissingFunction
                || error.message.lowercased()
                    .contains("delete_my_account") {
                return .notEnabled(
                    "Account deletion is not enabled on the server "
                    + "yet. Use the contact in the Privacy Policy "
                    + "to request deletion.")
            }
            return .failed(error.message)
        } catch {
            return .failed("Could not delete the account. "
                           + "Nothing was deleted.")
        }
    }
}
