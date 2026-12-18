import Foundation
import Security

// Social row models mirroring web src/lib/social/types.ts exactly
// (same table/column names and value unions). Rows arrive as
// JSONValue from PostgREST; decoding is defensive — unknown fields
// are ignored, missing optional columns (pre-migration rows) default.

struct SocialProfile: Identifiable, Equatable {
    var id: String
    var username: String?
    var displayName: String
    var avatarEmoji: String
    var avatarImage: String?
    var isVerified: Bool
    var totalXP: Int
    var currentStreak: Int
    var longestStreak: Int
    var gradeLevel: String
    var school: String
    var bio: String?
    var banner: String?
    var themeColor: String?
    var inviteCode: String?

    init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue else { return nil }
        self.id = id
        username = row["username"]?.stringValue
        displayName = row["display_name"]?.stringValue ?? "Scholar"
        avatarEmoji = row["avatar_emoji"]?.stringValue ?? "🎓"
        avatarImage = row["avatar_image"]?.stringValue
        isVerified = row["is_verified"]?.boolValue ?? false
        totalXP = Int(row["total_xp"]?.numberValue ?? 0)
        currentStreak = Int(row["current_streak"]?.numberValue ?? 0)
        longestStreak = Int(row["longest_streak"]?.numberValue ?? 0)
        gradeLevel = row["grade_level"]?.stringValue ?? ""
        school = row["school"]?.stringValue ?? ""
        bio = row["bio"]?.stringValue
        banner = row["banner"]?.stringValue
        themeColor = row["theme_color"]?.stringValue
        inviteCode = row["invite_code"]?.stringValue
    }
}

struct Friendship: Identifiable, Equatable {
    var id: String
    var requesterID: String
    var addresseeID: String
    var status: String  // pending | accepted | declined | blocked
    var blockedBy: String?

    init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue,
              let requester = row["requester_id"]?.stringValue,
              let addressee = row["addressee_id"]?.stringValue else {
            return nil
        }
        self.id = id
        requesterID = requester
        addresseeID = addressee
        status = row["status"]?.stringValue ?? "pending"
        blockedBy = row["blocked_by"]?.stringValue
    }

    func otherID(me: String) -> String {
        requesterID == me ? addresseeID : requesterID
    }
}

struct ChatThread: Identifiable, Equatable {
    var id: String
    var kind: String  // dm | group
    var title: String?
    var iconImage: String?
    var createdBy: String
    var updatedAt: String

    init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue else { return nil }
        self.id = id
        kind = row["kind"]?.stringValue ?? "dm"
        title = row["title"]?.stringValue
        iconImage = row["icon_image"]?.stringValue
        createdBy = row["created_by"]?.stringValue ?? ""
        updatedAt = row["updated_at"]?.stringValue ?? ""
    }
}

struct ChatThreadMember: Equatable {
    var threadID: String
    var userID: String
    var role: String
    var lastReadAt: String?
    var muted: Bool

    init?(row: JSONValue) {
        guard let thread = row["thread_id"]?.stringValue,
              let user = row["user_id"]?.stringValue else { return nil }
        threadID = thread
        userID = user
        role = row["role"]?.stringValue ?? "member"
        lastReadAt = row["last_read_at"]?.stringValue
        muted = row["muted"]?.boolValue ?? false
    }
}

struct ChatMessage: Identifiable, Equatable {
    var id: String
    var threadID: String
    var senderID: String
    var body: String
    var createdAt: String
    var replyToID: String?
    var editedAt: String?
    var deletedFor: [String]
    var kind: String
    var attachmentURL: String?
    var attachmentName: String?
    var pinnedAt: String?

    init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue,
              let thread = row["thread_id"]?.stringValue,
              let sender = row["sender_id"]?.stringValue else {
            return nil
        }
        self.id = id
        threadID = thread
        senderID = sender
        body = row["body"]?.stringValue ?? ""
        createdAt = row["created_at"]?.stringValue ?? ""
        replyToID = row["reply_to_message_id"]?.stringValue
        editedAt = row["edited_at"]?.stringValue
        deletedFor = row["deleted_for"]?.arrayValue?
            .compactMap(\.stringValue) ?? []
        kind = row["kind"]?.stringValue ?? "text"
        attachmentURL = row["attachment_url"]?.stringValue
        attachmentName = row["attachment_meta"]?["name"]?.stringValue
        pinnedAt = row["pinned_at"]?.stringValue
    }
}

