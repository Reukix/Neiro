import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings › Advanced: the diagnostic report, to copy or look at before pasting it where you ask for help.
struct AdvancedPane: View {
    @Environment(Player.self) private var player
    @Environment(Account.self) private var account
    @AppStorage(DiagnosticReport.titlesKey) private var includesTitles = true
    @AppStorage("accent") private var accent = AccentChoice.gold
    @State private var logSize: (lines: Int, bytes: Int)?
    @State private var copied: CopiedReport?
    @State private var shownReport: ShownReport?

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    if let logSize {
                        let size = logSize.bytes.formatted(.byteCount(style: .file))
                        Text("\(logSize.lines.formatted()) events · \(size)")
                            .monospacedDigit()
                    }
                } label: {
                    Text("Diagnostic log")
                    Text("What Neiro did over the last 3 days: playback, sign-in, updates and errors. Kept on this Mac.")
                }
                Toggle(isOn: $includesTitles) {
                    Text("Include song titles")
                    Text("Titles and video IDs help trace a song that won’t play. Off: each is [song 1], [song 2]…")
                }
                LabeledContent {
                    HStack {
                        Button("Show Report…", action: showReport)
                        Button(action: copyReport) {
                            if copied == nil {
                                Text("Copy Diagnostics")
                            } else {
                                Label("Copied", systemImage: "checkmark")
                            }
                        }
                    }
                } label: {
                    if let copied {
                        let size = copied.bytes.formatted(.byteCount(style: .file))
                        Text("Copied \(size). Paste it into a GitHub issue or a reply to the developer.")
                    } else {
                        Text("A JSON report to paste where you ask for help.")
                    }
                }
            } header: {
                Text("Diagnostics")
            } footer: {
                Text("""
                Copy Diagnostics puts a JSON report on the clipboard: Neiro and macOS versions, Neiro’s settings, the \
                system settings that change how it looks, and the log’s last \(DiagnosticReport.tail) lines. Never in \
                it: your name, email, handles, account and channel IDs, cookies or sign-in tokens, what you searched \
                for, or your playlists’ names.
                """)
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task { logSize = await DiagnosticLog.shared.size() }
        .task(id: copied) {
            guard copied != nil, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            copied = nil
        }
        .sheet(item: $shownReport) { shown in
            DiagnosticReportSheet(report: shown, lines: logSize?.lines, save: saveReport)
        }
    }

    /// The report, built off the main actor from what only the main actor can read.
    private func report(wholeLog: Bool) async -> String {
        await DiagnosticReport.make(DiagnosticReport.facts(player: player, account: account), titles: includesTitles,
                                    wholeLog: wholeLog)
    }

    private func copyReport() {
        Task {
            let report = await report(wholeLog: false)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(report, forType: .string)
            copied = CopiedReport(bytes: report.utf8.count)
        }
    }

    private func showReport() {
        Task {
            let report = await report(wholeLog: false)
            let styled = await DiagnosticReport.styled(report, tint: accent.tint ?? .accentColor)
            shownReport = ShownReport(text: report, styled: styled)
        }
    }

    /// The report with the whole log, to attach to an issue.
    private func saveReport() async {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Neiro diagnostics \(Date.now.formatted(.iso8601.year().month().day())).json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let report = await report(wholeLog: true)
        do {
            try await DiagnosticReport.write(report, to: url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

/// A copy just made: its button says so for 2 s.
private struct CopiedReport: Equatable {
    let bytes: Int
    let at = Date.now
}
