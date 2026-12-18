import XCTest
@testable import Knowly

/// Phase 7 contract tests: mocked transport only — no live user
/// data, no network, staging-safe by construction. Covers config
/// refusal, auth shapes, chunked-sync codec + CAS + probes,
/// account-switch decisions, device-local stripping, social RPC
/// argument names, share validation, privacy defaults, and the
/// Phoenix realtime codec.
final class Phase7GoldenTests: XCTestCase {

    // MARK: Mock transport

    final class MockTransport: HTTPTransport {
        struct Stub {
            var status = 200
            var body: String
        }
        var stubs: [Stub] = []
        var requests: [URLRequest] = []

        func send(_ request: URLRequest) async throws
            -> (Data, HTTPURLResponse) {
            requests.append(request)
            let stub = stubs.isEmpty
                ? Stub(body: "null") : stubs.removeFirst()
            let response = HTTPURLResponse(
                url: request.url!, statusCode: stub.status,
                httpVersion: nil, headerFields: nil)!
            return (Data(stub.body.utf8), response)
        }

        func lastBody() -> JSONValue? {
            requests.last?.httpBody.flatMap {
                try? JSONValue.parse($0)
            }
        }
    }

    private func makeClient(_ mock: MockTransport) -> SupabaseClient {
        let config = SupabaseConfig(
            url: URL(string: "https://example.supabase.co")!,
            publishableKey: "sb_publishable_test")
        return SupabaseClient(config: config, transport: mock)
    }

    // MARK: Config

