import Combine
import Foundation

// Phase 7 orchestration: auth state, honest sync status,
// account-switch guard, social state, realtime wiring, privacy.
// Local-first throughout: every failure leaves the local library
// untouched and study fully available (spec 10.1).

@MainActor
final class CloudStore: ObservableObject {
    enum AuthState: Equatable {
        case unconfigured(String)
        case signedOut
        case signedIn(AuthUser)
        case sessionExpired(email: String?)
        /// Signed in as a different account than the one this
        /// device's library belongs to; nothing is applied or
        /// uploaded until the user chooses (draft 2.2 safeguard).
        case switchGuard(user: AuthUser, libraryOwnerEmail: String?)
    }

    enum SyncStatus: Equatable {
        case notSyncedYet
        case syncing(String)
        case synced(Date)
        case pausedOffline
        case conflict(String)
        case failed(String)

        var line: String {
            switch self {
            case .notSyncedYet: return "Not synced yet"
            case .syncing(let detail): return "Syncing · \(detail)"
            case .synced(let date):
                let formatter = DateFormatter()
                formatter.dateStyle = .medium
                formatter.timeStyle = .short
                return "Synced · last snapshot "
                    + formatter.string(from: date)
            case .pausedOffline: return "Paused · offline"
            case .conflict(let detail): return "Sync conflict · \(detail)"
            case .failed(let detail): return "Sync failed · \(detail)"
            }
        }
    }

    @Published private(set) var authState: AuthState
    @Published private(set) var syncStatus: SyncStatus = .notSyncedYet
    @Published var privacy: PrivacyPreferences
    @Published private(set) var isBusy = false
    @Published var notice: String?

    // Social state (refetched on realtime invalidation).
    @Published private(set) var myProfile: SocialProfile?
    @Published private(set) var friendships: [Friendship] = []
    @Published private(set) var profilesByID: [String: SocialProfile] = [:]
    @Published private(set) var feed: [ActivityEvent] = []
    @Published private(set) var threads: [ChatThread] = []
    @Published private(set) var memberships: [ChatThreadMember] = []
    @Published private(set) var latestByThread: [String: ChatMessage] = [:]
    @Published private(set) var duels: [Duel] = []
    @Published private(set) var races: [StreakRace] = []
    @Published private(set) var standings: [LeagueStanding] = []
    @Published private(set) var studyRooms: [StudyRoom] = []
    @Published private(set) var shareLinks: [ShareLinkRow] = []
    @Published private(set) var onlineUserIDs: Set<String> = []
    @Published private(set) var typingByThread: [String: [String]] = [:]
    @Published private(set) var demoSocialActive = false

    let config: SupabaseConfig?
    private let client: SupabaseClient?
    private let syncService: CloudSyncService?
    let social: SocialService?
    private var realtime: RealtimeClient?
    private let keychain = KeychainSessionStore()
    private let privacyStore = PrivacyPreferencesStore()
    private let defaults: UserDefaults
    private let libraryStore: CoreDataLibraryStore
    private let backupService: BackupImportService
    private var session: AuthSession?
    private var refreshTask: Task<Void, Never>?

    /// Device-local sync bookkeeping (never synced/backed up):
    /// which account owns this library, last cloud revision seen,
    /// hash of the snapshot at last sync, per-account stash.
    private enum Keys {
        static let activeUserID = "cloud.activeUserID"
        static let activeUserEmail = "cloud.activeUserEmail"
        static let lastSeen = "cloud.lastSeenUpdatedAt"
        static let lastHash = "cloud.lastSyncedHash"
        static let privacySeen = "cloud.privacySheetSeen"
        static func stash(_ userID: String) -> String {
            "cloud.stash.\(userID)"
        }
    }

