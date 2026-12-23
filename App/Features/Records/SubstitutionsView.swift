import InfoKit
import SwiftUI

struct SubstitutionsView: View {
  @Environment(AppModel.self) private var model
  @State private var query = ""

  var body: some View {
    LoadableList(source: model.substitutions, fallbackPath: "SUBSHEET.php?P3PROG=SUBSHEET") { items in
      let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
      let filtered = trimmed.isEmpty ? items : items.filter { matches($0, query: trimmed) }

      if items.isEmpty {
        ContentUnavailableView(
          "No Substitutions",
          systemImage: "arrow.triangle.swap",
          description: Text("No course substitutions are listed on INFO.")
        )
        .listRowBackground(Color.clear)
      } else if filtered.isEmpty {
        ContentUnavailableView.search(text: trimmed)
          .listRowBackground(Color.clear)
      } else {
        ForEach(grouped(filtered), id: \.category) { group in
          Section(group.category) {
            ForEach(Array(group.items.enumerated()), id: \.offset) { _, item in
              VStack(alignment: .leading, spacing: 4) {
                let code = "\(item.dept) \(item.number)".trimmingCharacters(in: .whitespaces)
                if !code.isEmpty {
                  Text(code)
                    .font(.subheadline.weight(.semibold))
                }
                if !item.title.isEmpty {
                  Text(item.title)
                    .font(.subheadline)
                }
                if !item.info.isEmpty {
                  Text(item.info)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
              }
              .padding(.vertical, 2)
            }
          }
        }
      }
    }
    .navigationTitle("Course substitutions")
    .navigationBarTitleDisplayMode(.inline)
    .searchable(text: $query, prompt: "Search courses or categories")
  }

  private struct CategoryGroup {
    let category: String
    let items: [Substitution]
  }

  private func grouped(_ items: [Substitution]) -> [CategoryGroup] {
    var order: [String] = []
    var buckets: [String: [Substitution]] = [:]
    for item in items {
      let key = item.category.isEmpty ? "General" : item.category
      if buckets[key] == nil { order.append(key) }
      buckets[key, default: []].append(item)
    }
    return order.compactMap { key in
      guard let list = buckets[key] else { return nil }
      return CategoryGroup(category: key, items: list)
    }
  }

  private func matches(_ item: Substitution, query: String) -> Bool {
    item.category.localizedCaseInsensitiveContains(query)
      || item.dept.localizedCaseInsensitiveContains(query)
      || item.number.localizedCaseInsensitiveContains(query)
      || "\(item.dept) \(item.number)".localizedCaseInsensitiveContains(query)
      || item.title.localizedCaseInsensitiveContains(query)
      || item.info.localizedCaseInsensitiveContains(query)
  }
}
