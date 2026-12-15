import AppKit
import SwiftUI

/// The report Show Report… shows: as copied, and styled.
struct ShownReport: Identifiable {
    let id = UUID()
    let text: String
    let styled: AttributedString
}

/// The report exactly as Copy puts it on the clipboard, what was left out of it tinted.
struct DiagnosticReportSheet: View {
    let report: ShownReport
    let lines: Int?
    let save: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Diagnostic report")
                    .font(.headline)
                Text("Exactly what Copy puts on the clipboard. Tinted values are left out of it.")
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                Text(report.styled)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(.quinary, in: .rect(cornerRadius: 8))
            HStack {
                Button("Save…", action: saveReport)
                if let lines {
                    Text("Save… keeps all \(lines.formatted()) lines, to attach to an issue.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(action: copy) {
                    if copied { Label("Copied", systemImage: "checkmark") } else { Text("Copy") }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560, height: 520)
        .task(id: copied) {
            guard copied, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            copied = false
        }
    }

    private func saveReport() { Task { await save() } }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report.text, forType: .string)
        copied = true
    }
}