    init(libraryStore: CoreDataLibraryStore,
         backupService: BackupImportService,
         defaults: UserDefaults = .standard,
         configResult: Result<SupabaseConfig,
             SupabaseConfig.ConfigError> = SupabaseConfig.fromBundle(),
         transport: HTTPTransport = URLSessionTransport()) {
        self.libraryStore = libraryStore
        self.backupService = backupService
        self.defaults = defaults
        privacy = privacyStore.load()
        switch configResult {
        case .success(let config):
            self.config = config
            let client = SupabaseClient(config: config,
                                        transport: transport)
            self.client = client
            syncService = CloudSyncService(client: client)
            social = SocialService(client: client)
            authState = .signedOut
        case .failure(let error):
            config = nil
            client = nil
            syncService = nil
            social = nil
            switch error {
            case .unconfigured:
                authState = .unconfigured(
                    "Cloud isn't set up in this build yet. Studying, "
                    + "notes and import work offline on this device.")
            case .invalidURL:
                authState = .unconfigured(
                    "The cloud address in this build is invalid. "
                    + "Studying works offline on this device.")
            case .secretKeyRefused:
                authState = .unconfigured(
                    "This build was configured with a secret key, "
                    + "which Knowly refuses to use. Studying works "
                    + "offline on this device.")
            }
        }
        syncService?.onChunkProgress = { [weak self] done, total in
            Task { @MainActor in
                self?.syncStatus = .syncing(
                    "chunk \(done) of \(total)")
            }
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments
            .contains("-knowly-seed-phase7") {
            seedDemoSocial()
        }
        #endif
    }

    var isConfigured: Bool { client != nil }
    var currentUser: AuthUser? {
        if case .signedIn(let user) = authState { return user }
        if case .switchGuard(let user, _) = authState { return user }
        return nil
    }
    var isSignedIn: Bool { currentUser != nil && !demoSocialActive }
    var privacySheetSeen: Bool {
        get { defaults.bool(forKey: Keys.privacySeen) }
        set { defaults.set(newValue, forKey: Keys.privacySeen) }
    }

    func savePrivacy(_ prefs: PrivacyPreferences) {
        privacy = prefs
        privacyStore.save(prefs)
        // Presence/typing stop immediately when opted out.
        if !prefs.showPresence {
            realtime?.unsubscribe(name: "chat-presence:global")
            onlineUserIDs = []
        } else if isSignedIn {
            subscribeGlobalPresence()
        }
    }

    // MARK: Session lifecycle

    /// Restore a Keychain session on launch; refresh if expiring.
    /// Failure = session-expired banner, library untouched.
    func restoreSession() async {
        guard client != nil, session == nil,
              let stored = keychain.load() else { return }
        session = stored
        do {
            let fresh = try await validSession()
            await adoptSession(fresh, runInitialSync: true)
        } catch {
            session = nil
            keychain.clear()
            authState = .sessionExpired(email: stored.user.email)
        }
    }

    /// A session with a non-expiring access token, refreshing (and
    /// re-storing) when needed. Throws sessionExpired.
    func validSession() async throws -> AuthSession {
        guard let client, var current = session else {
            throw SupabaseError.signedOut
        }
        if current.isExpiringSoon {
            current = try await client.refresh(session: current)
            session = current
            keychain.save(current)
            realtime?.updateAccessToken(current.accessToken)
        }
        return current
    }

    func token() async throws -> (user: AuthUser, token: String) {
        let session = try await validSession()
        return (session.user, session.accessToken)
    }

    private func adoptSession(_ newSession: AuthSession,
                              runInitialSync: Bool) async {
        session = newSession
        keychain.save(newSession)
        let owner = defaults.string(forKey: Keys.activeUserID)
        if let owner, owner != newSession.user.id {
            // Different account than this library's owner: guard.
            // Nothing uploads or downloads until the user chooses.
            authState = .switchGuard(
                user: newSession.user,
                libraryOwnerEmail: defaults.string(
                    forKey: Keys.activeUserEmail))
            return
        }
        authState = .signedIn(newSession.user)
        connectRealtime()
        if runInitialSync {
            await initialSync()
        }
        await refreshSocial()
    }

    func signIn(email: String, password: String) async {
        guard let client else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let newSession = try await client.signIn(
                email: email.trimmingCharacters(in: .whitespaces),
                password: password)
            notice = nil
            await adoptSession(newSession, runInitialSync: true)
        } catch let error as SupabaseError {
            notice = error.message
        } catch {
            notice = "Can't reach the server. You can keep "
                + "studying offline."
        }
    }

    /// Returns true when a confirmation email was sent (no session
    /// yet); false when signed in immediately or on error (notice).
    func signUp(email: String, password: String) async -> Bool {
        guard let client else { return false }
        guard password.count >= 8 else {
            notice = "Passwords need at least 8 characters."
            return false
        }
        isBusy = true
        defer { isBusy = false }
        let pair = PKCE.makePair()
        keychain.savePKCEVerifier(pair.verifier)
        do {
            let newSession = try await client.signUp(
                email: email.trimmingCharacters(in: .whitespaces),
                password: password,
                redirectTo: "knowly://auth/callback",
                codeChallenge: pair.challenge)
            if let newSession {
                notice = nil
                await adoptSession(newSession, runInitialSync: true)
                return false
            }
            notice = "Check your email to confirm your account, "
                + "then sign in."
            return true
        } catch let error as SupabaseError {
            notice = error.message
            return false
        } catch {
            notice = "Can't reach the server. You can keep "
                + "studying offline."
            return false
        }
    }

    func resendConfirmation(email: String) async {
        guard let client else { return }
        do {
            try await client.resendConfirmation(
                email: email, redirectTo: "knowly://auth/callback")
            notice = "Confirmation email sent again."
        } catch {
            notice = "Could not resend the confirmation email."
        }
    }

