import SwiftUI

// Live multiplayer review (draft 2.16): lobby with participants,
// question components with a slim participant progress rail,
// summary at the end. Host advances; answers post score/correct
// count (10 + speed bonus). Live rooms award no XP (Fred's rule).
// State refreshes by realtime invalidation + a slow poll fallback.

struct LiveRoomView: View {
    @State var room: LiveRoom
    @EnvironmentObject private var cloud: CloudStore
    @State private var players: [LiveRoomPlayer] = []
    @State private var questions: [JSONValue] = []
    @State private var answeredIndex = -1
    @State private var questionStartedAt = Date()
    @State private var message: String?

    private var me: String { cloud.currentUser?.id ?? "demo-me" }
    private var isHost: Bool { room.hostID == me }
    private var myPlayer: LiveRoomPlayer? {
        players.first { $0.userID == me }
    }

    var body: some View {
        LearningScreen(room.deckTitle) {
            MonoCount(text: room.code, size: .largeTitle)
                .accessibilityIdentifier("social.liveCode")
            if let message { ErrorBanner(message: message) }
            SectionHead(title: "Players")
            ForEach(players.sorted { $0.score > $1.score }) { player in
                DraftRow(
                    title: player.displayName
                        + (player.userID == room.hostID
                           ? " · host" : ""),
                    detail: "\(player.score) pts · "
                        + "\(player.correctCount) correct"
                        + (player.leftAt != nil ? " · left" : ""),
                    systemImage: "person.circle")
            }
            switch room.status {
            case "lobby":
                Text("Waiting for the host to start. Share code "
                     + "\(room.code) so friends can join.")
                    .foregroundStyle(K.mutedInk.color)
                if isHost {
                    PrimaryButton(title: "Start game") {
                        Task { await start() }
                    }
                    .accessibilityIdentifier("social.liveStart")
                }
            case "active":
                activeQuestion
            default:
                SectionHead(title: "Final standings")
                if let winner = players.max(by: {
                    $0.score < $1.score
                }) {
                    Text("\(winner.displayName) wins with "
                         + "\(winner.score) points.")
                        .font(.headline)
                        .foregroundStyle(K.ink.color)
                }
                Text("Live rooms award no XP.")
                    .font(.footnote)
                    .foregroundStyle(K.mutedInk.color)
            }
            if cloud.isSignedIn, room.status != "finished" {
                Button(role: .destructive) {
                    Task { await leave() }
                } label: {
                    Text("Leave room").frame(minHeight: 44)
                }
            }
        }
        .task {
            await loadQuestions()
            await refresh()
            // Poll fallback + heartbeat while in the room.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                await refresh()
                await heartbeat()
            }
        }
        .refreshable { await refresh() }
    }

    @ViewBuilder
    private var activeQuestion: some View {
        let index = room.currentQuestionIndex
        if index < questions.count {
            let question = questions[index]
            MonoCount(
                text: "Question \(index + 1) of \(questions.count)",
                size: .footnote)
            Text(question["question"]?.stringValue ?? "")
                .font(.headline).foregroundStyle(K.ink.color)
                .accessibilityAddTraits(.isHeader)
            if answeredIndex == index {
                Text("Answer locked in. Waiting for the host "
                     + "to advance…")
                    .foregroundStyle(K.mutedInk.color)
            } else {
                ForEach(options(question), id: \.self) { option in
                    SecondaryButton(title: option) {
                        Task {
                            await answer(
                                option, question: question,
                                index: index)
                        }
                    }
                }
            }
            if isHost {
                PrimaryButton(
                    title: index + 1 >= questions.count
                        ? "Finish game" : "Next question") {
                    Task { await advance() }
                }
            }
        } else {
            Text("No more questions.")
                .foregroundStyle(K.mutedInk.color)
            if isHost {
                PrimaryButton(title: "Finish game") {
                    Task { await finish() }
                }
            }
        }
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

    private func refresh() async {
        guard cloud.isSignedIn, let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        if let updated = try? await social.liveRoom(
            id: room.id, token: token) {
            if updated.currentQuestionIndex
                != room.currentQuestionIndex {
                questionStartedAt = Date()
            }
            room = updated
        }
        players = (try? await social.liveRoomPlayers(
            roomID: room.id, token: token)) ?? players
    }

    private func loadQuestions() async {
        guard cloud.isSignedIn, let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            questions = [.object([
                "question": .string("Demo question?"),
                "answer": .string("Yes"),
                "options": .array([.string("Yes"),
                                   .string("No")]),
            ])]
            return
        }
        let shared = try? await social.readSharedResource(
            identifier: room.deckSnapshotID, token: token)
        var all = shared?.payload["questions"]?.arrayValue ?? []
        let seed = room.seed
        all.sort { lhs, rhs in
            let leftKey = SyncCodec.sha256Hex(Data(
                (seed + (lhs["id"]?.stringValue ?? "")).utf8))
            let rightKey = SyncCodec.sha256Hex(Data(
                (seed + (rhs["id"]?.stringValue ?? "")).utf8))
            return leftKey < rightKey
        }
        questions = Array(all.prefix(max(1, room.questionCount)))
        if questions.isEmpty {
            message = "The shared deck snapshot is unavailable."
        }
    }

    private func start() async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        try? await social.updateLiveRoom(
            id: room.id,
            patch: ["status": .string("active"),
                    "current_question_index": .number(0)],
            token: token)
        questionStartedAt = Date()
        await refresh()
    }

    private func answer(_ option: String, question: JSONValue,
                        index: Int) async {
        answeredIndex = index
        guard let social = cloud.social, let player = myPlayer,
              let (_, token) = try? await cloud.token() else {
            return
        }
        let correct = option == question["answer"]?.stringValue
        try? await social.submitRoomAnswer(
            player: player, questionIndex: index, correct: correct,
            timeMs: Int(Date().timeIntervalSince(questionStartedAt)
                        * 1000),
            questionTimeLimitMs: 30_000, token: token)
        await refresh()
    }

    private func advance() async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        let next = room.currentQuestionIndex + 1
        if next >= questions.count {
            await finish()
            return
        }
        try? await social.updateLiveRoom(
            id: room.id,
            patch: ["current_question_index": .number(Double(next))],
            token: token)
        questionStartedAt = Date()
        await refresh()
    }

    private func finish() async {
        guard let social = cloud.social,
              let (_, token) = try? await cloud.token() else {
            return
        }
        try? await social.updateLiveRoom(
            id: room.id,
            patch: ["status": .string("finished"),
                    "finished_at": .string(
                        CloudTime.string(Date()))],
            token: token)
        await refresh()
    }

    private func heartbeat() async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.heartbeatLiveRoom(
            roomID: room.id, me: user.id, token: token)
    }

    private func leave() async {
        guard let social = cloud.social,
              let (user, token) = try? await cloud.token() else {
            return
        }
        try? await social.leaveLiveRoom(
            roomID: room.id, me: user.id, token: token)
        message = "Left the room."
        await refresh()
    }
}
