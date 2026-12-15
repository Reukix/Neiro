import SwiftUI

/// The menu bar item itself: the listening mochi cat mark (with an optional update dot) and
/// `extras.menuBarText`, which only updates when the displayed line or title actually changes.
struct MenuBarLabel: View {
    let extras: SongExtras
    let updates: UpdateChecker

    var body: some View {
        Image(nsImage: updates.isUnseen ? AppMark.badged : AppMark.image)
        if let text = extras.menuBarText {
            Text(text)
        }
    }
}