    func requestPasswordReset(email: String) async {
        guard let client else { return }
        let pair = PKCE.makePair()
        keychain.savePKCEVerifier(pair.verifier)
        // Enumeration-safe wording either way (web parity).
        try? await client.requestPasswordReset(
            email: email, redirectTo: "knowly://auth/reset-password",
            codeChallenge: pair.challenge)
        notice = "If that email has an account, a reset link is "
            + "on its way."
    }

    func updatePassword(_ password: String) async {
        guard let client, password.count >= 8 else {
            notice = "Passwords need at least 8 characters."
            return
        }
        do {
            let (_, token) = try await token()
            try await client.updatePassword(password,
                                            accessToken: token)
            notice = "Password updated."
        } catch let error as SupabaseError {
            notice = error.message
        } catch {
            notice = "Could not update the password."
        }
    }

    /// Deep links: knowly://auth/callback?code=... (confirmation)
    /// and knowly://auth/reset-password?code=... (recovery), plus
    /// implicit-flow fragments as a fallback. Redirect allowlist
    /// membership is server auth config (unknown until probed).
    func handleAuthDeepLink(_ url: URL) async {
        guard let client, url.scheme == "knowly" else { return }
        let components = URLComponents(url: url,
                                       resolvingAgainstBaseURL: false)
        let code = components?.queryItems?
            .first { $0.name == "code" }?.value
        if let code, let verifier = keychain.loadPKCEVerifier() {
            do {
                let newSession = try await client.exchangeCode(
                    code, verifier: verifier)
                keychain.clearPKCEVerifier()
                notice = url.path.contains("reset")
                    ? "Set a new password in Account settings."
                    : nil
                await adoptSession(newSession, runInitialSync: true)
                return
            } catch {
                notice = "That sign-in link could not be used. "
                    + "Sign in with your email and password instead."
                return
            }
        }
        // Implicit fragment fallback: #access_token=...&refresh_token=
        if let fragment = components?.fragment {
            var fields: [String: String] = [:]
            for pair in fragment.split(separator: "&") {
                let parts = pair.split(separator: "=",
                                       maxSplits: 1)
                if parts.count == 2 {
                    fields[String(parts[0])] = String(parts[1])
                        .removingPercentEncoding
                }
            }
            if let access = fields["access_token"],
               let refresh = fields["refresh_token"] {
                do {
                    let user = try await client.currentUser(
                        accessToken: access)
                    let expires = fields["expires_in"]
                        .flatMap(Double.init) ?? 3600
                    await adoptSession(AuthSession(
                        accessToken: access, refreshToken: refresh,
                        expiresAt: Date().addingTimeInterval(expires),
                        user: user), runInitialSync: true)
                    return
                } catch {
                    notice = "That sign-in link could not be used."
                    return
                }
            }
        }
    }

    func signOut(everywhere: Bool = false) async {
        if demoSocialActive {
            demoSocialActive = false
            clearSocialState()
            authState = isConfigured ? .signedOut
                : .unconfigured(
                    "Cloud isn't set up in this build yet.")
            return
        }
        if let client, let current = session {
            try? await client.signOut(
                accessToken: current.accessToken,
                scope: everywhere ? "global" : "local")
        }
        // Forced local purge even when the server call fails
        // (web parity). Library stays on this device.
        session = nil
        keychain.clear()
        realtime?.disconnect()
        realtime = nil
        clearSocialState()
        syncStatus = .notSyncedYet
        authState = .signedOut
        notice = "Signed out. Your library stays on this device."
    }

    // MARK: Account-switch guard choices

    /// Keep the current library stashed for its owner, then adopt
    /// the new account (download theirs / start fresh).
    func switchGuardKeepSeparate() async {
        guard case .switchGuard(let user, _) = authState,
              let current = session else { return }
        if let owner = defaults.string(forKey: Keys.activeUserID),
           let snapshot = try? await localSnapshot(),
           let data = try? snapshot.serializedData() {
            defaults.set(data, forKey: Keys.stash(owner))
        }
        defaults.removeObject(forKey: Keys.activeUserID)
        defaults.removeObject(forKey: Keys.activeUserEmail)
        defaults.removeObject(forKey: Keys.lastSeen)
        defaults.removeObject(forKey: Keys.lastHash)
        authState = .signedIn(user)
        connectRealtime()
        await initialSync()
        await refreshSocial()
        _ = current
    }

    /// Replace this library with the new account's cloud copy.
    /// The UI requires typing the target email first.
    func switchGuardReplaceLibrary() async {
        guard case .switchGuard(let user, _) = authState else {
            return
        }
        defaults.removeObject(forKey: Keys.activeUserID)
        defaults.removeObject(forKey: Keys.activeUserEmail)
        defaults.removeObject(forKey: Keys.lastSeen)
        defaults.removeObject(forKey: Keys.lastHash)
        authState = .signedIn(user)
        connectRealtime()
        await initialSync(forceDownload: true)
        await refreshSocial()
    }

    func switchGuardStaySignedOut() async {
        await signOut()
    }

    // MARK: Sync

