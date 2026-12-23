import InfoKit
import SwiftUI

struct PostOfficeView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(Navigator.self) private var navigator
  @Environment(AppLock.self) private var lock
  @State private var isRevealed = false

  var body: some View {
    LoadableList(source: model.postOffice, fallbackPath: "USPSBOX.php?P3PROG=USPSBOX") { box in
      if box.number.isEmpty && box.combination.isEmpty && box.steps.isEmpty {
        ContentUnavailableView(
          "No Post Office Box",
          systemImage: "mail.stack",
          description: Text("No campus box assignment is listed on INFO.")
        )
        .listRowBackground(Color.clear)
      } else {
        boxSection(box)
        if !box.combination.isEmpty {
          combinationSection(box)
        }
        let extraSteps = remainingSteps(for: box)
        if !extraSteps.isEmpty {
          Section("Instructions") {
            ForEach(Array(extraSteps.enumerated()), id: \.offset) { _, step in
              Text(step)
                .font(.subheadline)
            }
          }
        }
      }
    }
    .navigationTitle("PO box")
    .navigationBarTitleDisplayMode(.inline)
    .onChange(of: scenePhase) {
      if scenePhase != .active { isRevealed = false }
    }
    .onDisappear { isRevealed = false }
    .task(id: [navigator.revealsCombination, lock.isLocked, scenePhase == .active]) {
      guard navigator.revealsCombination, !lock.isLocked, scenePhase == .active else { return }
      navigator.revealsCombination = false
      // The app lock already asked.
      let ok = if lock.isEnabled { true } else { await lock.confirm("Show your PO box combination") }
      if ok { withAnimation { isRevealed = true } }
    }
  }

  @ViewBuilder
  private func boxSection(_ box: PostOfficeBox) -> some View {
    if !box.number.isEmpty {
      Section {
        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text("OBU Box")
              .font(.footnote)
              .foregroundStyle(.secondary)
            Text(box.number)
              .font(.largeTitle.bold().monospacedDigit())
              .accessibilityLabel("OBU Box \(box.number)")
          }
          Spacer()
          Group {
            if typeSize.isAccessibilitySize { CopyButton(value: box.number).labelStyle(.iconOnly) } else { CopyButton(value: box.number) }
          }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.vertical, 4)
      }
    }
  }

  @ViewBuilder
  private func combinationSection(_ box: PostOfficeBox) -> some View {
    let comboString = box.combination.joined(separator: "-")
    Section {
      if isRevealed {
        VStack(alignment: .leading, spacing: 14) {
          ForEach(Array(box.combination.enumerated()), id: \.offset) { index, stop in
            let stepText = index < box.steps.count ? box.steps[index] : ""
            let turn = turnDirection(from: stepText)
            let detail = stepDetail(from: stepText, stop: stop)
            HStack(alignment: .center, spacing: 14) {
              Image(systemName: turn.symbol)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Color.brand)
                .frame(minWidth: 32)
                .accessibilityHidden(true)

              VStack(alignment: .leading, spacing: 2) {
                Text(turn.label)
                  .font(.subheadline.weight(.semibold))
                  .foregroundStyle(.secondary)
                if !detail.isEmpty {
                  Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
              }

              Spacer(minLength: 8)

              Text(stop)
                .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                .privacySensitive()
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Step \(index + 1): \(turn.label), stop at \(stop)\(detail.isEmpty ? "" : ". \(detail)")")

            if index < box.combination.count - 1 {
              Divider()
            }
          }
        }
        .padding(.vertical, 4)

        Button("Hide Combination", systemImage: "eye.slash") {
          withAnimation(.easeInOut(duration: 0.2)) { isRevealed = false }
        }

        CopyButton(value: comboString, label: "Copy Combination")
      } else {
        Button {
          withAnimation(.easeInOut(duration: 0.2)) { isRevealed = true }
        } label: {
          HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
              // Not SecretText: it hides the value when it leaves the screen, and revealing replaces this row.
              Text(String(repeating: "•", count: 8)).font(.title2.monospaced().weight(.semibold)).accessibilityHidden(true)
              Text("Tap to reveal dial turns")
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "eye")
              .foregroundStyle(Color.brand)
              .accessibilityHidden(true)
          }
          .padding(.vertical, 6)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show combination")
        .accessibilityHint("Shows the numbers and which way to turn")

        CopyButton(value: comboString, label: "Copy Combination")
      }
    } header: {
      Text("Combination")
    } footer: {
      Text("Hides automatically when you leave this screen.")
    }
  }

  private enum TurnDirection {
    case left, right, unknown
    var symbol: String {
      switch self {
      case .left: "arrow.counterclockwise"
      case .right: "arrow.clockwise"
      case .unknown: "dial.medium"
      }
    }
    var label: String {
      switch self {
      case .left: "Turn Left"
      case .right: "Turn Right"
      case .unknown: "Stop"
      }
    }
  }

  private func turnDirection(from step: String) -> TurnDirection {
    let lower = step.lowercased()
    if lower.contains("left") { return .left }
    if lower.contains("right") { return .right }
    return .unknown
  }

  private func stepDetail(from step: String, stop: String) -> String {
    guard !step.isEmpty else { return "" }
    let trimmed = step.replacing(/(?i)\s*(?:and\s+)?stop\s+at\s+\d+\.?\s*$/, with: "")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = trimmed.lowercased()
    if lower == "turn left" || lower == "turn right" { return "" }
    return trimmed
  }

  private func remainingSteps(for box: PostOfficeBox) -> [String] {
    guard !box.combination.isEmpty else { return box.steps }
    return Array(box.steps.dropFirst(min(box.combination.count, box.steps.count)))
  }
}
