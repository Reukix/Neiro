import SwiftUI

/// A menu-like row's words: its name on the left, its value or shortcut on the right.
struct MenuRowLabel<Detail: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let detail: Detail

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            HStack(spacing: 4) { detail }
                .foregroundStyle(.secondary)
        }
    }
}
