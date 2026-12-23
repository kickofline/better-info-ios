import InfoKit
import SwiftUI

struct AllPagesView: View {
  @Environment(AppModel.self) private var model
  @AppStorage("favoritePages") private var stored = ""
  @State private var query = ""

  private var favorites: [String] { stored.split(separator: "\n").map(String.init) }
  private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

  var body: some View {
    LoadableList(source: model.menu) { menu in
      let pages = menu.items.map(DirectoryPage.init)
      if trimmed.isEmpty {
        favoritesSection(pages)
        ForEach(groupNames(pages), id: \.self) { name in
          Section(name) { ForEach(pages.filter { $0.group == name }) { row($0) } }
        }
      } else {
        let hits = unique(pages.filter { $0.matches(trimmed) })
        if hits.isEmpty { ContentUnavailableView.search(text: trimmed).listRowBackground(Color.clear) }
        ForEach(hits) { row($0) }
      }
    }
    .navigationTitle("All INFO pages")
    .navigationBarTitleDisplayMode(.inline)
    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search INFO pages")
  }

  @ViewBuilder private func favoritesSection(_ pages: [DirectoryPage]) -> some View {
    let pinned = favorites.compactMap { key in pages.first { $0.key == key } }
    Section {
      ForEach(pinned) { row($0) }
    } header: { if !pinned.isEmpty { Text("Favorites") } } footer: {
      if pinned.isEmpty { Text("Swipe left on a page to keep it at the top.") }
    }
  }

  private func row(_ page: DirectoryPage) -> some View {
    let isFavorite = favorites.contains(page.key)
    let toggle = Button(isFavorite ? "Remove Favorite" : "Favorite", systemImage: isFavorite ? "star.slash" : "star") {
      withAnimation { stored = (isFavorite ? favorites.filter { $0 != page.key } : favorites + [page.key]).joined(separator: "\n") }
    }
    return PageRow(page: page)
      .swipeActions { toggle.tint(isFavorite ? .gray : .brand) }
      .contextMenu { toggle }
  }

  private func groupNames(_ pages: [DirectoryPage]) -> [String] {
    var seen = Set<String>()
    return pages.map(\.group).filter { seen.insert($0).inserted }
  }

  private func unique(_ pages: [DirectoryPage]) -> [DirectoryPage] {
    var seen = Set<String>()
    return pages.filter { seen.insert($0.key).inserted }
  }
}
