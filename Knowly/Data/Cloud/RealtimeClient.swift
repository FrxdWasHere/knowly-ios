import Foundation

// Supabase Realtime over Phoenix Channels (vsn 2.0.0 JSON
// serializer), implemented directly on URLSessionWebSocketTask:
// - postgres_changes bindings for the tables the web subscribes to
//   (chat_messages, chat_threads, chat_message_reactions,
//   friendships, live_rooms, live_room_players, study_rooms,
//   study_room_members; live publication covers 17 tables);
// - presence (chat-presence:global, chat-presence:<threadId>) and
//   typing broadcast, gated by privacy preferences at the caller;
// - heartbeat, join with the session access token, token refresh
//   re-join, bounded exponential reconnect.
// Replica identity is unknown (not in the schema evidence), so
// change payloads are treated as invalidation signals: the store
// refetches through REST/RLS instead of trusting row images.

enum RealtimeEvent {
    case postgresChange(table: String, eventType: String)
    case presenceSync(channel: String, userIDs: [String])
    case broadcast(channel: String, event: String, payload: JSONValue)
    case joined(channel: String)
    case joinFailed(channel: String, reason: String)
    case disconnected
}

/// Pure Phoenix message codec, contract-tested without a socket.
enum PhoenixCodec {
    static func encode(topic: String, event: String,
                       payload: JSONValue, ref: String?,
                       joinRef: String?) -> String {
        // vsn 2.0.0 array form: [join_ref, ref, topic, event, payload]
        let frame = JSONValue.array([
            joinRef.map(JSONValue.string) ?? .null,
            ref.map(JSONValue.string) ?? .null,
            .string(topic), .string(event), payload,
        ])
        let data = (try? frame.serializedData()) ?? Data()
        return String(data: data, encoding: .utf8) ?? ""
    }

    struct Frame {
        var joinRef: String?
        var ref: String?
        var topic: String
        var event: String
        var payload: JSONValue
    }

    static func decode(_ text: String) -> Frame? {
        guard let json = try? JSONValue.parse(Data(text.utf8)) else {
            return nil
        }
        if let array = json.arrayValue, array.count == 5,
           let topic = array[2].stringValue,
           let event = array[3].stringValue {
            return Frame(joinRef: array[0].stringValue,
                         ref: array[1].stringValue,
                         topic: topic, event: event,
                         payload: array[4])
        }
        // vsn 1.0.0 object form, tolerated on read.
        if let topic = json["topic"]?.stringValue,
           let event = json["event"]?.stringValue {
            return Frame(joinRef: json["join_ref"]?.stringValue,
                         ref: json["ref"]?.stringValue,
                         topic: topic, event: event,
                         payload: json["payload"] ?? .object([:]))
        }
        return nil
    }

    /// Join payload for a channel: config with postgres_changes
    /// bindings, presence key, broadcast ack/self settings, and the
    /// session access token (RLS applies to changes).
    static func joinPayload(accessToken: String,
                            postgresChanges: [JSONValue] = [],
                            presenceKey: String? = nil,
                            broadcastSelf: Bool = false) -> JSONValue {
        var config: [String: JSONValue] = [
            "broadcast": .object([
                "ack": .bool(false),
                "self": .bool(broadcastSelf),
            ]),
            "presence": .object([
                "key": .string(presenceKey ?? ""),
                "enabled": .bool(presenceKey != nil),
            ]),
            "postgres_changes": .array(postgresChanges),
            "private": .bool(false),
        ]
        config["broadcast"] = .object([
            "ack": .bool(false), "self": .bool(broadcastSelf)])
        return .object([
            "config": .object(config),
            "access_token": .string(accessToken),
        ])
    }

    static func postgresBinding(event: String = "*",
                                table: String,
                                filter: String? = nil) -> JSONValue {
        var binding: [String: JSONValue] = [
            "event": .string(event),
            "schema": .string("public"),
            "table": .string(table),
        ]
        if let filter { binding["filter"] = .string(filter) }
        return .object(binding)
    }