    func localSnapshot() async throws -> JSONValue {
        let snapshot = try await libraryStore.snapshot()
        return CloudSnapshot.compose(
            state: snapshot.state, notes: snapshot.notes,
            localContent: snapshot.localContent)
    }

    private func snapshotHash(_ snapshot: JSONValue) -> String {
        SyncCodec.sha256Hex(
            (try? snapshot.serializedData()) ?? Data())
    }

    private func markSynced(user: AuthUser, updatedAt: String,
                            snapshot: JSONValue) {
        defaults.set(user.id, forKey: Keys.activeUserID)
        defaults.set(user.email, forKey: Keys.activeUserEmail)
        defaults.set(updatedAt, forKey: Keys.lastSeen)
        defaults.set(snapshotHash(snapshot), forKey: Keys.lastHash)
        syncStatus = .synced(CloudTime.parse(updatedAt) ?? Date())
    }

    /// Apply a downloaded snapshot through the strict backup-v2
    /// path: validation + pre-import recovery point + transactional
    /// replace. Device-local settings are never touched.
    private func applyDownloaded(_ snapshot: JSONValue) async throws {
        let parts = CloudSnapshot.parts(from: snapshot)
        let bundle = try BackupV2.encode(
            state: parts.state, notes: parts.notes,
            localContent: parts.localContent,
            avatar: parts.state["settings"]?["avatarImage"]?
                .stringValue,
            wallpaper: nil, appVersion: "cloud-sync")
        _ = try await backupService.apply(data: bundle)
    }

    func initialSync(forceDownload: Bool = false) async {
        guard let syncService, let user = currentUser else { return }
        syncStatus = .syncing("checking cloud copy")
        do {
            let (_, token) = try await token()
            let local = try await localSnapshot()
            let cloud = try await syncService.load(
                userID: user.id, accessToken: token)
            // Identity re-check after awaits: a sign-out/switch
            // mid-sync must not retarget writes or applies.
            guard currentUser?.id == user.id else { return }
            let stash = defaults.data(forKey: Keys.stash(user.id))
            let plan = forceDownload && cloud != nil
                ? InitialCloudLoadPlan.downloadCloud
                : AccountSwitch.decide(
                    userID: user.id,
                    activeUserID: defaults.string(
                        forKey: Keys.activeUserID),
                    cloudUpdatedAt: cloud?.updatedAt,
                    lastSeen: defaults.string(forKey: Keys.lastSeen),
                    localMatchesCloud: defaults.string(
                        forKey: Keys.lastHash) == snapshotHash(local),
                    hasLocalSnapshot: stash != nil,
                    localIsEmpty: CloudSnapshot.isEffectivelyEmpty(
                        local))
            switch plan {
            case .deferEmptyLocal:
                syncStatus = .notSyncedYet
                notice = "Nothing to sync yet — add something to "
                    + "your library and sync will start."
            case .createFromLocal:
                let updated = try await syncService.create(
                    userID: user.id, snapshot: local,
                    accessToken: token)
                markSynced(user: user, updatedAt: updated,
                           snapshot: local)
            case .createFromDefault:
                // Fresh library for this account; the other
                // account's library was stashed by the guard flow.
                let empty = CloudSnapshot.compose(
                    state: .object(["decks": .array([]),
                                    "courses": .array([]),
                                    "modules": .array([]),
                                    "cheatSheets": .array([])]),
                    notes: .object(["notebooks": .array([]),
                                    "pages": .array([])]),
                    localContent: .object([
                        "restorePoints": .array([]),
                        "modulePrintPages": .object([:])]))
                try await applyDownloaded(empty)
                let updated = try await syncService.create(
                    userID: user.id, snapshot: empty,
                    accessToken: token)
                markSynced(user: user, updatedAt: updated,
                           snapshot: empty)
            case .restoreLocalSnapshot:
                if let stash,
                   let snapshot = try? JSONValue.parse(stash) {
                    try await applyDownloaded(snapshot)
                    let updated = try await syncService.create(
                        userID: user.id, snapshot: snapshot,
                        accessToken: token)
                    defaults.removeObject(
                        forKey: Keys.stash(user.id))
                    markSynced(user: user, updatedAt: updated,
                               snapshot: snapshot)
                }
            case .alreadyInSync:
                if let cloud {
                    markSynced(user: user,
                               updatedAt: cloud.updatedAt,
                               snapshot: local)
                }
            case .uploadLocal:
                guard let cloud else { return }
                await upload(user: user, token: token, local: local,
                             expectedUpdatedAt: cloud.updatedAt,
                             cloudItemCount: CloudSnapshot
                                .countItems(cloud.snapshot),
                             cloudSnapshot: cloud.snapshot)
            case .downloadCloud:
                guard let cloud else { return }
                syncStatus = .syncing("downloading")
                try await applyDownloaded(cloud.snapshot)
                markSynced(user: user, updatedAt: cloud.updatedAt,
                           snapshot: cloud.snapshot)
            }
        } catch let error as CloudSyncFailure {
            syncStatus = .failed(error.text)
        } catch let error as SupabaseError {
            syncStatus = error == .sessionExpired
                ? .failed(error.message)
                : .failed(error.message)
            if error == .sessionExpired {
                authState = .sessionExpired(email: user.email)
            }
        } catch {
            syncStatus = .failed(
                "Sync failed. Your local library is untouched.")
        }
    }

