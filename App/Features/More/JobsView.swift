import InfoKit
import SwiftUI

struct JobsView: View {
  @Environment(AppModel.self) private var model
  @State private var query = ""
  @State private var type = ""

  private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

  var body: some View {
    LoadableList(source: model.jobs, fallbackPath: "JOBBOARD.php?P3PROG=JOBBOARD") { jobs in
      let shown = jobs.filter { job in
        (type.isEmpty || job.jobType == type) && searchMatches(trimmed, in: [job.title, job.employer, job.jobType, job.contactName])
      }
      if jobs.isEmpty {
        ContentUnavailableView("No jobs posted", systemImage: "briefcase", description: Text("Check back later.")).listRowBackground(Color.clear)
      } else if shown.isEmpty {
        ContentUnavailableView("No matching jobs", systemImage: "magnifyingglass", description: Text("Try another search or job type.")).listRowBackground(Color.clear)
      } else {
        // INFO can list the same job twice, so position is the only safe identity.
        Section { ForEach(Array(shown.enumerated()), id: \.offset) { _, job in NavigationLink { JobDetailView(job: job) } label: { JobRow(job: job) } } }
      }
    }
    .navigationTitle("Job board")
    .navigationBarTitleDisplayMode(.inline)
    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Job, employer or contact")
    .toolbar {
      if types.count > 1 {
        Menu("Job type", systemImage: type.isEmpty ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
          Picker("Job type", selection: $type) {
            Text("All jobs").tag("")
            ForEach(types, id: \.self) { Text($0).tag($0) }
          }
        }
        .accessibilityValue(type.isEmpty ? "All jobs" : type)
      }
    }
  }

  private var types: [String] { Set((model.jobs.value ?? []).map(\.jobType)).filter { !$0.isEmpty }.sorted() }
}

private struct JobRow: View {
  let job: JobPosting
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(job.title.isEmpty ? job.employer : job.title)
      if !job.title.isEmpty, !job.employer.isEmpty { Text(job.employer).font(.subheadline).foregroundStyle(.secondary) }
      Text([job.jobType, job.endDate.isEmpty ? "" : (job.jobType.isEmpty ? "Closes " : "closes ") + job.closingText].filter { !$0.isEmpty }.joined(separator: ", "))
        .font(.subheadline).foregroundStyle(.secondary)
    }
  }
}

private struct JobDetailView: View {
  let job: JobPosting

  var body: some View {
    List {
      Section {
        VStack(alignment: .leading, spacing: 4) {
          Text(job.title.isEmpty ? job.employer : job.title).font(.title2.bold())
          if !job.title.isEmpty, !job.employer.isEmpty { Text(job.employer).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
      }
      Section {
        if !job.jobType.isEmpty { LabeledContent("Type", value: job.jobType) }
        if !job.endDate.isEmpty { LabeledContent("Closes", value: job.closingText) }
        if !job.classesText.isEmpty { LabeledContent("Looking for", value: job.classesText) }
      }
      if !job.contactName.isEmpty || job.emailURL != nil || !job.website.isEmpty {
        Section("Contact") {
          if !job.contactName.isEmpty { LabeledContent("Name", value: job.contactName) }
          if let url = job.emailURL {
            Link(destination: url) { ActionLabel(title: "Email", detail: job.email, icon: "envelope") }
              .contextMenu { Button("Copy Address", systemImage: "doc.on.doc") { UIPasteboard.general.string = job.email } }
          }
          if let url = job.websiteURL {
            Link(destination: url) { ActionLabel(title: "Open website", detail: url.host() ?? job.website, icon: "safari") }
          } else if !job.website.isEmpty { LabeledContent("Website", value: job.website) }
        }
      }
      Section {
        NavigationLink("See the job board on INFO") { PortalWebView(title: "Job board", path: "JOBBOARD.php?P3PROG=JOBBOARD") }
      } footer: { Text("The full description is on INFO.") }
    }
    .navigationTitle("Job")
    .navigationBarTitleDisplayMode(.inline)
  }
}

private struct ActionLabel: View {
  let title, detail, icon: String
  var body: some View {
    Label {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
        Text(detail).font(.subheadline).foregroundStyle(.secondary)
      }
    } icon: { Image(systemName: icon) }
  }
}

extension String {
  /// "02/28/2027" as "Feb 28, 2027". Anything else is shown as INFO wrote it.
  var infoDateText: String {
    let parts = split(separator: "/").compactMap { Int($0) }
    guard parts.count == 3, let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: parts[2], month: parts[0], day: parts[1], hour: 12)) else { return self }
    return date.formatted(date: .abbreviated, time: .omitted)
  }
}

private extension JobPosting {
  var closingText: String { endDate.infoDateText }

  /// INFO lists class years as numbers, in the order of its own filter menu.
  var classesText: String {
    let names = ["1": "Freshmen", "2": "Sophomores", "3": "Juniors", "4": "Seniors", "5": "Graduates"]
    let codes = preferredClass.split(whereSeparator: { ", ".contains($0) }).map(String.init)
    guard !codes.isEmpty, codes.allSatisfy({ names[$0] != nil }) else { return preferredClass }
    return codes.compactMap { names[$0] }.formatted(.list(type: .and))
  }

  var email: String { contactEmail.trimmingCharacters(in: CharacterSet(charactersIn: " .,;<>")) }

  var emailURL: URL? {
    guard email.wholeMatch(of: /[^\s@?&]+@[^\s@?&]+\.[^\s@?&]+/) != nil else { return nil }
    return URL(string: "mailto:\(email)")
  }

  var websiteURL: URL? {
    let text = website.trimmingCharacters(in: .whitespaces)
    let full = text.lowercased().hasPrefix("http://") || text.lowercased().hasPrefix("https://") ? text : "https://" + text
    guard let url = URL(string: full), let host = url.host(), host.contains("."), !text.contains(" "), !text.contains("@") else { return nil }
    return url
  }
}