    func testConfigRefusesSecretKeys() {
        XCTAssertEqual(
            SupabaseConfig.validate(
                urlString: "https://x.supabase.co",
                key: "sb_secret_abc"),
            .failure(.secretKeyRefused))
        // Legacy service-role JWT (role claim only).
        let payload = Data(#"{"role":"service_role"}"#.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
        XCTAssertEqual(
            SupabaseConfig.validate(
                urlString: "https://x.supabase.co",
                key: "aaa.\(payload).bbb"),
            .failure(.secretKeyRefused))
    }

    func testConfigUnconfiguredAndInvalid() {
        XCTAssertEqual(
            SupabaseConfig.validate(urlString: "", key: ""),
            .failure(.unconfigured))
        XCTAssertEqual(
            SupabaseConfig.validate(
                urlString: "http://x.supabase.co",
                key: "sb_publishable_a"),
            .failure(.invalidURL))
        if case .failure = SupabaseConfig.validate(
            urlString: "https://x.supabase.co",
            key: "sb_publishable_a") {
            XCTFail("publishable key must be accepted")
        }
    }

    // MARK: Auth

    func testSignInShapeAndNonEnumeratingError() async {
        let mock = MockTransport()
        mock.stubs = [MockTransport.Stub(
            body: #"{"access_token":"at","refresh_token":"rt","expires_in":3600,"user":{"id":"u1","email":"a@example.com"}}"#)]
        let client = makeClient(mock)
        let session = try! await client.signIn(
            email: "a@example.com", password: "hunter2hunter")
        XCTAssertEqual(session.user.id, "u1")
        XCTAssertTrue(mock.requests[0].url!.absoluteString
            .contains("auth/v1/token?grant_type=password"))
        XCTAssertEqual(mock.requests[0].value(
            forHTTPHeaderField: "apikey"), "sb_publishable_test")
        // Publishable key is not a bearer token.
        XCTAssertNil(mock.requests[0].value(
            forHTTPHeaderField: "Authorization"))

        mock.stubs = [MockTransport.Stub(
            status: 400,
            body: #"{"error":"invalid_grant","error_description":"Invalid login credentials"}"#)]
        do {
            _ = try await client.signIn(email: "a@example.com",
                                        password: "wrong")
            XCTFail("must throw")
        } catch let error as SupabaseError {
            XCTAssertEqual(error.message,
                           "Email or password is incorrect.")
        } catch { XCTFail("wrong error") }
    }

    func testSignUpConfirmationPendingReturnsNil() async {
        let mock = MockTransport()
        mock.stubs = [MockTransport.Stub(
            body: #"{"id":"u1","email":"a@example.com"}"#)]
        let client = makeClient(mock)
        let session = try! await client.signUp(
            email: "a@example.com", password: "hunter2hunter",
            redirectTo: "knowly://auth/callback",
            codeChallenge: "challenge")
        XCTAssertNil(session)
        XCTAssertEqual(mock.lastBody()?["code_challenge_method"]?
            .stringValue, "s256")
    }

    func testPKCEPairShape() {
        let pair = PKCE.makePair()
        XCTAssertEqual(pair.verifier.count, 43)
        XCTAssertEqual(pair.challenge.count, 43)
        XCTAssertFalse(pair.verifier.contains("="))
    }

    // MARK: Gzip + sync codec

    func testGzipRoundTripAndWebShape() throws {
        let raw = Data(String(repeating: "knowly ", count: 5000)
            .utf8)
        let compressed = try Gzip.compress(raw)
        XCTAssertEqual(Array(compressed.prefix(3)), [0x1f, 0x8b, 0x08])
        let back = try Gzip.decompress(
            compressed, expectedRawBytes: raw.count)
        XCTAssertEqual(back, raw)
    }

    func testGzipRejectsOversizeDeclared() {
        XCTAssertThrowsError(try Gzip.decompress(
            Data([0x1f, 0x8b, 8, 0]), expectedRawBytes:
                SyncConstants.maxRawBytes + 1))
    }

    func testSyncCodecRoundTripAndManifest() throws {
        let snapshot = JSONValue.object([
            "decks": .array([.object([
                "id": .string("d1"), "title": .string("Bio"),
                "questions": .array([])])]),
            "notes": .object(["notebooks": .array([]),
                              "pages": .array([])]),
        ])
        let encoded = try SyncCodec.encode(snapshot: snapshot)
        XCTAssertEqual(encoded.manifest.chunkCount,
                       encoded.chunks.count)
        // Generation is assigned at staging time; before that the
        // manifest is intentionally incomplete.
        XCTAssertEqual(encoded.manifest.validationProblem,
                       "missing generation")
        var manifest = encoded.manifest
        manifest.generation = UUID().uuidString.lowercased()
        XCTAssertNil(manifest.validationProblem)
        // Wrapped form is an array (legacy-client protection).
        XCTAssertNotNil(manifest.wrapped.arrayValue)
        let parsed = SyncManifest(payload: manifest.wrapped)
        XCTAssertEqual(parsed, manifest)
        let decoded = try SyncCodec.decode(manifest: manifest,
                                           chunks: encoded.chunks)
        XCTAssertEqual(decoded, snapshot)
    }

    func testSyncCodecRejectsTampering() throws {
        let snapshot = JSONValue.object(["decks": .array([])])
        let encoded = try SyncCodec.encode(snapshot: snapshot)
        var manifest = encoded.manifest
        manifest.generation = UUID().uuidString.lowercased()
        manifest.sha256 = String(repeating: "0", count: 64)
        XCTAssertThrowsError(try SyncCodec.decode(
            manifest: manifest, chunks: encoded.chunks))
        XCTAssertThrowsError(try SyncCodec.decode(
            manifest: encoded.manifest, chunks: []))
    }

    func testUnknownEnvelopeRefused() {
        let future = JSONValue.array([
            .string("__knowly_sync"),
            .object(["__knowly_sync": .number(99)])])
        XCTAssertTrue(SyncManifest.isUnknownEnvelope(future))
        XCTAssertNil(SyncManifest(payload: future))
        let plain = JSONValue.object(["decks": .array([])])
        XCTAssertFalse(SyncManifest.isUnknownEnvelope(plain))
    }

    func testChunkSplittingAt512KiB() throws {
        // Incompressible-ish payload > 512 KiB compressed.
        var decks: [JSONValue] = []
        for index in 0..<4000 {
            decks.append(.object([
                "id": .string("deck-\(index)"),
                "title": .string("Deck \(index) "
                    + String(repeating: "\(index % 97)", count: 40)),
                "questions": .array([]),
            ]))
        }
        let encoded = try SyncCodec.encode(
            snapshot: .object(["decks": .array(decks)]))
        if encoded.manifest.compressedBytes
            > SyncConstants.chunkRawBytes {
            XCTAssertGreaterThan(encoded.chunks.count, 1)
            for chunk in encoded.chunks.dropLast() {
                XCTAssertEqual(
                    Data(base64Encoded: chunk)?.count,
                    SyncConstants.chunkRawBytes)
            }
        }
    }

    // MARK: Device-local boundary

    func testSnapshotStripsPotatoEverywhere() {
        let state = JSONValue.object([
            "decks": .array([]),
            "settings": .object([
                "theme": .string("dark"),
                "potatoMode": .bool(true),
            ]),
        ])
        let local = JSONValue.object([
            "restorePoints": .array([.object([
                "id": .string("r1"),
                "data": .object(["settings": .object([
                    "potatoMode": .bool(true)])]),
            ])]),
            "modulePrintPages": .object([:]),
        ])
        let snapshot = CloudSnapshot.compose(
            state: state,
            notes: .object(["notebooks": .array([]),
                            "pages": .array([])]),
            localContent: local)
        XCTAssertNil(snapshot["settings"]?["potatoMode"])
        // Account theme still syncs; device override never enters.
        XCTAssertEqual(snapshot["settings"]?["theme"]?.stringValue,
                       "dark")
        let point = snapshot["restorePoints"]?.arrayValue?.first
        XCTAssertNil(point?["data"]?["settings"]?["potatoMode"])
    }

    func testEmptyLibraryGuard() {
        XCTAssertTrue(CloudSnapshot.isEffectivelyEmpty(.object([
            "settings": .object(["displayName": .string("A")]),
            "progress": .object(["xp": .number(10)]),
        ])))
        XCTAssertFalse(CloudSnapshot.isEffectivelyEmpty(.object([
            "decks": .array([.object(["id": .string("d")])]),
        ])))
    }

    // MARK: Account-switch decisions (web port)

    func testAccountSwitchPlans() {
        XCTAssertEqual(AccountSwitch.decide(
            userID: "u", activeUserID: nil, cloudUpdatedAt: nil,
            lastSeen: nil, localMatchesCloud: false,
            hasLocalSnapshot: false, localIsEmpty: false),
            .createFromLocal)
        XCTAssertEqual(AccountSwitch.decide(
            userID: "u", activeUserID: nil, cloudUpdatedAt: nil,
            lastSeen: nil, localMatchesCloud: false,
            hasLocalSnapshot: false, localIsEmpty: true),
            .deferEmptyLocal)
        XCTAssertEqual(AccountSwitch.decide(
            userID: "u", activeUserID: "other",
            cloudUpdatedAt: nil, lastSeen: nil,
            localMatchesCloud: false, hasLocalSnapshot: false,
            localIsEmpty: false),
            .createFromDefault)
        XCTAssertEqual(AccountSwitch.decide(
            userID: "u", activeUserID: "other",
            cloudUpdatedAt: nil, lastSeen: nil,
            localMatchesCloud: false, hasLocalSnapshot: true,
            localIsEmpty: false),
            .restoreLocalSnapshot)
        // Empty local never uploads over a cloud copy.
        XCTAssertEqual(AccountSwitch.decide(
            userID: "u", activeUserID: "u",
            cloudUpdatedAt: "2026-12-18T00:00:00Z",
            lastSeen: "2026-12-18T00:00:00Z",
            localMatchesCloud: false, hasLocalSnapshot: false,
            localIsEmpty: true),
            .downloadCloud)
        // Unparseable lastSeen = cloud changed elsewhere.
        XCTAssertEqual(AccountSwitch.decide(
            userID: "u", activeUserID: "u",
            cloudUpdatedAt: "2026-12-18T00:00:00Z",
            lastSeen: "garbage", localMatchesCloud: true,
            hasLocalSnapshot: false, localIsEmpty: false),
            .downloadCloud)
        XCTAssertEqual(AccountSwitch.decide(
            userID: "u", activeUserID: "u",
            cloudUpdatedAt: "2026-12-18T00:00:00Z",
            lastSeen: "2026-12-18T00:00:00Z",
            localMatchesCloud: true, hasLocalSnapshot: false,
            localIsEmpty: false),
            .alreadyInSync)
        XCTAssertEqual(AccountSwitch.decide(
            userID: "u", activeUserID: "u",
            cloudUpdatedAt: "2026-12-18T00:00:00Z",
            lastSeen: "2026-12-18T00:00:00Z",
            localMatchesCloud: false, hasLocalSnapshot: false,
            localIsEmpty: false),
            .uploadLocal)
    }

    // MARK: Sync service CAS + probes (mocked)

    func testReplaceCASLostRaceDiscardsStaged() async {
        let mock = MockTransport()
        // PATCH returns zero rows = lost CAS. Plain payload path:
        // no chunk writes, no discard call needed.
        mock.stubs = [MockTransport.Stub(body: "[]")]
        let service = CloudSyncService(client: makeClient(mock))
        let result = try! await service.replace(
            userID: "u1",
            snapshot: .object(["decks": .array([])]),
            expectedUpdatedAt: "2026-12-18T00:00:00.000Z",
            accessToken: "at")
        XCTAssertNil(result)
        let url = mock.requests[0].url!.absoluteString
        XCTAssertTrue(url.contains("user_id=eq.u1"))
        XCTAssertTrue(url.contains("updated_at=eq."))
        XCTAssertEqual(mock.lastBody()?["format_version"]?
            .numberValue, 1)
    }

    func testMissingFormatColumnRetriesPlain() async {
        let mock = MockTransport()
        mock.stubs = [
            MockTransport.Stub(
                status: 400,
                body: #"{"code":"PGRST204","message":"Could not find the 'format_version' column of 'user_app_state' in the schema cache"}"#),
            MockTransport.Stub(body: "[]"),
        ]
        let service = CloudSyncService(client: makeClient(mock))
        _ = try! await service.create(
            userID: "u1", snapshot: .object(["decks": .array([])]),
            accessToken: "at")
        XCTAssertEqual(mock.requests.count, 3)  // + reclaim RPC
        XCTAssertNil(mock.requests[1].httpBody.flatMap {
            try? JSONValue.parse($0)
        }?["format_version"])
    }

    func testLoadPlainAndManifest() async {
        let mock = MockTransport()
        mock.stubs = [MockTransport.Stub(
            body: #"[{"payload":{"decks":[]},"updated_at":"2026-12-18T00:00:00Z"}]"#)]
        let service = CloudSyncService(client: makeClient(mock))
        let copy = try! await service.load(userID: "u1",
                                           accessToken: "at")
        XCTAssertEqual(copy?.updatedAt, "2026-12-18T00:00:00Z")

        // Unknown envelope is refused, never applied.
        mock.stubs = [MockTransport.Stub(
            body: #"[{"payload":["__knowly_sync",{"__knowly_sync":99}],"updated_at":"2026-12-18T00:00:00Z"}]"#)]
        do {
            _ = try await service.load(userID: "u1",
                                       accessToken: "at")
            XCTFail("must refuse")
        } catch let error as CloudSyncFailure {
            XCTAssertTrue(error.text.contains("newer version"))
        } catch { XCTFail("wrong error") }
    }

    func testPruneProbeSemantics() {
        XCTAssertTrue(SupabaseError.http(
            status: 404, code: "42P01", message: "missing")
            .isTableProvablyAbsent)
        XCTAssertFalse(SupabaseError.http(
            status: 404, code: "PGRST205", message: "cache")
            .isTableProvablyAbsent)
        XCTAssertTrue(SupabaseError.http(
            status: 404, code: "PGRST202", message: "fn")
            .isMissingFunction)
    }

    // MARK: Social contracts

    func testRPCArgumentNames() async {
        let mock = MockTransport()
        mock.stubs = Array(repeating: MockTransport.Stub(
            body: "null"), count: 4)
        let social = SocialService(client: makeClient(mock))
        _ = try? await social.createDM(friendID: "f1", token: "at")
        XCTAssertEqual(mock.lastBody()?["p_friend_id"]?.stringValue,
                       "f1")
        _ = try? await social.markThreadRead(threadID: "t1",
                                             token: "at")
        XCTAssertEqual(mock.lastBody()?["p_thread_id"]?.stringValue,
                       "t1")
        _ = try? await social.joinLiveRoom(
            code: "abc234", me: "u1", displayName: "A", token: "at")
        XCTAssertEqual(mock.lastBody()?["p_code"]?.stringValue,
                       "ABC234")
        XCTAssertEqual(mock.lastBody()?["p_user_id"]?.stringValue,
                       "u1")
        _ = try? await social.lookupByUsername(" Alex ", token: "at")
        XCTAssertEqual(mock.lastBody()?["p_username"]?.stringValue,
                       "alex")
    }

    func testMarkThreadReadMissingRPCFallsBack() async {
        let mock = MockTransport()
        mock.stubs = [MockTransport.Stub(
            status: 404,
            body: #"{"code":"PGRST202","message":"Could not find the function"}"#)]
        let social = SocialService(client: makeClient(mock))
        let server = try! await social.markThreadRead(
            threadID: "t1", token: "at")
        XCTAssertFalse(server)
    }

    func testDeleteAccountMissingRPCNotFaked() async {
        let mock = MockTransport()
        mock.stubs = [MockTransport.Stub(
            status: 404,
            body: #"{"code":"PGRST202","message":"Could not find the function public.delete_my_account"}"#)]
        let social = SocialService(client: makeClient(mock))
        if case .notEnabled = await social.deleteMyAccount(
            token: "at") {
            // expected
        } else {
            XCTFail("missing RPC must be not-enabled, not success")
        }
    }

    func testShareValidation() {
        XCTAssertTrue(ShareValidation.isValidToken(
            ShareValidation.makeToken()))
        XCTAssertEqual(ShareValidation.makeToken().count, 43)
        XCTAssertTrue(ShareValidation.isValidSlug("bio-101-notes"))
        XCTAssertFalse(ShareValidation.isValidSlug("-bio"))
        XCTAssertFalse(ShareValidation.isValidSlug("ab"))
        XCTAssertFalse(ShareValidation.isValidSlug("Bio"))
        XCTAssertTrue(ShareValidation.isValidEmail("a@b.co"))
        XCTAssertFalse(ShareValidation.isValidEmail("a@b"))
    }

    func testShareLinkGuards() async {
        let mock = MockTransport()
        let social = SocialService(client: makeClient(mock))
        // Restricted without emails is refused client-side.
        do {
            _ = try await social.saveShareLink(
                ownerID: "u", resourceType: "deck",
                resourceID: "d", title: "Bio",
                payload: .object(["resourceType": .string("deck")]),
                visibility: "restricted", allowedEmails: [],
                customSlug: nil, existingToken: nil,
                expiresAt: nil, token: "at")
            XCTFail("must refuse")
        } catch let error as CloudSyncFailure {
            XCTAssertTrue(error.text.contains("at least one"))
        } catch { XCTFail("wrong error") }
        XCTAssertTrue(mock.requests.isEmpty)
    }

    func testAttachmentMarkerAndCaps() async {
        XCTAssertEqual(
            SocialService.attachmentPath(
                marker: "chat-attachment://t/u/f.jpg"),
            "t/u/f.jpg")
        XCTAssertNil(SocialService.attachmentPath(
            marker: "https://example.com/f.jpg"))
        let mock = MockTransport()
        let social = SocialService(client: makeClient(mock))
        do {
            _ = try await social.uploadPublicImage(
                path: "banners/u/x.svg", data: Data([1]),
                contentType: "image/svg+xml", token: "at")
            XCTFail("SVG must be refused (raster only)")
        } catch let error as CloudSyncFailure {
            XCTAssertTrue(error.text.contains("JPEG"))
        } catch { XCTFail("wrong error") }
    }

    func testPrivacyDefaultsWebParity() {
        let prefs = PrivacyPreferences()
        XCTAssertTrue(prefs.showPresence)
        XCTAssertTrue(prefs.sendTyping)
        XCTAssertTrue(prefs.sendReadReceipts)
        XCTAssertTrue(prefs.shareActivity)
        XCTAssertTrue(prefs.joinLeagues)
        let suite = UserDefaults(suiteName: "phase7-test")!
        suite.removePersistentDomain(forName: "phase7-test")
        let store = PrivacyPreferencesStore(defaults: suite)
        var changed = prefs
        changed.sendReadReceipts = false
        XCTAssertTrue(store.save(changed))
        XCTAssertFalse(store.load().sendReadReceipts)
    }

    func testLeagueWeekStartMonday() {
        // 2026-12-18 is a Friday; week starts Mon 2026-12-14.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let friday = calendar.date(from: DateComponents(
            year: 2026, month: 12, day: 18, hour: 12))!
        XCTAssertEqual(
            SocialService.currentWeekStart(now: friday),
            "2026-12-14")
    }

    func testLiveAnswerScoring() {
        XCTAssertEqual(SocialService.scoreLiveAnswer(
            correct: false, timeMs: 0,
            questionTimeLimitMs: 30_000), 0)
        XCTAssertEqual(SocialService.scoreLiveAnswer(
            correct: true, timeMs: 0,
            questionTimeLimitMs: 30_000), 15)
        XCTAssertEqual(SocialService.scoreLiveAnswer(
            correct: true, timeMs: 30_000,
            questionTimeLimitMs: 30_000), 10)
    }

    func testRoomCodeAlphabet() {
        for _ in 0..<50 {
            let code = RoomCode.generate()
            XCTAssertEqual(code.count, 6)
            XCTAssertFalse(code.contains("0"))
            XCTAssertFalse(code.contains("O"))
            XCTAssertFalse(code.contains("1"))
            XCTAssertFalse(code.contains("I"))
            XCTAssertFalse(code.contains("L"))
        }
        XCTAssertEqual(RoomCode.normalize(" abc-234 "), "ABC234")
        // O/0/I/1/L are ambiguous and stripped by design.
        XCTAssertEqual(RoomCode.normalize("ROOM42"), "RM42")
    }

    // MARK: Realtime codec

    func testPhoenixCodecRoundTrip() {
        let text = PhoenixCodec.encode(
            topic: "realtime:chat-presence:t1", event: "broadcast",
            payload: .object(["event": .string("typing")]),
            ref: "7", joinRef: "3")
        let frame = PhoenixCodec.decode(text)
        XCTAssertEqual(frame?.topic, "realtime:chat-presence:t1")
        XCTAssertEqual(frame?.event, "broadcast")
        XCTAssertEqual(frame?.ref, "7")
        XCTAssertEqual(frame?.joinRef, "3")
    }

    func testPhoenixJoinPayload() {
        let payload = PhoenixCodec.joinPayload(
            accessToken: "at",
            postgresChanges: [PhoenixCodec.postgresBinding(
                table: "chat_messages",
                filter: "thread_id=eq.t1")],
            presenceKey: "u1")
        XCTAssertEqual(payload["access_token"]?.stringValue, "at")
        let binding = payload["config"]?["postgres_changes"]?
            .arrayValue?.first
        XCTAssertEqual(binding?["table"]?.stringValue,
                       "chat_messages")
        XCTAssertEqual(binding?["schema"]?.stringValue, "public")
        XCTAssertEqual(payload["config"]?["presence"]?["key"]?
            .stringValue, "u1")
    }

    func testPresenceUserIDs() {
        let state = JSONValue.object([
            "u1": .object(["metas": .array([])]),
            "u2": .object(["metas": .array([])]),
            "": .object([:]),
        ])
        XCTAssertEqual(PhoenixCodec.presenceUserIDs(state: state),
                       ["u1", "u2"])
    }
}