struct ChatReaction: Equatable {
    var messageID: String
    var userID: String
    var emoji: String

    init?(row: JSONValue) {
        guard let message = row["message_id"]?.stringValue,
              let user = row["user_id"]?.stringValue,
              let emoji = row["emoji"]?.stringValue else { return nil }
        messageID = message
        userID = user
        self.emoji = emoji
    }
}

struct ActivityEvent: Identifiable, Equatable {
    var id: String
    var userID: String
    var actionType: String
    var deckTitle: String?
    var score: Int?
    var xpEarned: Int?
    var createdAt: String

    init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue,
              let user = row["user_id"]?.stringValue else { return nil }
        self.id = id
        userID = user
        actionType = row["action_type"]?.stringValue ?? ""
        deckTitle = row["deck_title"]?.stringValue
        score = row["score"]?.numberValue.map(Int.init)
        xpEarned = row["xp_earned"]?.numberValue.map(Int.init)
        createdAt = row["created_at"]?.stringValue ?? ""
    }

    var feedText: String {
        switch actionType {
        case "quiz_completed":
            return "finished a quiz"
                + (deckTitle.map { " on \($0)" } ?? "")
        case "deck_finished":
            return "finished \(deckTitle ?? "a deck")"
        case "streak_milestone": return "hit a streak milestone"
        case "duel_completed": return "completed a duel"
        case "duel_won": return "won a duel"
        case "level_up": return "levelled up"
        case "deck_published":
            return "published \(deckTitle ?? "a deck")"
        case "live_room": return "played a live room"
        case "study_room_recap": return "wrapped a study room"
        default: return "studied"
        }
    }
}

struct Duel: Identifiable, Equatable {
    var id: String
    var challengerID: String
    var challengedID: String
    var deckSnapshotID: String
    var deckTitle: String
    var questionCount: Int
    var seed: String
    var status: String
    var challengerScore: Int?
    var challengerTimeMs: Int?
    var challengerHints: Int
    var challengedScore: Int?
    var challengedTimeMs: Int?
    var challengedHints: Int
    var winnerID: String?
    var expiresAt: String

    init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue,
              let challenger = row["challenger_id"]?.stringValue,
              let challenged = row["challenged_id"]?.stringValue else {
            return nil
        }
        self.id = id
        challengerID = challenger
        challengedID = challenged
        deckSnapshotID = row["deck_snapshot_id"]?.stringValue ?? ""
        deckTitle = row["deck_title"]?.stringValue ?? "Deck"
        questionCount = Int(row["question_count"]?.numberValue ?? 0)
        seed = row["seed"]?.stringValue ?? ""
        status = row["status"]?.stringValue ?? "pending"
        challengerScore = row["challenger_score"]?.numberValue
            .map(Int.init)
        challengerTimeMs = row["challenger_time_ms"]?.numberValue
            .map(Int.init)
        challengerHints = Int(
            row["challenger_hints_used"]?.numberValue ?? 0)
        challengedScore = row["challenged_score"]?.numberValue
            .map(Int.init)
        challengedTimeMs = row["challenged_time_ms"]?.numberValue
            .map(Int.init)
        challengedHints = Int(
            row["challenged_hints_used"]?.numberValue ?? 0)
        winnerID = row["winner_id"]?.stringValue
        expiresAt = row["expires_at"]?.stringValue ?? ""
    }

    func myScore(me: String) -> Int? {
        me == challengerID ? challengerScore : challengedScore
    }
    func opponentID(me: String) -> String {
        me == challengerID ? challengedID : challengerID
    }
    func isMyTurn(me: String) -> Bool {
        (status == "pending" || status == "active")
            && myScore(me: me) == nil
    }
}

