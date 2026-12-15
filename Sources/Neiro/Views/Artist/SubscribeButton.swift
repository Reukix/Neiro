import SwiftUI
import YTMKit

/// Subscribes the account to an artist's channel, or unsubscribes it: the button changes at once,
/// and changes back if YouTube says no. Hidden while signed out.
struct SubscribeButton: View {
    let channelID: String
    @State private var isSubscribed: Bool
    @Environment(Account.self) private var account

    init(channelID: String, isSubscribed: Bool) {
        self.channelID = channelID
        _isSubscribed = State(initialValue: isSubscribed)
    }

    var body: some View {
        if account.isSignedIn {
            Button(action: toggle) {
                if isSubscribed {
                    Label("Subscribed", systemImage: "checkmark")
                } else {
                    Text("Subscribe")
                }
            }
        }
    }

    private func toggle() {
        let subscribe = !isSubscribed
        isSubscribed = subscribe
        Task {
            do {
                try await ytm.subscribe(channelID, subscribe)
            } catch {
                isSubscribed = !subscribe
                devLog("\(subscribe ? "subscribe" : "unsubscribe") \(channelID) failed: \(error.localizedDescription)")
                account.problem = error.localizedDescription
            }
        }
    }
}
