import CoreImage
import CoreImage.CIFilterBuiltins
import InfoKit
import SwiftUI

struct WiFiView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.scenePhase) private var scenePhase
  @State private var isRevealed = false

  var body: some View {
    LoadableList(source: model.profile, fallbackPath: "STUPROFILE.php?P3PROG=STU_STUPROFILE") { profile in
      let wifi = profile.wifi
      if wifi.name.isEmpty && wifi.passphrase.isEmpty {
        ContentUnavailableView(
          "No Wi-Fi on File",
          systemImage: "wifi.slash",
          description: Text("In-room Wi-Fi credentials are not listed on your INFO profile.")
        )
        .listRowBackground(Color.clear)
      } else {
        Section {
          if !wifi.name.isEmpty {
            LabeledContent("Network") {
              Text(wifi.name)
                .font(.body.monospaced())
                .textSelection(.enabled)
            }
            CopyButton(value: wifi.name, label: "Copy Network Name")
          }
        } header: {
          Text("Network")
        }

        if !wifi.passphrase.isEmpty {
          Section {
            Button {
              withAnimation(.easeInOut(duration: 0.2)) { isRevealed.toggle() }
            } label: {
              HStack {
                VStack(alignment: .leading, spacing: 4) {
                  Text("Passphrase")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                  SecretText(value: wifi.passphrase, font: .title3.monospaced(), isRevealed: $isRevealed)
                }
                Spacer()
                Image(systemName: isRevealed ? "eye.slash" : "eye")
                  .foregroundStyle(Color.brand)
                  .accessibilityHidden(true)
              }
              .padding(.vertical, 4)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isRevealed ? "Passphrase: \(wifi.passphrase)" : "Show passphrase")
            .accessibilityHint(isRevealed ? "Hides the passphrase and QR code" : "Also shows a QR code to join with")

            CopyButton(value: wifi.passphrase, label: "Copy Passphrase")
          } header: {
            Text("Passphrase")
          } footer: {
            Text("Hides automatically when you leave this screen.")
          }
        }

        if isRevealed && !wifi.name.isEmpty && !wifi.passphrase.isEmpty {
          Section {
            if let qrImage = WiFiQRCode.image(ssid: wifi.name, passphrase: wifi.passphrase) {
              VStack(spacing: 12) {
                Image(uiImage: qrImage)
                  .interpolation(.none)
                  .resizable()
                  .scaledToFit()
                  .frame(maxWidth: 220, maxHeight: 220)
                  .padding(16)
                  .background(.white, in: RoundedRectangle(cornerRadius: 12))
                  .privacySensitive()
                  .accessibilityLabel("Wi-Fi QR code for \(wifi.name)")

                Text("Scan with another device's camera to join \(wifi.name).")
                  .font(.footnote)
                  .foregroundStyle(.secondary)
                  .multilineTextAlignment(.center)
              }
              .frame(maxWidth: .infinity)
              .padding(.vertical, 8)
            }
          } header: {
            Text("Join Another Device")
          }
        }
      }
    }
    .navigationTitle("Wi-Fi")
    .navigationBarTitleDisplayMode(.inline)
    .onChange(of: scenePhase) {
      if scenePhase != .active { isRevealed = false }
    }
    .onDisappear { isRevealed = false }
  }
}

enum WiFiQRCode {
  private static let context = CIContext()

  static func payload(ssid: String, passphrase: String) -> String {
    "WIFI:T:WPA;S:\(escape(ssid));P:\(escape(passphrase));;"
  }

  static func escape(_ value: String) -> String {
    var result = ""
    result.reserveCapacity(value.count)
    for character in value {
      switch character {
      case "\\", ";", ",", ":", "\"":
        result.append("\\")
        result.append(character)
      default:
        result.append(character)
      }
    }
    return result
  }

  static func image(ssid: String, passphrase: String) -> UIImage? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(payload(ssid: ssid, passphrase: passphrase).utf8)
    filter.correctionLevel = "M"
    guard let output = filter.outputImage else { return nil }
    let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
    guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
    return UIImage(cgImage: cgImage)
  }
}
