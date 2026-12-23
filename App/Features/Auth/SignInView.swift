import InfoKit
import SwiftUI

struct SignInView: View {
  private enum Field { case username, password }

  @Environment(AppModel.self) private var model
  @State private var username = ""
  @State private var password = ""
  @State private var remember = true
  @FocusState private var focus: Field?

  private var canSubmit: Bool {
    !model.isSigningIn && !password.isEmpty && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    Form {
      Section {
        VStack(alignment: .leading, spacing: 6) {
          Text("Better INFO").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
          Text("Sign in with your INFO username and password.").foregroundStyle(.secondary)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 8, trailing: 16))
      }
      if let message = model.signInMessage {
        Section {
          Label { Text(message) } icon: { Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red) }
        }
      }
      Section {
        TextField("Username", text: $username)
          .textContentType(.username)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .submitLabel(.next)
          .focused($focus, equals: .username)
          .onSubmit { focus = .password }
        SecureField("Password", text: $password)
          .textContentType(.password)
          .submitLabel(.go)
          .focused($focus, equals: .password)
          .onSubmit(submit)
      }
      Section {
        Toggle("Keep me signed in", isOn: $remember).disabled(model.isSigningIn)
      } footer: {
        Text("Your password is saved in this iPhone's Keychain.").opacity(remember ? 1 : 0).accessibilityHidden(!remember)
      }
      Section {
        Button(action: submit) {
          HStack(spacing: 8) {
            if model.isSigningIn { ProgressView().controlSize(.small) }
            Text(model.isSigningIn ? "Signing In" : "Sign In")
          }
          .frame(maxWidth: .infinity)
        }
        .buttonStyle(.brandProminent)
        .controlSize(.large)
        .disabled(!canSubmit)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
      } footer: {
        VStack(alignment: .leading, spacing: 12) {
          if let reset = URL(string: "https://info.obu.edu/info/p3/P3PassReset.php") {
            Link("Forgot password?", destination: reset).font(.subheadline)
          }
          Text("This is an unofficial app made by a student. Your password goes only to info.obu.edu.")
        }
        .padding(.top, 12)
      }
    }
    .scrollDismissesKeyboard(.interactively)
    .onAppear {
      if username.isEmpty { username = model.username }
      focus = username.isEmpty ? .username : .password
    }
    .onChange(of: model.signInMessage) { _, message in
      guard let message else { return }
      AccessibilityNotification.Announcement(message).post()
    }
  }

  private func submit() {
    guard canSubmit else {
      if password.isEmpty, !username.isEmpty { focus = .password } else if username.isEmpty { focus = .username }
      return
    }
    focus = nil
    Task {
      await model.signIn(username: username, password: password, remember: remember)
      if model.signInMessage != nil { focus = .password }
    }
  }
}