    /// Manual Sync now: compare hashes/revisions; both-changed is
    /// a visible conflict, never a silent overwrite.
    func syncNow() async {
        guard let syncService, let user = currentUser else { return }
        syncStatus = .syncing("checking")
        do {
            let (_, token) = try await token()
            let local = try await localSnapshot()
            let cloud = try await syncService.load(
                userID: user.id, accessToken: token)
            guard currentUser?.id == user.id else { return }
            guard let cloud else {
                if CloudSnapshot.isEffectivelyEmpty(local) {
                    syncStatus = .notSyncedYet
                    return
                }
                let updated = try await syncService.create(
                    userID: user.id, snapshot: local,
                    accessToken: token)
                markSynced(user: user, updatedAt: updated,
                           snapshot: local)
                return
            }
            let lastSeen = defaults.string(forKey: Keys.lastSeen)
            let localChanged = defaults.string(forKey: Keys.lastHash)
                != snapshotHash(local)
            let cloudChanged = lastSeen != cloud.updatedAt
            switch (localChanged, cloudChanged) {
            case (false, false):
                markSynced(user: user, updatedAt: cloud.updatedAt,
                           snapshot: local)
            case (true, false):
                await upload(user: user, token: token, local: local,
                             expectedUpdatedAt: cloud.updatedAt,
                             cloudItemCount: CloudSnapshot
                                .countItems(cloud.snapshot),
                             cloudSnapshot: cloud.snapshot)
            case (false, true):
                syncStatus = .syncing("downloading")
                try await applyDownloaded(cloud.snapshot)
                markSynced(user: user, updatedAt: cloud.updatedAt,
                           snapshot: cloud.snapshot)
            case (true, true):
                syncStatus = .conflict(
                    "changed on this device and elsewhere. "
                    + "Choose which copy wins in Account.")
                pendingConflict = (cloud.updatedAt, cloud.snapshot)
            }
        } catch let error as CloudSyncFailure {
            syncStatus = .failed(error.text)
        } catch let error as SupabaseError {
            syncStatus = .failed(error.message)
        } catch {
            syncStatus = .failed(
                "Sync failed. Your local library is untouched.")
        }
    }

    private(set) var pendingConflict: (updatedAt: String,
                                       snapshot: JSONValue)?

    func resolveConflictKeepLocal() async {
        guard let syncService, let user = currentUser,
              let conflict = pendingConflict else { return }
        do {
            let (_, token) = try await token()
            let local = try await localSnapshot()
            // CAS against the conflicting revision: if it moved
            // again, we lose cleanly instead of clobbering.
            if let updated = try await syncService.replace(
                userID: user.id, snapshot: local,
                expectedUpdatedAt: conflict.updatedAt,
                accessToken: token) {
                pendingConflict = nil
                markSynced(user: user, updatedAt: updated,
                           snapshot: local)
            } else {
                syncStatus = .conflict(
                    "the cloud copy changed again. Sync to review.")
            }
        } catch {
            syncStatus = .failed(
                "Sync failed. Your local library is untouched.")
        }
    }

    func resolveConflictKeepCloud() async {
        guard let user = currentUser,
              let conflict = pendingConflict else { return }
        do {
            try await applyDownloaded(conflict.snapshot)
            pendingConflict = nil
            markSynced(user: user, updatedAt: conflict.updatedAt,
                       snapshot: conflict.snapshot)
        } catch {
            syncStatus = .failed(
                "Download failed. Your local library is untouched.")
        }
    }

    private func upload(user: AuthUser, token: String,
                        local: JSONValue, expectedUpdatedAt: String,
                        cloudItemCount: Int,
                        cloudSnapshot: JSONValue) async {
        guard let syncService else { return }
        // Shrink guard: a push that would shrink the cloud copy
        // under half backs the old copy up first (web parity).
        let localCount = CloudSnapshot.countItems(local)
        if cloudItemCount > 0, localCount * 2 < cloudItemCount {
            let parts = CloudSnapshot.parts(from: cloudSnapshot)
            if let bundle = try? BackupV2.encode(
                state: parts.state, notes: parts.notes,
                localContent: parts.localContent, avatar: nil,
                wallpaper: nil, appVersion: "cloud-shrink-guard") {
                _ = try? backupService.files.write(
                    bundle, area: .recovery,
                    name: "pre-shrink-cloud-copy.knowly-backup.json")
            }
        }
        syncStatus = .syncing("uploading")
        do {
            if let updated = try await syncService.replace(
                userID: user.id, snapshot: local,
                expectedUpdatedAt: expectedUpdatedAt,
                accessToken: token) {
                guard currentUser?.id == user.id else { return }
                markSynced(user: user, updatedAt: updated,
                           snapshot: local)
            } else {
                syncStatus = .conflict(
                    "another device published first. Sync to review.")
            }
        } catch let error as CloudSyncFailure {
            syncStatus = .failed(error.text)
        } catch let error as SupabaseError {
            syncStatus = .failed(error.message)
        } catch {
            syncStatus = .failed(
                "Upload failed. Your local library is untouched.")
        }
    }

