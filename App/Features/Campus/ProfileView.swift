import InfoKit
import SwiftUI

struct ProfileView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    LoadableList(source: model.profile, fallbackPath: "STUPROFILE.php?P3PROG=STU_STUPROFILE") { profile in
      let hasStudent = !profile.fullName.isEmpty || !profile.preferredName.isEmpty || !profile.email.isEmpty
        || !profile.campusPhone.isEmpty || !profile.obuBox.isEmpty || !profile.residence.isEmpty || !profile.mailingAddress.isEmpty

      if !hasStudent && profile.extra.isEmpty && profile.contacts.isEmpty {
        ContentUnavailableView(
          "No Profile Information",
          systemImage: "person.crop.circle",
          description: Text("No profile details are listed on INFO.")
        )
        .listRowBackground(Color.clear)
      } else {
        if hasStudent {
          Section("Student") {
            if !profile.fullName.isEmpty {
              LabeledContent("Name", value: profile.fullName)
            }
            if !profile.preferredName.isEmpty {
              LabeledContent("Preferred Name", value: profile.preferredName)
            }
            if !profile.email.isEmpty {
              emailRow(label: "Email", email: profile.email)
            }
            if !profile.campusPhone.isEmpty {
              phoneRow(label: "Campus Phone", phone: profile.campusPhone)
            }
            if !profile.obuBox.isEmpty {
              LabeledContent("OBU Box", value: profile.obuBox)
            }
            if !profile.residence.isEmpty {
              LabeledContent("Residence", value: profile.residence)
            }
            if !profile.mailingAddress.isEmpty {
              VStack(alignment: .leading, spacing: 4) {
                Text("Mailing Address")
                  .font(.footnote)
                  .foregroundStyle(.secondary)
                Text(profile.mailingAddress)
                  .textSelection(.enabled)
              }
              .padding(.vertical, 2)
            }
          }
        }

        if !profile.extra.isEmpty {
          Section("Additional Details") {
            ForEach(Array(profile.extra.enumerated()), id: \.offset) { _, field in
              LabeledContent(field.label, value: field.value)
            }
          }
        }

        ForEach(Array(profile.contacts.enumerated()), id: \.offset) { index, contact in
          Section(contact.role.isEmpty ? "Contact \(index + 1)" : contact.role) {
            if !contact.name.isEmpty {
              LabeledContent("Name", value: contact.name)
            }
            if !contact.relation.isEmpty {
              LabeledContent("Relation", value: contact.relation)
            }
            if !contact.phone.isEmpty {
              phoneRow(label: "Phone", phone: contact.phone)
            }
            if !contact.email.isEmpty {
              emailRow(label: "Email", email: contact.email)
            }
            if !contact.address.isEmpty {
              VStack(alignment: .leading, spacing: 4) {
                Text("Address")
                  .font(.footnote)
                  .foregroundStyle(.secondary)
                Text(contact.address)
                  .textSelection(.enabled)
              }
              .padding(.vertical, 2)
            }
            ForEach(Array(contact.extra.enumerated()), id: \.offset) { _, field in
              LabeledContent(field.label, value: field.value)
            }
          }
        }
      }
    }
    .navigationTitle("Profile")
    .navigationBarTitleDisplayMode(.inline)
  }

  @ViewBuilder
  private func emailRow(label: String, email: String) -> some View {
    if let url = mailURL(email) {
      Link(destination: url) {
        LabeledContent {
          Label(email, systemImage: "envelope")
            .labelStyle(.titleAndIcon)
            .foregroundStyle(Color.brand)
            .multilineTextAlignment(.trailing)
        } label: {
          Text(label)
            .foregroundStyle(.primary)
        }
      }
      .accessibilityLabel("\(label): \(email)")
      .accessibilityHint("Opens Mail")
    } else {
      LabeledContent(label, value: email)
    }
  }

  @ViewBuilder
  private func phoneRow(label: String, phone: String) -> some View {
    if let url = telURL(phone) {
      Link(destination: url) {
        LabeledContent {
          Label(phone, systemImage: "phone")
            .labelStyle(.titleAndIcon)
            .foregroundStyle(Color.brand)
        } label: {
          Text(label)
            .foregroundStyle(.primary)
        }
      }
      .accessibilityLabel("\(label): \(phone)")
      .accessibilityHint("Calls number")
    } else {
      LabeledContent(label, value: phone)
    }
  }

  private func mailURL(_ raw: String) -> URL? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed.contains("@") else { return nil }
    var components = URLComponents()
    components.scheme = "mailto"
    components.path = trimmed
    return components.url
  }

  private func telURL(_ raw: String) -> URL? {
    let allowed = raw.filter { $0.isNumber || $0 == "+" }
    guard !allowed.isEmpty else { return nil }
    return URL(string: "tel:\(allowed)")
  }
}
