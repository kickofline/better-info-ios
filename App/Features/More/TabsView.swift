import SwiftUI

/// Picks the tabs between Today and More.
struct TabsView: View {
  @Environment(Navigator.self) private var navigator

  var body: some View {
    let chosen = navigator.chosen, isFull = chosen.count >= AppTab.room
    List {
      Section {
        fixed(.today)
        ForEach(chosen, id: \.self) { tab in
          HStack(spacing: 14) {
            Button("Remove \(tab.title)", systemImage: "minus.circle.fill") { withAnimation { navigator.pick(chosen.filter { $0 != tab }) } }
              .labelStyle(.iconOnly).font(.title3).foregroundStyle(.red).buttonStyle(.borderless)
            Label(tab.title, systemImage: tab.icon)
          }
          .deleteDisabled(true)
        }
        .onMove { from, to in var tabs = chosen; tabs.move(fromOffsets: from, toOffset: to); navigator.pick(tabs) }
        fixed(.more)
      } header: { Text("In the tab bar") } footer: { Text("Today and More always stay.") }
      Section {
        ForEach(AppTab.choices.filter { !chosen.contains($0) }, id: \.self) { tab in
          HStack {
            Label(tab.title, systemImage: tab.icon)
            Spacer()
            Button("Add \(tab.title)", systemImage: "plus.circle.fill") { withAnimation { navigator.pick(chosen + [tab]) } }
              .labelStyle(.iconOnly).font(.title3).buttonStyle(.borderless).disabled(isFull)
          }
        }
      } header: { Text("Other screens") } footer: { Text(isFull ? "Remove a tab to add another. Everything stays available under More." : "Everything stays available under More.") }
      if navigator.picked != nil {
        Section { Button("Use the Usual Tabs") { withAnimation { navigator.pick(nil) } } }
      }
    }
    .environment(\.editMode, .constant(.active))
    .navigationTitle("Tab bar")
    .navigationBarTitleDisplayMode(.inline)
  }

  private func fixed(_ tab: AppTab) -> some View {
    Label(tab.title, systemImage: tab.icon).foregroundStyle(.secondary).deleteDisabled(true).moveDisabled(true)
  }
}
