import AudioToolbox
import SwiftUI
import UIKit
import UserNotifications

/// Focus Timer (UI draft 2.18 + web focus.tsx pomodoro): focus /
/// short break / long break phases, rounds before long break,
/// end-date based so backgrounding never stretches a phase.
/// Web records no XP/history for focus sessions, so neither does
/// native (draft A42 resolved by web behaviour).
struct FocusTimerView: View {
    @EnvironmentObject private var learning: LearningStore
    @Environment(\.scenePhase) private var scenePhase

    enum Phase: String {
        case focus, short, long
        var label: String {
            switch self {
            case .focus: return "Focus"
            case .short: return "Short break"
            case .long: return "Long break"
            }
        }
    }

    @State private var focusMin = 25
    @State private var shortMin = 5
    @State private var longMin = 15
    @State private var roundsBeforeLong = 4
    @State private var soundOn = true
    @State private var keepScreenOn = false
    @State private var notify = false
    @State private var notifyDenied = false
    @State private var deckID: String?

    @State private var phase: Phase = .focus
    @State private var running = false
    @State private var endDate: Date?
    @State private var remainingAtPause: Int = 25 * 60
    @State private var completedRounds = 0
    @State private var focusSeconds = 0
    @State private var finishedMessage: String?

    private let ticker = Timer.publish(every: 1, on: .main,
                                       in: .common).autoconnect()

    private var phaseLength: Int {
        (phase == .focus ? focusMin
         : phase == .short ? shortMin : longMin) * 60
    }
    private var remaining: Int {
        if running, let endDate {
            return max(0, Int(endDate.timeIntervalSinceNow.rounded(.up)))
        }
        return remainingAtPause
    }
    private var clockText: String {
        String(format: "%02d:%02d", remaining / 60, remaining % 60)
    }

    var body: some View {
        LearningScreen("Focus timer") {
            Menu {
                Button("No deck") { deckID = nil }
                ForEach(learning.decks) { deck in
                    Button(deck.title) { deckID = deck.id }
                }
            } label: {
                DraftRow(
                    title: deckID.flatMap { learning.deck(id: $0)?.title }
                        .map { "Studying: \($0)" } ?? "Studying: choose a deck",
                    detail: "Optional",
                    systemImage: "rectangle.stack")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose a deck to study")

            MonoCount(text: phase.label.uppercased())
            Text(clockText)
                .font(DesignTokens.Typography.mono(64,
                                                   relativeTo: .largeTitle))
                .foregroundStyle(K.ink.color)
                .accessibilityLabel(
                    "\(remaining / 60) minutes \(remaining % 60) "
                    + "seconds remaining, \(phase.label)")
            ProgressRule(fraction: phaseLength > 0
                         ? 1 - Double(remaining) / Double(phaseLength)
                         : 0)
            Text("Round \(completedRounds + (phase == .focus ? 1 : 0))"
                 + " · \(focusSeconds / 60) min focused")
                .font(.subheadline).foregroundStyle(K.mutedInk.color)

            if let finishedMessage {
                ErrorBanner(message: finishedMessage)
            }
            if notifyDenied {
                ErrorBanner(message: "Notifications are off. The timer "
                            + "still works, but you won't get an alert "
                            + "at the end.")
            }

            PrimaryButton(title: running ? "Pause" : "Start") {
                running ? pause() : start()
            }
            .accessibilityIdentifier("focus.toggle")
            HStack(spacing: 12) {
                SecondaryButton(title: "Skip phase") { advance() }
                SecondaryButton(title: "Reset") { reset() }
            }

            SectionHead(title: "Lengths")
            Stepper("Focus: \(focusMin) min", value: $focusMin,
                    in: 1...180)
                .frame(minHeight: 44).disabled(running)
            Stepper("Short break: \(shortMin) min", value: $shortMin,
                    in: 1...60)
                .frame(minHeight: 44).disabled(running)
            Stepper("Long break: \(longMin) min", value: $longMin,
                    in: 1...90)
                .frame(minHeight: 44).disabled(running)
            Stepper("Rounds before long break: \(roundsBeforeLong)",
                    value: $roundsBeforeLong, in: 1...12)
                .frame(minHeight: 44).disabled(running)

            Toggle("Sound when a phase ends", isOn: $soundOn)
                .frame(minHeight: 44)
            Toggle("Keep screen on", isOn: $keepScreenOn)
                .frame(minHeight: 44)
                .onChange(of: keepScreenOn) { on in
                    UIApplication.shared.isIdleTimerDisabled = on
                }
            Toggle("Notify me when done", isOn: $notify)
                .frame(minHeight: 44)
                .onChange(of: notify) { on in
                    if on { requestNotifications() }
                }
            Text("Counts to an end date, so backgrounding does not "
                 + "stretch it.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
        }
        .onReceive(ticker) { _ in tick() }
        .onChange(of: focusMin) { _ in syncIdleRemaining() }
        .onChange(of: shortMin) { _ in syncIdleRemaining() }
        .onChange(of: longMin) { _ in syncIdleRemaining() }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .task { await learning.loadIfNeeded() }
    }

    private func syncIdleRemaining() {
        if !running { remainingAtPause = phaseLength }
    }

    private func start() {
        finishedMessage = nil
        endDate = Date().addingTimeInterval(
            TimeInterval(remainingAtPause))
        running = true
        scheduleNotification()
    }

    private func pause() {
        remainingAtPause = remaining
        running = false
        endDate = nil
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(
                withIdentifiers: ["knowly.focus"])
    }

    private func reset() {
        running = false
        endDate = nil
        phase = .focus
        remainingAtPause = focusMin * 60
        completedRounds = 0
        focusSeconds = 0
        finishedMessage = nil
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(
                withIdentifiers: ["knowly.focus"])
    }

    private func tick() {
        guard running else { return }
        if phase == .focus { focusSeconds += 1 }
        if remaining <= 0 {
            if soundOn {
                AudioServicesPlaySystemSound(1005)
            }
            finishedMessage = "Focus session complete · "
                + "\(phase.label) finished."
            advance()
        }
    }

    private func advance() {
        let wasRunning = running
        if phase == .focus {
            completedRounds += 1
            phase = completedRounds % roundsBeforeLong == 0
                ? .long : .short
        } else {
            phase = .focus
        }
        remainingAtPause = phaseLength
        if wasRunning {
            endDate = Date().addingTimeInterval(
                TimeInterval(remainingAtPause))
            scheduleNotification()
        } else {
            endDate = nil
        }
    }

    private func requestNotifications() {
        // Permission is asked only when the toggle is switched on
        // (UI draft 2.18), never at launch.
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound]) {
                granted, _ in
                DispatchQueue.main.async {
                    notifyDenied = !granted
                    if !granted { notify = false }
                }
            }
    }

    private func scheduleNotification() {
        guard notify, let endDate else { return }
        let content = UNMutableNotificationContent()
        content.title = "Knowly Focus"
        content.body = "\(phase.label) finished."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: max(1, endDate.timeIntervalSinceNow),
            repeats: false)
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "knowly.focus",
                                  content: content, trigger: trigger))
    }
}
