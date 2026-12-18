import CryptoKit
import Foundation
import Security

// Phase 7 cloud client (spec section 10, UI draft 2.2/2.16/2.17).
//
// Client-approach decision (docs/phase7/01): direct REST + Phoenix
// Realtime over URLSession, behind a transport protocol, instead of the
// supabase-swift SDK. The SDK's stable v2 line supports iOS 16, but it
// is fast-moving (v3 is an alpha requiring Xcode 26 / Swift 6.2), adds
// an SPM fetch + transitive dependencies to every zero-budget CI run,
// and Knowly needs exact PostgREST semantics anyway (updated_at
// compare-and-swap, missing-table/column/RPC probes, ignore-duplicates
// chunk upserts). A direct client is fully contract-testable with a
// mocked transport and no live user data. The transport protocol is
// the seam if the SDK is adopted later.
//
// Hard rules:
// - Publishable/anon key only, from build configuration. A
//   service-role / secret key is refused at startup, never sent.
// - Supabase is optional: absent config = local-first operation,
//   cloud surfaces say so plainly. Nothing blocks local study.
// - Identity always comes from the server session. Client-supplied
//   user ids are only ever row fields the server guards re-check
//   (RLS + guard triggers), never proof of who is acting.
// - Session tokens live in the Keychain, this-device-only.

/// Build-time Supabase configuration. Values come from Info.plist keys
/// fed by build settings (project.yml: SUPABASE_URL /
/// SUPABASE_PUBLISHABLE_KEY, empty by default). Empty = unconfigured.
struct SupabaseConfig: Equatable {
    let url: URL
    let publishableKey: String

    enum ConfigError: Error, Equatable {
        case unconfigured
        case invalidURL
        case secretKeyRefused
    }

    /// Validate a candidate config. Secret/service-role keys are
    /// refused outright: they must never ship in an app binary.
    static func validate(urlString: String,
                         key: String) -> Result<SupabaseConfig, ConfigError> {
        let trimmedURL = urlString.trimmingCharacters(in: .whitespaces)
        let trimmedKey = key.trimmingCharacters(in: .whitespaces)
        guard !trimmedURL.isEmpty, !trimmedKey.isEmpty else {
            return .failure(.unconfigured)
        }
        if trimmedKey.hasPrefix("sb_secret_")
            || Self.jwtRole(trimmedKey) == "service_role" {
            return .failure(.secretKeyRefused)
        }
        guard let url = URL(string: trimmedURL),
              url.scheme == "https", url.host != nil else {
            return .failure(.invalidURL)
        }
        return .success(SupabaseConfig(url: url, publishableKey: trimmedKey))
    }

    /// Role claim of a legacy JWT anon/service key, if it is one.
    /// Publishable keys (sb_publishable_...) are not JWTs: nil.
    static func jwtRole(_ key: String) -> String? {
        let parts = key.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var payload = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while payload.count % 4 != 0 { payload += "=" }
        guard let data = Data(base64Encoded: payload),
              let json = try? JSONValue.parse(data) else { return nil }
        return json["role"]?.stringValue
    }

    static func fromBundle(_ bundle: Bundle = .main)
        -> Result<SupabaseConfig, ConfigError> {
        #if DEBUG
        // Screenshot/demo runs must never reach the network, even on a
        // configured build: demo data is labelled and local only.
        if ProcessInfo.processInfo.arguments.contains(where: {
            $0.hasPrefix("-knowly-seed-") || $0.hasPrefix("-knowly-show-")
        }) {
            return .failure(.unconfigured)
        }
        #endif
        let url = bundle.object(forInfoDictionaryKey: "SUPABASE_URL")
            as? String ?? ""
        let key = bundle.object(
            forInfoDictionaryKey: "SUPABASE_PUBLISHABLE_KEY") as? String ?? ""
        // Unexpanded build-setting placeholders read as unconfigured.
        if url.contains("$(") || key.contains("$(") {
            return .failure(.unconfigured)
        }
        return validate(urlString: url, key: key)
    }
}

