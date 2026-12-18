import SwiftUI
import UIKit

/// Settings (UI draft 2.17), complete and real: appearance with the
/// device-override rule, Potato Mode (device-only), accessibility
/// status + account switches, study configuration, backup/restore
/// points, account entry (Phase 7: sync status, social privacy,
/// account deletion), about/licenses.
struct SettingsView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var deviceSettings: DeviceLocalSettings
    @EnvironmentObject private var learning: LearningStore
    @EnvironmentObject private var productivity: ProductivityStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var osReduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        LearningScreen("Settings") {
            SectionHead(title: "Appearance")
            DraftRow(
                title: "Showing: \(colorScheme == .dark ? "Dark" : "Light")"
                    + " (this device)",
                detail: "Device override wins; imports and sync never "
                    + "change it",
                systemImage: "circle.lefthalf.filled")
            Picker("Account theme", selection: binding(
                get: { productivity.settings.theme },
                set: { value in
                    Task {
                        await productivity.updateSettings {
                            $0.theme = value
                        }
                    }
                })) {
                Text("Light").tag("light")
                Text("Dark").tag("dark")
                Text("System").tag("system")
            }
            .frame(minHeight: 44)
            Picker("This device", selection: $deviceSettings.themeOverride) {
                Text("Use account theme")
                    .tag(DeviceLocalSettings.ThemeOverride.account)
                Text("Light").tag(DeviceLocalSettings.ThemeOverride.light)
                Text("Dark").tag(DeviceLocalSettings.ThemeOverride.dark)
            }
            .frame(minHeight: 44)
            Text("This device overrides your account theme. Imports "
                 + "and sync never change it.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            Picker("Density", selection: binding(
                get: { productivity.settings.density },
                set: { value in
                    Task {
                        await productivity.updateSettings {
                            $0.density = value
                        }
                    }
                })) {
                Text("Compact").tag("compact")
                Text("Cozy").tag("cozy")
                Text("Spacious").tag("spacious")
            }
            .frame(minHeight: 44)

            SectionHead(title: "Potato Mode")
            Toggle(isOn: $deviceSettings.potatoMode) {
                VStack(alignment: .leading) {
                    Text("Potato Mode")
                    Text("Turns off animation and texture on this "
                         + "device. Never synced or backed up. "
                         + "This device only.")
                        .font(.footnote)
                        .foregroundStyle(K.mutedInk.color)
                }
            }
            .frame(minHeight: 56)
            .accessibilityIdentifier("settings.potato")

            SectionHead(title: "Accessibility")
            DraftRow(title: "Reduce Motion (iOS)",
                     detail: osReduceMotion ? "On" : "Off",
                     systemImage: "figure.walk.motion")
            DraftRow(title: "Increase Contrast (iOS)",
                     detail: contrast == .increased ? "On" : "Off",
                     systemImage: "circle.righthalf.filled")
            DraftRow(title: "Text size (iOS)",
                     detail: "\(dynamicTypeSize)",
                     systemImage: "textformat.size")
            SecondaryButton(title: "Open iOS Settings") {
                if let url = URL(
                    string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Toggle("Reduce motion in Knowly",
                   isOn: $deviceSettings.inAppReduceMotion)
                .frame(minHeight: 44)
            settingsToggle("High contrast palette",
                           \.highContrast)
            settingsToggle("Colorblind-safe palette",
                           \.colorblindPalette)
            settingsToggle("Focus indicators", \.focusIndicators)
            Stepper("Font scale: "
                    + "\(Int(productivity.settings.fontScale * 100))%",
                    value: binding(
                        get: { productivity.settings.fontScale },
                        set: { value in
                            Task {
                                await productivity.updateSettings {
                                    $0.fontScale = value
                                }
                            }
                        }), in: 0.8...1.6, step: 0.1)
                .frame(minHeight: 44)

            SectionHead(title: "Study configuration")
            Stepper("New cards per day: "
                    + "\(learning.srsConfig.dailyNewCardCap)",
                    value: Binding(
                        get: { learning.srsConfig.dailyNewCardCap },
                        set: { value in
                            Task {
                                await learning.setDailyNewCardCap(value)
                            }
                        }),
                    in: SrsEngine.dailyNewCardCapMin...SrsEngine.dailyNewCardCapMax)
                .frame(minHeight: 44)
            Text("Leech threshold: 3 lapses (read-only)")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            Stepper("Daily goal: \(productivity.settings.dailyGoal) "
                    + "questions",
                    value: Binding(
                        get: { productivity.settings.dailyGoal },
                        set: { value in
                            Task {
                                await productivity.setDailyGoal(value)
                            }
                        }), in: 1...500)
                .frame(minHeight: 44)
            settingsToggle("XP and levels", \.xpEnabled)
            settingsToggle("Achievement popups", \.achievementPopups)
            settingsToggle("Confirm before exiting a session",
                           \.confirmBeforeExit)
            settingsToggle("Show hints", \.showHints)
            settingsToggle("Show explanations", \.showExplanations)
            settingsToggle("Shuffle study order", \.shuffleStudy)
            settingsToggle("Auto-reveal answers", \.autoReveal)
            settingsToggle("Show progress bars", \.showProgressBars)
            Stepper("Timer multiplier: "
                    + String(format: "%.1f",
                             productivity.settings.timerMultiplier)
                    + "\u{00d7}",
                    value: binding(
                        get: { productivity.settings.timerMultiplier },
                        set: { value in
                            Task {
                                await productivity.updateSettings {
                                    $0.timerMultiplier = value
                                }
                            }
                        }), in: 0.5...3, step: 0.5)
                .frame(minHeight: 44)

            SectionHead(title: "Profile")
            TextField("Display name", text: binding(
                get: { productivity.settings.displayName },
                set: { value in
                    Task {
                        await productivity.updateSettings {
                            $0.displayName = value
                        }
                    }
                }))
                .frame(minHeight: 44)
            TextField("Grade level", text: binding(
                get: { productivity.settings.gradeLevel },
                set: { value in
                    Task {
                        await productivity.updateSettings {
                            $0.gradeLevel = value
                        }
                    }
                }))
                .frame(minHeight: 44)
            TextField("School", text: binding(
                get: { productivity.settings.school },
                set: { value in
                    Task {
                        await productivity.updateSettings {
                            $0.school = value
                        }
                    }
                }))
                .frame(minHeight: 44)

            SectionHead(title: "Backup and restore")
            NavigationLink { BackupSettingsView() } label: {
                DraftRow(title: "Backup and restore",
                         detail: "Export · import preview · recovery points",
                         systemImage: "externaldrive.badge.timemachine")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.backup")
            NavigationLink { RestorePointsView() } label: {
                DraftRow(title: "Restore points",
                         detail: "Snapshots of this library",
                         systemImage: "clock.arrow.circlepath")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.restorePoints")
            Text("Importing replaces your entire library on this "
                 + "device. There is no merge. Corrupt input never "
                 + "touches the library.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)

            SectionHead(title: "Create")
            NavigationLink { PromptForgeView() } label: {
                DraftRow(title: "Prompt Forge",
                         detail: "Deck · course · module prompts",
                         systemImage: "sparkles")
            }
            .buttonStyle(.plain)
            NavigationLink { PrintStudioView() } label: {
                DraftRow(title: "Print studio",
                         detail: "Flashcards · exam · cheat sheet · "
                             + "course · module",
                         systemImage: "printer")
            }
            .buttonStyle(.plain)
            NavigationLink { ProgressHomeView() } label: {
                DraftRow(title: "Progress",
                         detail: "XP · streaks · analytics",
                         systemImage: "chart.bar")
            }
            .buttonStyle(.plain)

            SectionHead(title: "Account")
            NavigationLink { AccountView() } label: {
                DraftRow(title: "Account",
                         detail: "Sign in · sync status · delete account",
                         systemImage: "person.circle")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.account")
            NavigationLink { SocialPrivacyView() } label: {
                DraftRow(title: "Social privacy",
                         detail: "Presence · typing · read receipts",
                         systemImage: "hand.raised")
            }
            .buttonStyle(.plain)
            Text("Everything except Account and Social works signed "
                 + "out. Potato Mode and the device theme override "
                 + "never sync or enter backups.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)

            SectionHead(title: "About")
            NavigationLink { PrivacyLicencesView() } label: {
                DraftRow(title: "Privacy & licences",
                         detail: "Local-first · MIT · font licences",
                         systemImage: "hand.raised")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.privacyLicences")
            NavigationLink { ReleaseReadinessView() } label: {
                DraftRow(title: "Release readiness",
                         detail: "CI-verified vs device-outstanding",
                         systemImage: "checkmark.seal")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.releaseReadiness")
            DraftRow(title: "Knowly",
                     detail: "Version "
                         + (Bundle.main.infoDictionary?[
                            "CFBundleShortVersionString"] as? String
                            ?? "1.0.0")
                         + " · MIT licence",
                     systemImage: "info.circle")
            Text("Fonts: Space Grotesk, DM Sans and JetBrains Mono, "
                 + "bundled under the SIL Open Font License 1.1; "
                 + "license texts ship in the app bundle "
                 + "(Resources/Fonts). No analytics, tracking, ads, "
                 + "subscriptions, or in-app AI service.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
        }
        .task {
            await productivity.loadIfNeeded()
            await learning.loadIfNeeded()
        }
    }

    private func binding<Value>(
        get: @escaping () -> Value,
        set: @escaping (Value) -> Void) -> Binding<Value> {
        Binding(get: get, set: set)
    }

    private func settingsToggle(
        _ title: String,
        _ keyPath: WritableKeyPath<SettingsModel, Bool>) -> some View {
        Toggle(title, isOn: Binding(
            get: { productivity.settings[keyPath: keyPath] },
            set: { value in
                Task {
                    await productivity.updateSettings {
                        $0[keyPath: keyPath] = value
                    }
                }
            }))
            .frame(minHeight: 44)
    }
}

// MARK: Restore points (web RestorePoint in localContent)

struct RestorePointModel: Identifiable, Equatable {
    var payload: JSONValue
    var id: String { payload["id"]?.stringValue ?? "" }
    var label: String { payload["label"]?.stringValue ?? "Restore point" }
    var createdAt: Double { payload["createdAt"]?.numberValue ?? 0 }
    var deckCount: Int { Int(payload["deckCount"]?.numberValue ?? 0) }
    var cardCount: Int { Int(payload["cardCount"]?.numberValue ?? 0) }
    var byteSize: Int {
        (try? payload["data"]?.serializedData().count) ?? 0
    }
}

struct RestorePointsView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var learning: LearningStore
    @EnvironmentObject private var courses: CourseStore
    @EnvironmentObject private var notebooks: NotebookStore
    @EnvironmentObject private var productivity: ProductivityStore
    @State private var points: [RestorePointModel] = []
    @State private var status: String?
    @State private var error: String?
    @State private var confirming: RestorePointModel?
    @State private var working = false

    var body: some View {
        LearningScreen("Restore points") {
            Text("A restore point is a snapshot of your library "
                 + "state. Restoring replaces your current library; "
                 + "a recovery backup of the current library is "
                 + "saved first.")
                .font(.subheadline).foregroundStyle(K.mutedInk.color)
            PrimaryButton(title: "Create restore point") {
                createPoint()
            }
            .disabled(working)
            .accessibilityIdentifier("restore.create")
            if points.isEmpty {
                EmptyStateView(
                    title: "No restore points yet",
                    message: "Create one before a big import or "
                        + "cleanup.")
            } else {
                ForEach(points) { point in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(point.label).font(.headline)
                            .foregroundStyle(K.ink.color)
                        MonoCount(
                            text: "\(DayKey.key(for: Date(timeIntervalSince1970: point.createdAt / 1000)))"
                                + " · \(point.deckCount) decks · "
                                + "\(point.cardCount) cards · "
                                + "\(point.byteSize / 1024) KB",
                            size: .footnote)
                        HStack(spacing: 16) {
                            Button("Restore") { confirming = point }
                                .frame(minHeight: 44)
                            Button("Delete", role: .destructive) {
                                deletePoint(point)
                            }
                            .frame(minHeight: 44)
                        }
                    }
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .contain)
                }
            }
            if working { ProgressView("Working…") }
            if let status {
                Text(status).font(.subheadline)
                    .foregroundStyle(K.ink.color)
            }
            if let error { ErrorBanner(message: error) }
        }
        .alert("Restore this point?",
               isPresented: Binding(
                   get: { confirming != nil },
                   set: { if !$0 { confirming = nil } })) {
            Button("Cancel", role: .cancel) { confirming = nil }
            Button("Replace my library", role: .destructive) {
                if let confirming { restore(confirming) }
                confirming = nil
            }
        } message: {
            Text("Restoring replaces your entire library on this "
                 + "device. There is no merge. A recovery backup of "
                 + "the current library is saved first.")
        }
        .task { await reload() }
    }

    private func reload() async {
        do {
            let local = try await environment.libraryStore
                .localContent()
            points = (local["restorePoints"]?.arrayValue ?? [])
                .map(RestorePointModel.init(payload:))
                .sorted { $0.createdAt > $1.createdAt }
        } catch {
            self.error = "Restore points couldn't be read."
        }
    }

    private func createPoint() {
        working = true
        error = nil
        Task { @MainActor in
            defer { working = false }
            do {
                let snapshot = try await environment.libraryStore
                    .snapshot()
                var local = snapshot.localContent
                var existing = local["restorePoints"]?.arrayValue ?? []
                let decks = snapshot.state["decks"]?.arrayValue ?? []
                let stamp = ISO8601DateFormatter().string(from: Date())
                existing.append(.object([
                    "id": .string(UUID().uuidString),
                    "label": .string("Manual restore point \(stamp)"),
                    "createdAt": .number(LearningStore.nowMs),
                    "deckCount": .number(Double(decks.count)),
                    "cardCount": .number(Double(decks.reduce(0) {
                        $0 + ($1["questions"]?.arrayValue?.count ?? 0)
                    })),
                    "data": snapshot.state,
                ]))
                // Bounded retention, newest 10 (full state each).
                local.set("restorePoints",
                          .array(Array(existing.suffix(10))))
                try await environment.libraryStore
                    .saveLocalContent(local)
                status = "Restore point created."
                await reload()
            } catch {
                self.error = "The restore point couldn't be created. "
                    + "Nothing was changed."
            }
        }
    }

    private func deletePoint(_ point: RestorePointModel) {
        Task { @MainActor in
            do {
                var local = try await environment.libraryStore
                    .localContent()
                let remaining = (local["restorePoints"]?.arrayValue
                                 ?? [])
                    .filter { $0["id"]?.stringValue != point.id }
                local.set("restorePoints", .array(remaining))
                try await environment.libraryStore
                    .saveLocalContent(local)
                await reload()
            } catch {
                self.error = "That restore point couldn't be deleted."
            }
        }
    }

    private func restore(_ point: RestorePointModel) {
        working = true
        error = nil
        Task { @MainActor in
            defer { working = false }
            do {
                guard let state = point.payload["data"] else {
                    error = "That restore point has no library data."
                    return
                }
                let snapshot = try await environment.libraryStore
                    .snapshot()
                let data = try BackupV2.encode(
                    state: state, notes: snapshot.notes,
                    localContent: snapshot.localContent,
                    avatar: snapshot.avatar,
                    wallpaper: snapshot.wallpaper,
                    appVersion: environment.backupService.appVersion)
                _ = try await environment.backupService.apply(
                    data: data)
                // Reload every store from the replaced library.
                await learning.load()
                await courses.load()
                await notebooks.load()
                await productivity.load()
                status = "Restored “\(point.label)”. A recovery "
                    + "backup of the previous library was saved."
                await reload()
            } catch {
                self.error = "The restore failed. Your library is "
                    + "unchanged; a recovery backup may be in "
                    + "Settings > Backup and restore."
            }
        }
    }
}
