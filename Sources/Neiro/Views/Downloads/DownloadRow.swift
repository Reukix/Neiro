import AppKit
import SwiftUI

/// A download: cover, title, what it is ("Album · Marsh · 11 songs"), and its size once it's here,
/// or how far along it is. Clicking plays it; right-click removes it or shows its files.
struct DownloadRow: View {
    let item: DownloadItem
    @Environment(Downloads.self) private var downloads
    @Environment(Player.self) private var player

    var body: some View {
        Button(action: play) {
            HStack(spacing: 12) {
                ArtworkView(url: item.artworkURL)
                    .frame(width: 38, height: 38)
                    .clipShape(.rect(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).fontWeight(.medium)
                    Text(item.summary).font(.callout).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                // How far along while it downloads; its size once it's here.
                HStack(spacing: 8) {
                    let size = downloads.size(of: item)
                    if let share = downloads.progress(of: item) {
                        ProgressView(value: share)
                            .controlSize(.small)
                            .frame(width: 120)
                        Text(share, format: .percent.precision(.fractionLength(0)))
                    } else if size > 0 {
                        Text(size, format: .byteCount(style: .file))
                    } else {
                        Text("Waiting")   // left from a download that went offline; it carries on at launch
                    }
                }
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            .frame(height: 50)
            .contentShape(.rect)
            .modifier(RowHighlight(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Remove Download", systemImage: "trash", action: remove)
            Button("Show in Finder", systemImage: "folder", action: showInFinder)
        }
    }

    private func play() {
        player.play(downloads.queueItems(item), from: item.title, recording: item.card)
    }

    private func remove() { downloads.remove(item) }

    private func showInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting(downloads.files(item))
    }
}