    /// Presence state payload -> user ids present. Handles both the
    /// presence_state full map and presence_diff joins/leaves when
    /// merged by the caller.
    static func presenceUserIDs(state: JSONValue) -> [String] {
        guard let object = state.objectValue else { return [] }
        return object.keys.filter { !$0.isEmpty }.sorted()
    }
}

final class RealtimeClient {
    private let config: SupabaseConfig
    private var task: URLSessionWebSocketTask?
    private var refCounter = 0
    private var heartbeatTimer: Timer?
    private var reconnectAttempts = 0
    private var shouldReconnect = false
    private var accessToken: String = ""
    private var channels: [String: ChannelSpec] = [:]
    private var presenceState: [String: Set<String>] = [:]

    var onEvent: ((RealtimeEvent) -> Void)?

    struct ChannelSpec {
        var topic: String  // realtime:<name>
        var postgresChanges: [JSONValue]
        var presenceKey: String?
        var broadcastSelf: Bool
        var joinRef: String?
    }

    init(config: SupabaseConfig) { self.config = config }

    private var socketURL: URL {
        var components = URLComponents(
            url: config.url.appendingPathComponent(
                "realtime/v1/websocket"),
            resolvingAgainstBaseURL: false)!
        components.scheme = "wss"
        components.queryItems = [
            URLQueryItem(name: "apikey",
                         value: config.publishableKey),
            URLQueryItem(name: "vsn", value: "2.0.0"),
        ]
        return components.url!
    }

    func connect(accessToken: String) {
        self.accessToken = accessToken
        shouldReconnect = true
        openSocket()
    }

    func disconnect() {
        shouldReconnect = false
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        channels.removeAll()
        presenceState.removeAll()
    }

    /// Token refreshed: re-join channels with the new token so RLS
    /// visibility never lapses mid-session.
    func updateAccessToken(_ token: String) {
        accessToken = token
        for topic in channels.keys {
            send(topic: topic, event: "access_token",
                 payload: .object(["access_token": .string(token)]))
        }
    }

    private func openSocket() {
        task?.cancel(with: .goingAway, reason: nil)
        let socket = URLSession.shared.webSocketTask(with: socketURL)
        task = socket
        socket.resume()
        receiveLoop(socket)
        startHeartbeat()
        for spec in channels.values { join(spec) }
    }

    private func startHeartbeat() {
        heartbeatTimer?.invalidate()
        let timer = Timer(timeInterval: 25, repeats: true) {
            [weak self] _ in
            self?.send(topic: "phoenix", event: "heartbeat",
                       payload: .object([:]))
        }
        RunLoop.main.add(timer, forMode: .common)
        heartbeatTimer = timer
    }

    // MARK: Channels

    func subscribe(name: String,
                   postgresChanges: [JSONValue] = [],
                   presenceKey: String? = nil,
                   broadcastSelf: Bool = false) {
        let topic = "realtime:\(name)"
        let spec = ChannelSpec(topic: topic,
                               postgresChanges: postgresChanges,
                               presenceKey: presenceKey,
                               broadcastSelf: broadcastSelf,
                               joinRef: nil)
        channels[topic] = spec
        if task != nil { join(spec) }
    }

    func unsubscribe(name: String) {
        let topic = "realtime:\(name)"
        send(topic: topic, event: "phx_leave",
             payload: .object([:]))
        channels[topic] = nil
        presenceState[topic] = nil
    }

    private func join(_ spec: ChannelSpec) {
        let ref = nextRef()
        channels[spec.topic]?.joinRef = ref
        send(topic: spec.topic, event: "phx_join",
             payload: PhoenixCodec.joinPayload(
                accessToken: accessToken,
                postgresChanges: spec.postgresChanges,
                presenceKey: spec.presenceKey,
                broadcastSelf: spec.broadcastSelf),
             ref: ref, joinRef: ref)
    }