/// One HTTP round trip. URLSession in production; a scripted mock in
/// contract tests (no live user data is ever touched by tests/CI).
protocol HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

struct URLSessionTransport: HTTPTransport {
    let session: URLSession
    init(session: URLSession = .shared) { self.session = session }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SupabaseError.transport("Non-HTTP response")
        }
        return (data, http)
    }
}

/// Typed failure surface. `code` carries the PostgREST/Postgres code
/// (42P01, PGRST202/205, 23505, 23514, ...) so callers can run the
/// missing-backend probes the web client runs, instead of string
/// matching alone.
enum SupabaseError: Error, Equatable {
    case unconfigured
    case signedOut
    case sessionExpired
    case transport(String)
    case http(status: Int, code: String?, message: String)

    var code: String? {
        if case .http(_, let code, _) = self { return code }
        return nil
    }
    var message: String {
        switch self {
        case .unconfigured:
            return "Cloud isn't set up in this build. Studying works "
                + "offline on this device."
        case .signedOut:
            return "Sign in to use this. Studying, notes and import "
                + "work without an account."
        case .sessionExpired:
            return "Your session expired. Sign in again to resume "
                + "sync. Your library on this device is untouched."
        case .transport:
            return "Can't reach the server. You can keep studying "
                + "offline."
        case .http(_, _, let message):
            return message
        }
    }

    /// Missing table (chunk table before the unlimited-sync
    /// migration, or a stale PostgREST schema cache).
    var isMissingTable: Bool {
        code == "42P01" || code == "PGRST205"
    }
    /// Postgres itself says the table does not exist. Only this
    /// proves an erase has nothing left to delete; a schema-cache
    /// miss (PGRST205) never does (web parity).
    var isTableProvablyAbsent: Bool { code == "42P01" }
    /// Missing RPC (delete_my_account, mark_thread_read, prune...).
    var isMissingFunction: Bool {
        code == "PGRST202" || code == "42883"
            || message.lowercased().contains("could not find the function")
    }
    /// Missing format_version column: unlimited-sync migration absent.
    var isMissingFormatColumn: Bool {
        message.contains("format_version")
            && (message.lowercased().contains("column")
                || message.lowercased().contains("schema cache")
                || message.lowercased().contains("does not exist"))
    }
    var isPayloadCheckRejection: Bool {
        message.contains("user_app_state_payload_check")
    }
}

/// Authenticated user as the server reports it.
struct AuthUser: Equatable, Codable {
    var id: String
    var email: String?
}

/// A GoTrue session. Stored in the Keychain only.
struct AuthSession: Equatable, Codable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var user: AuthUser

    var isExpiringSoon: Bool {
        expiresAt.timeIntervalSinceNow < 60
    }
}

/// Keychain-backed session storage: this device only, available after
/// first unlock (background sync), never iCloud-synced.
final class KeychainSessionStore {
    private let service: String
    private let account = "supabase-session"

    init(service: String = Bundle.main.bundleIdentifier
            ?? "com.FrxdWasHere.knowly") {
        self.service = service
    }

    private var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func save(_ session: AuthSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        var query = baseQuery
        SecItemDelete(query as CFDictionary)
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] =
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }

    func load() -> AuthSession? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item)
                == errSecSuccess,
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(AuthSession.self, from: data)
    }

    func clear() {
        SecItemDelete(baseQuery as CFDictionary)
    }

    /// PKCE verifier for email confirmation / password-reset deep
    /// links, kept beside the session (never in UserDefaults).
    func savePKCEVerifier(_ verifier: String) {
        var query = baseQuery
        query[kSecAttrAccount as String] = "pkce-verifier"
        SecItemDelete(query as CFDictionary)
        query[kSecValueData as String] = Data(verifier.utf8)
        query[kSecAttrAccessible as String] =
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }

    func loadPKCEVerifier() -> String? {
        var query = baseQuery
        query[kSecAttrAccount as String] = "pkce-verifier"
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item)
                == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func clearPKCEVerifier() {
        var query = baseQuery
        query[kSecAttrAccount as String] = "pkce-verifier"
        SecItemDelete(query as CFDictionary)
    }
}