    /// Erase the cloud copy (empty snapshot + forced chunk reclaim
    /// bound to the committed revision). Local library untouched.
    func eraseCloudCopy() async {
        guard let syncService, let user = currentUser else { return }
        do {
            let (_, token) = try await token()
            let empty = CloudSnapshot.compose(
                state: .object(["decks": .array([])]),
                notes: .object(["notebooks": .array([]),
                                "pages": .array([])]),
                localContent: .object([
                    "restorePoints": .array([]),
                    "modulePrintPages": .object([:])]))
            if let cloud = try await syncService.load(
                userID: user.id, accessToken: token) {
                _ = try await syncService.replace(
                    userID: user.id, snapshot: empty,
                    expectedUpdatedAt: cloud.updatedAt,
                    requireChunkCleanup: true, accessToken: token)
            }
            defaults.removeObject(forKey: Keys.lastSeen)
            defaults.removeObject(forKey: Keys.lastHash)
            syncStatus = .notSyncedYet
            notice = "Cloud copy erased. Your library on this "
                + "device is untouched."
        } catch let error as CloudSyncFailure {
            notice = error.text
        } catch {
            notice = "Erase failed. Nothing was confirmed deleted."
        }
    }

    // MARK: Account deletion

    func deleteAccount() async {
        guard let social, currentUser != nil else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let (_, token) = try await token()
            switch await social.deleteMyAccount(token: token) {
            case .deleted:
                session = nil
                keychain.clear()
                realtime?.disconnect()
                realtime = nil
                clearSocialState()
                defaults.removeObject(forKey: Keys.activeUserID)
                defaults.removeObject(forKey: Keys.activeUserEmail)
                defaults.removeObject(forKey: Keys.lastSeen)
                defaults.removeObject(forKey: Keys.lastHash)
                authState = .signedOut
                syncStatus = .notSyncedYet
                notice = "Account deleted. Your library stays on "
                    + "this device; delete the app to remove it."
            case .notEnabled(let message), .failed(let message):
                notice = message
            }
        } catch {
            notice = "Could not delete the account. "
                + "Nothing was deleted."
        }
    }

    // MARK: Social refresh + realtime

    private func clearSocialState() {
        myProfile = nil
        friendships = []
        profilesByID = [:]
        feed = []
        threads = []
        memberships = []
        latestByThread = [:]
        duels = []
        races = []
        standings = []
        studyRooms = []
        shareLinks = []
        onlineUserIDs = []
        typingByThread = [:]
    }

    var friendIDs: [String] {
        guard let me = currentUser?.id else {
            return demoSocialActive
                ? friendships.filter { $0.status == "accepted" }
                    .map { $0.otherID(me: "demo-me") } : []
        }
        return friendships.filter { $0.status == "accepted" }
            .map { $0.otherID(me: me) }
    }

    var incomingRequests: [Friendship] {
        guard let me = currentUser?.id else { return [] }
        return friendships.filter {
            $0.status == "pending" && $0.addresseeID == me
        }
    }

    var unreadThreadCount: Int {
        guard let me = currentUser?.id else { return 0 }
        return memberships.filter { member in
            guard let latest = latestByThread[member.threadID],
                  latest.senderID != me else { return false }
            guard let read = CloudTime.parse(member.lastReadAt),
                  let sent = CloudTime.parse(latest.createdAt)
            else { return true }
            return sent > read
        }.count
    }

    func profileName(_ userID: String) -> String {
        if userID == currentUser?.id {
            return myProfile?.displayName ?? "You"
        }
        return profilesByID[userID]?.displayName ?? "Scholar"
    }

    func refreshSocial() async {
        guard let social, let user = currentUser,
              !demoSocialActive else { return }
        do {
            let (_, token) = try await token()
            async let profile = social.myProfile(userID: user.id,
                                                 token: token)
            async let friends = social.allFriendships(
                userID: user.id, token: token)
            async let members = social.myThreadMemberships(
                userID: user.id, token: token)
            async let duelRows = social.myDuels(userID: user.id,
                                                token: token)
            async let raceRows = social.myStreakRaces(
                userID: user.id, token: token)
            async let links = social.myShareLinks(ownerID: user.id,
                                                  token: token)
            myProfile = try await profile
            friendships = try await friends
            memberships = try await members
            duels = try await duelRows
            races = try await raceRows
            shareLinks = try await links
            let threadIDs = memberships.map(\.threadID)
            threads = try await social.threads(ids: threadIDs,
                                               token: token)
            let latest = try await social.latestMessages(
                threadIDs: threadIDs, token: token)
            latestByThread = Dictionary(
                latest.map { ($0.threadID, $0) },
                uniquingKeysWith: { first, _ in first })
            let friendIDs = self.friendIDs
            let people = try await social.profiles(
                ids: friendIDs + incomingRequests.map(\.requesterID),
                token: token)
            profilesByID = Dictionary(
                people.map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first })
            feed = try await social.friendsFeed(
                userIDs: friendIDs + [user.id], token: token)
            if privacy.joinLeagues {
                standings = try await social.leagueStandings(
                    userIDs: friendIDs + [user.id], token: token)
            } else {
                standings = []
            }
            studyRooms = try await social.openStudyRooms(token: token)
        } catch {
            // Social failure never blocks study; surfaces show the
            // last good state plus the offline/error line.
            if notice == nil {
                notice = "Social couldn't be reached. "
                    + "Studying isn't affected."
            }
        }
    }

    /// Push profile showcase + weekly XP + activity, each gated by
    /// its privacy preference.
    func syncSocialShowcase() async {
        guard let social, let user = currentUser,
              !demoSocialActive else { return }
        do {
            let (_, token) = try await token()
            let snapshot = try await localSnapshot()
            let settings = snapshot["settings"]
            let progress = snapshot["progress"]
            try await social.upsertMyProfile(
                userID: user.id,
                displayName: settings?["displayName"]?.stringValue
                    ?? "Scholar",
                gradeLevel: settings?["gradeLevel"]?.stringValue ?? "",
                school: settings?["school"]?.stringValue ?? "",
                totalXP: Int(progress?["lifetimeXp"]?.numberValue ?? 0),
                currentStreak: Int(
                    progress?["streak"]?.numberValue ?? 0),
                longestStreak: Int(
                    progress?["longestStreak"]?.numberValue ?? 0),
                token: token)
            if privacy.joinLeagues {
                // Weekly XP approximation from study-day XP is not
                // tracked natively; sync lifetime-derived weekly
                // total only when the store reports it. Here we
                // publish total XP for the current week entry the
                // same way a fresh web client seeds it.
                try await social.syncWeeklyXP(
                    me: user.id,
                    xp: Int(progress?["xp"]?.numberValue ?? 0),
                    token: token)
            }
        } catch {
            // Best-effort showcase sync.
        }
    }

    private func connectRealtime() {
        guard let config, let user = currentUser,
              let current = session else { return }
        let client = RealtimeClient(config: config)
        realtime = client
        client.onEvent = { [weak self] event in
            Task { @MainActor in self?.handleRealtime(event) }
        }
        client.connect(accessToken: current.accessToken)
        let bindings = [
            "chat_messages", "chat_threads",
            "chat_message_reactions", "friendships",
            "live_rooms", "live_room_players",
            "study_rooms", "study_room_members", "duels",
            "activity_events",
        ].map { PhoenixCodec.postgresBinding(table: $0) }
        client.subscribe(name: "knowly-social",
                         postgresChanges: bindings)
        client.subscribe(name: "friendships:incoming",
                         postgresChanges: [
                            PhoenixCodec.postgresBinding(
                                table: "friendships",
                                filter: "addressee_id=eq.\(user.id)")])
        client.subscribe(name: "chat-notifications",
                         postgresChanges: [
                            PhoenixCodec.postgresBinding(
                                event: "INSERT",
                                table: "chat_messages")])
        subscribeGlobalPresence()
    }

    private func subscribeGlobalPresence() {
        guard privacy.showPresence, let user = currentUser,
              let realtime else { return }
        realtime.subscribe(name: "chat-presence:global",
                           presenceKey: user.id)
        realtime.trackPresence(name: "chat-presence:global",
                               userID: user.id, payload: [:])
    }

    func subscribeThreadPresence(threadID: String) {
        guard let user = currentUser, let realtime else { return }
        let name = "chat-presence:\(threadID)"
        realtime.subscribe(
            name: name,
            postgresChanges: [PhoenixCodec.postgresBinding(
                table: "chat_messages",
                filter: "thread_id=eq.\(threadID)")],
            presenceKey: privacy.showPresence ? user.id : nil,
            broadcastSelf: false)
        if privacy.showPresence {
            realtime.trackPresence(name: name, userID: user.id,
                                   payload: [:])
        }
    }

    func unsubscribeThreadPresence(threadID: String) {
        realtime?.unsubscribe(name: "chat-presence:\(threadID)")
        typingByThread[threadID] = nil
    }

    func sendTyping(threadID: String, isTyping: Bool) {
        guard privacy.sendTyping, let user = currentUser else {
            return
        }
        realtime?.broadcast(
            name: "chat-presence:\(threadID)", event: "typing",
            payload: .object([
                "user_id": .string(user.id),
                "typing": .bool(isTyping),
            ]))
    }

    private var refreshDebounce: Task<Void, Never>?

    private func handleRealtime(_ event: RealtimeEvent) {
        switch event {
        case .postgresChange:
            // Invalidation only: refetch through RLS (replica
            // identity unknown, row images untrusted).
            refreshDebounce?.cancel()
            refreshDebounce = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard !Task.isCancelled else { return }
                await self?.refreshSocial()
            }
        case .presenceSync(let channel, let userIDs):
            if channel == "chat-presence:global" {
                onlineUserIDs = Set(userIDs)
            }
        case .broadcast(let channel, let name, let payload):
            if name == "typing",
               channel.hasPrefix("chat-presence:"),
               let sender = payload["user_id"]?.stringValue,
               sender != currentUser?.id {
                let threadID = String(channel.dropFirst(
                    "chat-presence:".count))
                var typing = Set(typingByThread[threadID] ?? [])
                if payload["typing"]?.boolValue == true {
                    typing.insert(sender)
                } else {
                    typing.remove(sender)
                }
                typingByThread[threadID] = Array(typing)
            }
        case .joined, .joinFailed, .disconnected:
            break
        }
    }

    // MARK: Demo social (DEBUG seed / landing demo, no network)

    func startDemoSocial() {
        seedDemoSocial()
        notice = "Demo social data — nothing leaves this device."
    }

    private func seedDemoSocial() {
        demoSocialActive = true
        let me = SocialProfile(row: .object([
            "id": .string("demo-me"),
            "display_name": .string("You (demo)"),
            "username": .string("demo"),
            "total_xp": .number(340),
            "current_streak": .number(4),
        ]))
        let alex = SocialProfile(row: .object([
            "id": .string("demo-alex"),
            "display_name": .string("Alex Rivera (demo)"),
            "username": .string("alex"),
            "total_xp": .number(420),
            "current_streak": .number(6),
        ]))
        myProfile = me
        if let alex { profilesByID = [alex.id: alex] }
        friendships = [Friendship(row: .object([
            "id": .string("demo-friendship"),
            "requester_id": .string("demo-me"),
            "addressee_id": .string("demo-alex"),
            "status": .string("accepted"),
        ]))].compactMap { $0 }
        feed = [ActivityEvent(row: .object([
            "id": .string("demo-feed"),
            "user_id": .string("demo-alex"),
            "action_type": .string("quiz_completed"),
            "deck_title": .string("Biology (demo)"),
            "created_at": .string(CloudTime.string(
                Date().addingTimeInterval(-7200))),
        ]))].compactMap { $0 }
        threads = [ChatThread(row: .object([
            "id": .string("demo-thread"), "kind": .string("dm"),
            "created_by": .string("demo-me"),
            "updated_at": .string(CloudTime.string(Date())),
        ]))].compactMap { $0 }
        memberships = [
            ChatThreadMember(row: .object([
                "thread_id": .string("demo-thread"),
                "user_id": .string("demo-me"),
                "role": .string("member"),
            ])),
            ChatThreadMember(row: .object([
                "thread_id": .string("demo-thread"),
                "user_id": .string("demo-alex"),
                "role": .string("member"),
            ])),
        ].compactMap { $0 }
        latestByThread = ["demo-thread": ChatMessage(row: .object([
            "id": .string("demo-message"),
            "thread_id": .string("demo-thread"),
            "sender_id": .string("demo-alex"),
            "body": .string("Ready for the duel? (demo message)"),
            "created_at": .string(CloudTime.string(Date())),
        ]))].compactMapValues { $0 }
        duels = [Duel(row: .object([
            "id": .string("demo-duel"),
            "challenger_id": .string("demo-alex"),
            "challenged_id": .string("demo-me"),
            "deck_title": .string("Biology 101 (demo)"),
            "question_count": .number(10),
            "status": .string("pending"),
        ]))].compactMap { $0 }
        standings = [
            LeagueStanding(userID: "demo-alex", xp: 420, rank: 1),
            LeagueStanding(userID: "demo-me", xp: 340, rank: 2),
        ]
        studyRooms = [StudyRoom(row: .object([
            "id": .string("demo-room"), "code": .string("ROOM42"),
            "host_id": .string("demo-alex"),
            "title": .string("Biology focus (demo)"),
            "focus_minutes": .number(25),
            "status": .string("open"),
        ]))].compactMap { $0 }
        onlineUserIDs = ["demo-alex"]
        if case .unconfigured = authState {
            // Keep the unconfigured honesty line; demo is local.
        } else {
            authState = .signedOut
        }
    }
}