    /// Track my presence on a channel (only when privacy allows).
    func trackPresence(name: String, userID: String,
                       payload: [String: JSONValue]) {
        var fields = payload
        fields["user_id"] = .string(userID)
        fields["online_at"] = .string(CloudTime.string(Date()))
        send(topic: "realtime:\(name)", event: "presence",
             payload: .object([
                "type": .string("presence"),
                "event": .string("track"),
                "payload": .object(fields),
             ]))
    }

    func broadcast(name: String, event: String,
                   payload: JSONValue) {
        send(topic: "realtime:\(name)", event: "broadcast",
             payload: .object([
                "type": .string("broadcast"),
                "event": .string(event),
                "payload": payload,
             ]))
    }

    // MARK: Wire

    private func nextRef() -> String {
        refCounter += 1
        return "\(refCounter)"
    }

    private func send(topic: String, event: String,
                      payload: JSONValue, ref: String? = nil,
                      joinRef: String? = nil) {
        guard let task else { return }
        let text = PhoenixCodec.encode(
            topic: topic, event: event, payload: payload,
            ref: ref ?? nextRef(),
            joinRef: joinRef ?? channels[topic]?.joinRef)
        task.send(.string(text)) { _ in }
    }

    private func receiveLoop(_ socket: URLSessionWebSocketTask) {
        socket.receive { [weak self] result in
            guard let self, self.task === socket else { return }
            switch result {
            case .success(let message):
                if case .string(let text) = message {
                    self.handle(text)
                }
                self.reconnectAttempts = 0
                self.receiveLoop(socket)
            case .failure:
                self.onEvent?(.disconnected)
                self.scheduleReconnect()
            }
        }
    }

    private func scheduleReconnect() {
        guard shouldReconnect else { return }
        reconnectAttempts += 1
        // Bounded backoff: 1, 2, 4, ... capped at 30 s. REST
        // refetch on foreground covers the gap; realtime is an
        // accelerator, never the only path to correctness.
        let delay = min(30.0, pow(2.0, Double(reconnectAttempts - 1)))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            [weak self] in
            guard let self, self.shouldReconnect else { return }
            self.openSocket()
        }
    }

    private func handle(_ text: String) {
        guard let frame = PhoenixCodec.decode(text) else { return }
        let channel = frame.topic.hasPrefix("realtime:")
            ? String(frame.topic.dropFirst("realtime:".count))
            : frame.topic
        switch frame.event {
        case "phx_reply":
            let status = frame.payload["status"]?.stringValue
            if status == "ok", frame.topic != "phoenix" {
                onEvent?(.joined(channel: channel))
            } else if status == "error" {
                onEvent?(.joinFailed(
                    channel: channel,
                    reason: frame.payload["response"]?["reason"]?
                        .stringValue ?? "join refused"))
            }
        case "postgres_changes":
            let data = frame.payload["data"] ?? frame.payload
            let table = data["table"]?.stringValue ?? ""
            let type = data["type"]?.stringValue ?? "*"
            onEvent?(.postgresChange(table: table, eventType: type))
        case "presence_state":
            let ids = Set(PhoenixCodec.presenceUserIDs(
                state: frame.payload))
            presenceState[frame.topic] = ids
            onEvent?(.presenceSync(channel: channel,
                                   userIDs: Array(ids).sorted()))
        case "presence_diff":
            var ids = presenceState[frame.topic] ?? []
            let joins = PhoenixCodec.presenceUserIDs(
                state: frame.payload["joins"] ?? .object([:]))
            let leaves = PhoenixCodec.presenceUserIDs(
                state: frame.payload["leaves"] ?? .object([:]))
            ids.formUnion(joins)
            ids.subtract(leaves)
            presenceState[frame.topic] = ids
            onEvent?(.presenceSync(channel: channel,
                                   userIDs: Array(ids).sorted()))
        case "broadcast":
            let event = frame.payload["event"]?.stringValue ?? ""
            onEvent?(.broadcast(
                channel: channel, event: event,
                payload: frame.payload["payload"] ?? .object([:])))
        default:
            break
        }
    }
}
