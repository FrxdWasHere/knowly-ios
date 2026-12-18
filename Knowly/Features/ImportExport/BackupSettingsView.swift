import SwiftUI
import UniformTypeIdentifiers

/// Real backup-v2 import/export screen (Phase 2) — not demo data.
/// Bound Edition + homepage accents (dot-grid, coral/grape blocks,
/// sticker cards, mono counts, Knowly fonts); Potato/reduced-motion
/// freeze the texture via DotGridBackground.
struct BackupSettingsView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @State private var showingImporter = false
    @State private var pendingData: Data?
    @State private var preview: BackupV2.Preview?
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var exportURL: URL?
    @State private var recoveryFiles: [URL] = []
    @State private var isWorking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                AccentBlock(title: "Backup and restore",
                            detail: "backup-v2 · replaces library · no merge")
                if let loadError = environment.persistence.loadError {
                    ErrorBanner(message: loadError)
                }
                SectionHead(title: "Export")
                Text("One file with your whole library: decks, courses, modules, "
                     + "notebooks, restore points and print pages. Potato Mode is "
                     + "device-local and is never included.")
                    .font(.subheadline).foregroundStyle(K.mutedInk.color)
                PrimaryButton(title: "Export backup (backup-v2)") { exportBackup() }
                    .disabled(isWorking)
                if let exportURL {
                    ShareLink(item: exportURL) {
                        Label("Share exported backup", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .accessibilityIdentifier("backup.shareExport")
                }
                SectionHead(title: "Import")
                Text("You'll see a preview first. Importing replaces your entire "
                     + "library on this device; a recovery point of the current "
                     + "library is saved before anything changes. Corrupt files "
                     + "never touch your library.")
                    .font(.subheadline).foregroundStyle(K.mutedInk.color)
                SecondaryButton(title: "Import backup") { showingImporter = true }
                    .disabled(isWorking)
                    .accessibilityIdentifier("backup.import")
                if let preview {
                    StickerCard(title: preview.summaryLine,
                                detail: previewDetail(preview), grape: true)
                    ForEach(preview.warnings, id: \.self) { warning in
                        ErrorBanner(message: warning)
                    }
                    PrimaryButton(title: "Replace my library with this backup") {
                        applyPending()
                    }
                    .disabled(isWorking)
                    .accessibilityIdentifier("backup.confirmReplace")
                    SecondaryButton(title: "Cancel import") {
                        self.preview = nil
                        pendingData = nil
                    }
                }
                SectionHead(title: "Recovery points")
                if recoveryFiles.isEmpty {
                    EmptyStateView(title: "No recovery points yet",
                                   message: "One is saved automatically before every import.")
                } else {
                    ForEach(recoveryFiles, id: \.path) { url in
                        DraftRow(title: url.lastPathComponent,
                                 detail: "Pre-import library backup",
                                 systemImage: "clock.arrow.circlepath")
                    }
                }
                if isWorking { ProgressView("Working…") }
                if let statusMessage {
                    Text(statusMessage).font(.subheadline).foregroundStyle(K.ink.color)
                        .accessibilityIdentifier("backup.status")
                }
                if let errorMessage { ErrorBanner(message: errorMessage) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .font(DesignTokens.Typography.body())
        .background {
            ZStack {
                K.paper.color.ignoresSafeArea()
                DotGridBackground().ignoresSafeArea().opacity(0.5)
            }
        }
        .navigationTitle("Backup and restore")
        .toolbarBackground(K.paper.color, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .fileImporter(isPresented: $showingImporter,
                      allowedContentTypes: [.json, .data]) { result in
            handleImportSelection(result)
        }
        .onAppear { recoveryFiles = environment.backupService.recoveryPoints() }
    }

    private func previewDetail(_ preview: BackupV2.Preview) -> String {
        let owner = preview.owner.isEmpty ? "no owner name" : preview.owner
        return "\(owner) · Knowly \(preview.appVersion) · \(preview.createdAt) · "
            + "\(preview.counts.courses) courses · \(preview.counts.modules) modules · "
            + "\(preview.counts.notebookPages) notebook pages"
    }

    private func exportBackup() {
        isWorking = true
        errorMessage = nil
        Task { @MainActor in
            defer { isWorking = false }
            do {
                let data = try await environment.backupService.exportData()
                let stamp = ISO8601DateFormatter().string(from: Date())
                    .replacingOccurrences(of: ":", with: "-")
                exportURL = try environment.fileStorage.write(
                    data, area: .staging, name: "knowly-backup-\(stamp).json")
                statusMessage = "Backup ready to share."
            } catch {
                errorMessage = "The backup couldn't be created. Nothing was saved."
            }
        }
    }

    private func handleImportSelection(_ result: Result<URL, Error>) {
        errorMessage = nil
        statusMessage = nil
        do {
            let url = try result.get()
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            switch environment.backupService.preview(data: data) {
            case .success(let parsed):
                pendingData = data
                preview = parsed.preview
            case .failure(let message):
                preview = nil
                pendingData = nil
                errorMessage = message
            }
        } catch {
            errorMessage = "We can't read that file — is it the right backup file?"
        }
    }

    private func applyPending() {
        guard let pendingData else { return }
        isWorking = true
        errorMessage = nil
        Task { @MainActor in
            defer { isWorking = false }
            do {
                let outcome = try await environment.backupService.apply(data: pendingData)
                statusMessage = "Imported: \(outcome.preview.summaryLine) "
                    + "Recovery point saved."
                preview = nil
                self.pendingData = nil
                recoveryFiles = environment.backupService.recoveryPoints()
            } catch let error as KnowlyError {
                errorMessage = "\(error)"
            } catch {
                errorMessage = "The import failed. Your library is unchanged."
            }
        }
    }
}