/// The REST client: Auth (GoTrue), PostgREST tables/RPC, Storage.
/// One instance per config; session is supplied per call so account
/// switches can never retarget an in-flight request silently.
final class SupabaseClient {
    let config: SupabaseConfig
    private let transport: HTTPTransport

    init(config: SupabaseConfig,
         transport: HTTPTransport = URLSessionTransport()) {
        self.config = config
        self.transport = transport
    }

    // MARK: Request plumbing

    func makeRequest(path: String,
                     query: [URLQueryItem] = [],
                     method: String = "GET",
                     body: Data? = nil,
                     accessToken: String? = nil,
                     headers: [String: String] = [:]) -> URLRequest {
        var components = URLComponents(
            url: config.url.appendingPathComponent(path),
            resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        // Publishable keys are not bearer tokens (web client strips
        // them too); only a real session JWT rides Authorization.
        if let accessToken {
            request.setValue("Bearer \(accessToken)",
                             forHTTPHeaderField: "Authorization")
        } else if SupabaseConfig.jwtRole(config.publishableKey) != nil {
            request.setValue("Bearer \(config.publishableKey)",
                             forHTTPHeaderField: "Authorization")
        }
        if body != nil {
            request.setValue("application/json",
                             forHTTPHeaderField: "Content-Type")
        }
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        return request
    }

    /// Send and decode JSON; non-2xx becomes a typed SupabaseError
    /// carrying the server code/message (never the request body,
    /// which may hold a password or library snapshot).
    @discardableResult
    func sendJSON(_ request: URLRequest) async throws -> JSONValue {
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch let error as SupabaseError {
            throw error
        } catch {
            throw SupabaseError.transport(
                (error as NSError).domain)
        }
        if (200..<300).contains(response.statusCode) {
            if data.isEmpty { return .null }
            return (try? JSONValue.parse(data)) ?? .null
        }
        let parsed = try? JSONValue.parse(data)
        let code: String? = parsed?["code"]?.stringValue
            ?? parsed?["error_code"]?.stringValue
        var message: String? = parsed?["message"]?.stringValue
        if message == nil { message = parsed?["msg"]?.stringValue }
        if message == nil {
            message = parsed?["error_description"]?.stringValue
        }
        if message == nil {
            message = parsed?["error"]?.stringValue
        }
        let finalMessage = message
            ?? "Request failed (\(response.statusCode))."
        if response.statusCode == 401 {
            throw SupabaseError.http(status: 401, code: code,
                                     message: finalMessage)
        }
        throw SupabaseError.http(status: response.statusCode,
                                 code: code, message: finalMessage)
    }

    func sendRaw(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await transport.send(request)
        guard (200..<300).contains(response.statusCode) else {
            let parsed = try? JSONValue.parse(data)
            throw SupabaseError.http(
                status: response.statusCode,
                code: parsed?["code"]?.stringValue,
                message: parsed?["message"]?.stringValue
                    ?? "Request failed (\(response.statusCode)).")
        }
        return data
    }

    // MARK: PostgREST

    struct Filter {
        var column: String
        var op: String
        var value: String
        static func eq(_ column: String, _ value: String) -> Filter {
            Filter(column: column, op: "eq", value: value)
        }
        static func neq(_ column: String, _ value: String) -> Filter {
            Filter(column: column, op: "neq", value: value)
        }
        static func `in`(_ column: String, _ values: [String]) -> Filter {
            Filter(column: column, op: "in",
                   value: "(" + values.joined(separator: ",") + ")")
        }
        static func or(_ expression: String) -> Filter {
            Filter(column: "or", op: "", value: "(" + expression + ")")
        }
        var queryItem: URLQueryItem {
            URLQueryItem(name: column,
                         value: op.isEmpty ? value : "\(op).\(value)")
        }
    }

    /// SELECT rows. `range` is inclusive (PostgREST offset/limit).
    func select(table: String, columns: String = "*",
                filters: [Filter] = [], order: String? = nil,
                limit: Int? = nil, offset: Int? = nil,
                accessToken: String?) async throws -> [JSONValue] {
        var query = [URLQueryItem(name: "select", value: columns)]
        query += filters.map(\.queryItem)
        if let order {
            query.append(URLQueryItem(name: "order", value: order))
        }
        if let limit {
            query.append(URLQueryItem(name: "limit", value: "\(limit)"))
        }
        if let offset {
            query.append(URLQueryItem(name: "offset", value: "\(offset)"))
        }
        let result = try await sendJSON(makeRequest(
            path: "rest/v1/\(table)", query: query,
            accessToken: accessToken))
        return result.arrayValue ?? []
    }

    func selectOne(table: String, columns: String = "*",
                   filters: [Filter],
                   accessToken: String?) async throws -> JSONValue? {
        try await select(table: table, columns: columns,
                         filters: filters, limit: 1,
                         accessToken: accessToken).first
    }

    /// INSERT (or upsert) rows, returning representations.
    @discardableResult
    func insert(table: String, rows: [JSONValue],
                onConflict: String? = nil,
                ignoreDuplicates: Bool = false,
                returning: Bool = true,
                accessToken: String?) async throws -> [JSONValue] {
        var query: [URLQueryItem] = []
        var prefer: [String] = []
        if let onConflict {
            query.append(URLQueryItem(name: "on_conflict",
                                      value: onConflict))
            prefer.append(ignoreDuplicates
                ? "resolution=ignore-duplicates"
                : "resolution=merge-duplicates")
        }
        prefer.append(returning ? "return=representation"
                                : "return=minimal")
        let body = try JSONValue.array(rows).serializedData()
        let result = try await sendJSON(makeRequest(
            path: "rest/v1/\(table)", query: query, method: "POST",
            body: body, accessToken: accessToken,
            headers: ["Prefer": prefer.joined(separator: ",")]))
        return result.arrayValue ?? []
    }

    /// UPDATE matching rows, returning representations. Zero rows is
    /// a normal result (compare-and-swap lost), not an error.
    @discardableResult
    func update(table: String, patch: JSONValue,
                filters: [Filter],
                accessToken: String?) async throws -> [JSONValue] {
        let body = try patch.serializedData()
        let result = try await sendJSON(makeRequest(
            path: "rest/v1/\(table)",
            query: filters.map(\.queryItem), method: "PATCH",
            body: body, accessToken: accessToken,
            headers: ["Prefer": "return=representation"]))
        return result.arrayValue ?? []
    }

    func delete(table: String, filters: [Filter],
                accessToken: String?) async throws {
        try await sendJSON(makeRequest(
            path: "rest/v1/\(table)",
            query: filters.map(\.queryItem), method: "DELETE",
            accessToken: accessToken,
            headers: ["Prefer": "return=minimal"]))
    }

    /// Call a Postgres function. Arguments are named (p_...) exactly
    /// as the web call sites pass them.
    func rpc(_ function: String, args: JSONValue = .object([:]),
             accessToken: String?) async throws -> JSONValue {
        let body = try args.serializedData()
        return try await sendJSON(makeRequest(
            path: "rest/v1/rpc/\(function)", method: "POST",
            body: body, accessToken: accessToken))
    }

    // MARK: Storage

    /// Upload bytes to a bucket path. Chat attachments are private:
    /// callers store the marker, never a URL.
    func uploadObject(bucket: String, path: String, data: Data,
                      contentType: String,
                      accessToken: String) async throws {
        var request = makeRequest(
            path: "storage/v1/object/\(bucket)/\(path)",
            method: "POST", body: data, accessToken: accessToken)
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue("false", forHTTPHeaderField: "x-upsert")
        try await sendJSON(request)
    }

    /// Short-lived signed URL for a private object. Never persisted.
    func signedURL(bucket: String, path: String,
                   expiresIn: Int = 3600,
                   accessToken: String) async throws -> URL {
        let body = try JSONValue.object(
            ["expiresIn": .number(Double(expiresIn))]).serializedData()
        let result = try await sendJSON(makeRequest(
            path: "storage/v1/object/sign/\(bucket)/\(path)",
            method: "POST", body: body, accessToken: accessToken))
        guard let signed = result["signedURL"]?.stringValue else {
            throw SupabaseError.http(status: 0, code: nil,
                                     message: "No signed URL returned.")
        }
        if signed.hasPrefix("http") { return URL(string: signed)! }
        // Relative form: /object/sign/... under the storage API.
        let base = config.url.appendingPathComponent("storage/v1")
        return URL(string: base.absoluteString + signed)!
    }

    func deleteObjects(bucket: String, paths: [String],
                       accessToken: String) async throws {
        let body = try JSONValue.object(
            ["prefixes": .array(paths.map(JSONValue.string))])
            .serializedData()
        try await sendJSON(makeRequest(
            path: "storage/v1/object/\(bucket)", method: "DELETE",
            body: body, accessToken: accessToken))
    }

    func publicURL(bucket: String, path: String) -> URL {
        config.url.appendingPathComponent(
            "storage/v1/object/public/\(bucket)/\(path)")
    }

    // MARK: Auth (GoTrue, email/password parity — web has no OAuth)

    private func parseSession(_ json: JSONValue) -> AuthSession? {
        guard let access = json["access_token"]?.stringValue,
              let refresh = json["refresh_token"]?.stringValue,
              let userID = json["user"]?["id"]?.stringValue else {
            return nil
        }
        let expiresAt: Date
        if let epoch = json["expires_at"]?.numberValue {
            expiresAt = Date(timeIntervalSince1970: epoch)
        } else if let seconds = json["expires_in"]?.numberValue {
            expiresAt = Date().addingTimeInterval(seconds)
        } else {
            expiresAt = Date().addingTimeInterval(3600)
        }
        return AuthSession(
            accessToken: access, refreshToken: refresh,
            expiresAt: expiresAt,
            user: AuthUser(id: userID,
                           email: json["user"]?["email"]?.stringValue))
    }

    func signIn(email: String, password: String) async throws
        -> AuthSession {
        let body = try JSONValue.object([
            "email": .string(email), "password": .string(password),
        ]).serializedData()
        do {
            let result = try await sendJSON(makeRequest(
                path: "auth/v1/token",
                query: [URLQueryItem(name: "grant_type",
                                     value: "password")],
                method: "POST", body: body))
            guard let session = parseSession(result) else {
                throw SupabaseError.http(
                    status: 0, code: nil,
                    message: "Email or password is incorrect.")
            }
            return session
        } catch let error as SupabaseError {
            // Non-enumerating: same text for wrong email or password.
            if case .http(let status, _, _) = error,
               status == 400 || status == 401 {
                throw SupabaseError.http(
                    status: status, code: error.code,
                    message: "Email or password is incorrect.")
            }
            throw error
        }
    }

    /// Sign up. Returns a session when email confirmation is off on
    /// the server, nil when a confirmation email was sent. Which one
    /// happens is server auth config (unknown until probed live).
    func signUp(email: String, password: String,
                redirectTo: String,
                codeChallenge: String?) async throws -> AuthSession? {
        var fields: [String: JSONValue] = [
            "email": .string(email), "password": .string(password),
        ]
        if let codeChallenge {
            fields["code_challenge"] = .string(codeChallenge)
            fields["code_challenge_method"] = .string("s256")
        }
        let body = try JSONValue.object(fields).serializedData()
        let result = try await sendJSON(makeRequest(
            path: "auth/v1/signup",
            query: [URLQueryItem(name: "redirect_to",
                                 value: redirectTo)],
            method: "POST", body: body))
        return parseSession(result)
    }

    func refresh(session: AuthSession) async throws -> AuthSession {
        let body = try JSONValue.object(
            ["refresh_token": .string(session.refreshToken)])
            .serializedData()
        do {
            let result = try await sendJSON(makeRequest(
                path: "auth/v1/token",
                query: [URLQueryItem(name: "grant_type",
                                     value: "refresh_token")],
                method: "POST", body: body))
            guard let refreshed = parseSession(result) else {
                throw SupabaseError.sessionExpired
            }
            return refreshed
        } catch let error as SupabaseError {
            if case .http = error { throw SupabaseError.sessionExpired }
            throw error
        }
    }

    /// Exchange a PKCE auth code from a confirmation/reset deep link.
    func exchangeCode(_ code: String,
                      verifier: String) async throws -> AuthSession {
        let body = try JSONValue.object([
            "auth_code": .string(code),
            "code_verifier": .string(verifier),
        ]).serializedData()
        let result = try await sendJSON(makeRequest(
            path: "auth/v1/token",
            query: [URLQueryItem(name: "grant_type", value: "pkce")],
            method: "POST", body: body))
        guard let session = parseSession(result) else {
            throw SupabaseError.sessionExpired
        }
        return session
    }

    func resendConfirmation(email: String,
                            redirectTo: String) async throws {
        let body = try JSONValue.object([
            "type": .string("signup"), "email": .string(email),
        ]).serializedData()
        try await sendJSON(makeRequest(
            path: "auth/v1/resend",
            query: [URLQueryItem(name: "redirect_to",
                                 value: redirectTo)],
            method: "POST", body: body))
    }

    /// Enumeration-safe: the UI reports the same text either way.
    func requestPasswordReset(email: String, redirectTo: String,
                              codeChallenge: String?) async throws {
        var fields: [String: JSONValue] = ["email": .string(email)]
        if let codeChallenge {
            fields["code_challenge"] = .string(codeChallenge)
            fields["code_challenge_method"] = .string("s256")
        }
        let body = try JSONValue.object(fields).serializedData()
        try await sendJSON(makeRequest(
            path: "auth/v1/recover",
            query: [URLQueryItem(name: "redirect_to",
                                 value: redirectTo)],
            method: "POST", body: body))
    }

    func updatePassword(_ password: String,
                        accessToken: String) async throws {
        let body = try JSONValue.object(
            ["password": .string(password)]).serializedData()
        try await sendJSON(makeRequest(
            path: "auth/v1/user", method: "PUT", body: body,
            accessToken: accessToken))
    }

    func currentUser(accessToken: String) async throws -> AuthUser {
        let result = try await sendJSON(makeRequest(
            path: "auth/v1/user", accessToken: accessToken))
        guard let id = result["id"]?.stringValue else {
            throw SupabaseError.sessionExpired
        }
        return AuthUser(id: id, email: result["email"]?.stringValue)
    }

    /// scope "local" (this device) or "global" (everywhere).
    func signOut(accessToken: String, scope: String) async throws {
        try await sendJSON(makeRequest(
            path: "auth/v1/logout",
            query: [URLQueryItem(name: "scope", value: scope)],
            method: "POST", accessToken: accessToken))
    }
}

/// PKCE pair for email deep links (S256, RFC 7636).
enum PKCE {
    static func makePair() -> (verifier: String, challenge: String) {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = base64URL(Data(bytes))
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return (verifier, base64URL(Data(digest)))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// ISO-8601 timestamps as PostgREST returns them (with/without
/// fractional seconds, Z or offset).
enum CloudTime {
    static func parse(_ string: String?) -> Date? {
        guard let string else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime,
                                    .withFractionalSeconds]
        if let date = fractional.date(from: string) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: string)
    }

    static func string(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime,
                                   .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