struct LiveRoom: Identifiable, Equatable, Hashable {
    var id: String
    var code: String
    var hostID: String
    var deckSnapshotID: String
    var deckTitle: String
    var questionCount: Int
    var seed: String
    var status: String
    var currentQuestionIndex: Int

    init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue else { return nil }
        self.id = id
        code = row["code"]?.stringValue ?? ""
        hostID = row["host_id"]?.stringValue ?? ""
        deckSnapshotID = row["deck_snapshot_id"]?.stringValue ?? ""
        deckTitle = row["deck_title"]?.stringValue ?? "Deck"
        questionCount = Int(row["question_count"]?.numberValue ?? 0)
        seed = row["seed"]?.stringValue ?? ""
        status = row["status"]?.stringValue ?? "lobby"
        currentQuestionIndex = Int(
            row["current_question_index"]?.numberValue ?? 0)
    }
}

struct LiveRoomPlayer: Identifiable, Equatable {
    var id: String
    var roomID: String
    var userID: String
    var displayName: String
    var score: Int
    var correctCount: Int
    var answers: [JSONValue]
    var leftAt: String?

    init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue,
              let room = row["room_id"]?.stringValue,
              let user = row["user_id"]?.stringValue else { return nil }
        self.id = id
        roomID = room
        userID = user
        displayName = row["display_name"]?.stringValue ?? "Scholar"
        score = Int(row["score"]?.numberValue ?? 0)
        correctCount = Int(row["correct_count"]?.numberValue ?? 0)
        answers = row["answers"]?.arrayValue ?? []
        leftAt = row["left_at"]?.stringValue
    }
}

struct StudyRoom: Identifiable, Equatable, Hashable {
    var id: String
    var code: String
    var hostID: String
    var title: String
    var focusMinutes: Int
    var focusStartedAt: String?
    var status: String

    init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue else { return nil }
        self.id = id
        code = row["code"]?.stringValue ?? ""
        hostID = row["host_id"]?.stringValue ?? ""
        title = row["title"]?.stringValue ?? "Study room"
        focusMinutes = Int(row["focus_minutes"]?.numberValue ?? 25)
        focusStartedAt = row["focus_started_at"]?.stringValue
        status = row["status"]?.stringValue ?? "open"
    }
}

struct StudyRoomMember: Equatable {
    var roomID: String
    var userID: String
    var displayName: String
    var studying: String
    var lastSeen: String

    init?(row: JSONValue) {
        guard let room = row["room_id"]?.stringValue,
              let user = row["user_id"]?.stringValue else { return nil }
        roomID = room
        userID = user
        displayName = row["display_name"]?.stringValue ?? "Scholar"
        studying = row["studying"]?.stringValue ?? ""
        lastSeen = row["last_seen"]?.stringValue ?? ""
    }

    var isAway: Bool {
        guard let seen = CloudTime.parse(lastSeen) else { return true }
        return Date().timeIntervalSince(seen) > 180
    }
}

struct LeagueStanding: Identifiable, Equatable {
    var userID: String
    var xp: Int
    var rank: Int
    var id: String { userID }
}

struct StreakRace: Identifiable, Equatable {
    var id: String
    var playerAID: String
    var playerBID: String
    var durationDays: Int
    var status: String
    var startedAt: String?
    var endsAt: String?
    var winnerID: String?

    init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue,
              let a = row["player_a_id"]?.stringValue,
              let b = row["player_b_id"]?.stringValue else { return nil }
        self.id = id
        playerAID = a
        playerBID = b
        durationDays = Int(row["duration_days"]?.numberValue ?? 7)
        status = row["status"]?.stringValue ?? "pending"
        startedAt = row["started_at"]?.stringValue
        endsAt = row["ends_at"]?.stringValue
        winnerID = row["winner_id"]?.stringValue
    }

    func opponentID(me: String) -> String {
        me == playerAID ? playerBID : playerAID
    }
}

struct ShareLinkRow: Identifiable, Equatable {
    var id: String
    var resourceType: String
    var resourceID: String
    var title: String
    var visibility: String
    var allowedEmails: [String]
    var shareToken: String
    var customSlug: String?
    var expiresAt: String?

