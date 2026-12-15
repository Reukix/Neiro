import SwiftUI

struct AccountPane: View {
    @Environment(Account.self) private var account
    @AppStorage("reportHistory") private var reportsHistory = true
    @AppStorage("restrictedMode") private var restrictedMode = false
    @State private var signingIn = false

    var body: some View {
        Form {
            if account.accounts.isEmpty {
                Section {
                    LabeledContent {
                        Button("Sign In…", action: signIn)
                    } label: {
                        Text("Not signed in")
                        Text("Your library, likes and mixes come with your Google account.")
                    }
                }
            } else {
                Section {
                    ForEach(account.accounts) { AccountRow(saved: $0) }
                    HStack {
                        Spacer()
                        Button("Add Account…", action: signIn)
                    }
                } header: {
                    Text("Accounts")
                } footer: {
                    Text("""
                        The account picture in the toolbar switches between them. Each account’s session stays \
                        locally on this Mac only. Downloads and settings are shared.
                        """)
                }
            }
            Section("History and content") {
                Toggle(isOn: $reportsHistory) {
                    Text("Add to YouTube history")
                    Text("Keeps Listen again and your recommendations in sync.")
                }
                Toggle(isOn: $restrictedMode) {
                    Text("Restricted Mode")
                    Text("Hides explicit songs everywhere.")
                }
                .task(id: restrictedMode) { await account.setRestrictedMode(restrictedMode) }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $signingIn) { SignInView(onSignedIn: finishSignIn) }
    }

    /// As the toolbar's Sign In and Add Account… do: Google's page in a sheet, then the session it hands back.
    private func signIn() {
        signingIn = true
    }

    private func finishSignIn(cookies: String) {
        Task { await account.signIn(cookies: cookies) }
    }
}
