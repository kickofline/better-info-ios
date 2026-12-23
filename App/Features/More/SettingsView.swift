import InfoKit
import LocalAuthentication
import SwiftUI

struct SettingsView: View {
  @Environment(AppModel.self) private var model
  @Environment(AppLock.self) private var lock
  @State private var staysSignedIn = false
  @State private var canLock = true
  @State private var isConfirmingSignOut = false

  var body: some View {
    Form {
      Section {
        LabeledContent("Signed in as", value: model.username)
        Toggle("Keep me signed in", isOn: Binding { staysSignedIn } set: {
          model.setRemembersSignIn($0)
          staysSignedIn = model.remembersSignIn
        })
      } header: { Text("Account") } footer: {
        Text(staysSignedIn
          ? "Your password is saved in this phone's Keychain. Turn this off to remove it. You'll then sign in each time you open the app."
          : "Your password isn't saved. You'll sign in each time you open the app.")
      }
      Section {
        Toggle("Require Face ID", isOn: Binding { lock.isEnabled } set: { on in Task { await lock.setEnabled(on) } })
          .disabled(!canLock && !lock.isEnabled)
      } footer: {
        Text(canLock ? "Asks for Face ID or your passcode when you open the app." : "Set a passcode in iPhone Settings to use this.")
      }
      Section {
        Button("Sign Out", role: .destructive) { isConfirmingSignOut = true }
          .confirmationDialog("Sign out of INFO?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await model.signOut() } }
          } message: { Text("Your saved password and the saved copies of your INFO pages will be removed from this phone.") }
      }
      Section {
        LabeledContent("Version", value: version)
        if let source = URL(string: "https://github.com/kickofline/better-info-ios") { Link("Better INFO on GitHub", destination: source) }
      } header: { Text("About") } footer: {
        Text("Better INFO is an unofficial student project. Ouachita Baptist University doesn't make, endorse or support it.")
      }
    }
    .navigationTitle("Settings")
    .navigationBarTitleDisplayMode(.inline)
    .onAppear {
      staysSignedIn = model.remembersSignIn
      canLock = LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }
  }

  private var version: String {
    let info = Bundle.main.infoDictionary
    return "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
  }
}