    init?(row: JSONValue) {
        guard let token = row["share_token"]?.stringValue else {
            return nil
        }
        id = row["id"]?.stringValue ?? token
        resourceType = row["resource_type"]?.stringValue ?? "deck"
        resourceID = row["resource_id"]?.stringValue ?? ""
        title = row["title"]?.stringValue ?? "Shared resource"
        visibility = row["visibility"]?.stringValue ?? "anyone"
        allowedEmails = row["allowed_emails"]?.arrayValue?
            .compactMap(\.stringValue) ?? []
        shareToken = token
        customSlug = row["custom_slug"]?.stringValue
        expiresAt = row["expires_at"]?.stringValue
    }
}

struct PublishedDeckRow: Identifiable, Equatable {
    var id: String
    var ownerID: String
    var title: String
    var subject: String
    var description: String
    var questionCount: Int
    var remixCount: Int
    var payload: JSONValue

    init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue else { return nil }
        self.id = id
        ownerID = row["owner_id"]?.stringValue ?? ""
        title = row["title"]?.stringValue ?? "Deck"
        subject = row["subject"]?.stringValue ?? ""
        description = row["description"]?.stringValue ?? ""
        questionCount = Int(row["question_count"]?.numberValue ?? 0)
        remixCount = Int(row["remix_count"]?.numberValue ?? 0)
        payload = row["payload"] ?? .object([:])
    }
}

struct BulletinPost: Identifiable, Equatable {
    var id: String
    var authorID: String
    var body: String
    var createdAt: String

    init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue,
              let author = row["author_id"]?.stringValue else {
            return nil
        }
        self.id = id
        authorID = author
        body = row["body"]?.stringValue ?? ""
        createdAt = row["created_at"]?.stringValue ?? ""
    }
}

/// Device-local privacy preferences (web privacy-preferences.ts
/// parity: per-device, defaults preserve prior behaviour — all on —
/// and turning one off stops this device sending that signal).
/// Stored in UserDefaults, never synced, never in backups.
struct PrivacyPreferences: Equatable, Codable {
    var showPresence = true
    var sendTyping = true
    var sendReadReceipts = true
    var shareActivity = true
    var joinLeagues = true
}

final class PrivacyPreferencesStore {
    private let defaults: UserDefaults
    private let key = "knowly.privacy.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> PrivacyPreferences {
        guard let data = defaults.data(forKey: key),
              let prefs = try? JSONDecoder().decode(
                PrivacyPreferences.self, from: data) else {
            return PrivacyPreferences()
        }
        return prefs
    }

    @discardableResult
    func save(_ prefs: PrivacyPreferences) -> Bool {
        guard let data = try? JSONEncoder().encode(prefs) else {
            return false
        }
        defaults.set(data, forKey: key)
        return true
    }
}

/// Room/invite codes: 6 chars, unambiguous alphabet (no 0/O, 1/I/L).
enum RoomCode {
    static let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
    static func generate() -> String {
        String((0..<6).map { _ in alphabet.randomElement()! })
    }
    static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespaces)
            .uppercased()
            .filter { alphabet.contains($0) }
    }
}

/// Share-token + custom-slug validation (web share-links.ts).
enum ShareValidation {
    static func isValidToken(_ token: String) -> Bool {
        token.count == 43 && token.allSatisfy {
            $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_"
        }
    }
    static func normalizeSlug(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespaces).lowercased()
    }
    static func isValidSlug(_ slug: String) -> Bool {
        guard (3...40).contains(slug.count),
              let first = slug.first, let last = slug.last,
              first.isLetter || first.isNumber,
              last.isLetter || last.isNumber else { return false }
        return slug.allSatisfy {
            ($0.isLetter && $0.isLowercase) || $0.isNumber || $0 == "-"
        }
    }
    static func makeToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return PKCE.base64URL(Data(bytes))
    }
    static func isValidEmail(_ email: String) -> Bool {
        let parts = email.split(separator: "@")
        return parts.count == 2 && !parts[0].isEmpty
            && parts[1].contains(".")
    }
}
