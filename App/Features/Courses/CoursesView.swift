import InfoKit
import SwiftUI

struct CoursesView: View {
  @Environment(AppModel.self) private var model
  @State private var savedStore = SavedSectionsStore.shared

  @State private var searchText = ""
  @State private var debouncedSearch = ""
  @State private var filters = CourseFilters()
  @State private var showingFilters = false
  @State private var loadingSemesterLabel: String?

  @State private var indexedOfferings: [IndexedOffering] = []
  @State private var filterOptions = CourseFilterOptions()
  @State private var groups: [DepartmentGroup] = []
  @State private var indexingTask: Task<Void, Never>?
  @State private var filteringTask: Task<Void, Never>?

  private var listing: CourseStore.Listing? { model.courses.listing }

  private var currentSemesterValue: String { listing?.semester ?? "" }

  private var currentSemesterLabel: String {
    guard let listing else { return "" }
    return listing.semesters.first { $0.value == listing.semester }?.label ?? listing.semester
  }

  private var activeLoadingLabel: String {
    let target = loadingSemesterLabel ?? currentSemesterLabel
    let pct = Int((model.courses.progress * 100).rounded())
    if target.isEmpty {
      return pct > 0 ? "Loading courses, \(pct)%" : "Loading courses…"
    }
    return pct > 0 ? "Loading \(target), \(pct)%" : "Loading \(target)…"
  }

  private var savedIDs: Set<String> {
    savedStore.savedIDs(for: currentSemesterValue)
  }

  private var savedOfferings: [CourseOffering] {
    guard let offerings = listing?.offerings, !savedIDs.isEmpty else { return [] }
    return offerings.filter { savedIDs.contains($0.id) }
  }

  private var scheduledCoursesForSemester: [ScheduledCourse] {
    CourseConflictHelper.scheduledCourses(in: model.schedule.value, forSemesterLabel: currentSemesterLabel)
  }

  private var totalVisibleCount: Int {
    groups.reduce(0) { $0 + $1.offerings.count }
  }

  var body: some View {
    List {
      if let listing {
        if model.courses.isLoading {
          Section {
            LoadingProgressRow(label: activeLoadingLabel, progress: model.courses.progress)
          }
        }

        if model.courses.error != nil && !model.courses.isLoading {
          Section {
            StaleNotice(updatedAt: model.courses.updatedAt, error: model.courses.error)
          }
        }

        selectorSection(listing: listing)

        if filters.isActive {
          activeFiltersSection
        }

        if filters.savedOnly {
          savedSummarySection
        }

        ForEach(groups) { group in
          Section {
            ForEach(group.offerings) { offering in
              NavigationLink(value: Route.course(offering)) {
                CourseOfferingRow(
                  offering: offering,
                  isSaved: savedIDs.contains(offering.id),
                  scheduleConflicts: filters.savedOnly
                    ? CourseConflictHelper.scheduleConflicts(for: offering, against: scheduledCoursesForSemester)
                    : [],
                  savedConflicts: filters.savedOnly
                    ? CourseConflictHelper.savedConflicts(for: offering, among: savedOfferings)
                    : [],
                  onToggleSave: { savedStore.toggle(offering.id, semester: currentSemesterValue) }
                )
              }
              .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                let isSaved = savedIDs.contains(offering.id)
                Button {
                  savedStore.toggle(offering.id, semester: currentSemesterValue)
                } label: {
                  Label(isSaved ? "Unsave" : "Save", systemImage: isSaved ? "star.slash" : "star.fill")
                }
                .tint(.brand)
              }
            }
          } header: {
            HStack {
              Text(group.name)
              Spacer()
              Text("\(group.offerings.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
          }
        }
      }
    }
    .navigationTitle("Courses")
    .searchable(text: $searchText, prompt: "Code, title, instructor, room…")
    .toolbar {
      ToolbarItemGroup(placement: .topBarTrailing) {
        if listing != nil {
          Button {
            filters.savedOnly.toggle()
          } label: {
            Label(
              filters.savedOnly ? "Showing Saved" : "Saved",
              systemImage: filters.savedOnly ? "star.fill" : "star"
            )
          }
          .tint(filters.savedOnly ? .brand : nil)
          .accessibilityLabel(filters.savedOnly ? "Saved filter active, \(savedOfferings.count) saved" : "Show saved sections, \(savedOfferings.count) saved")

          Button {
            showingFilters = true
          } label: {
            HStack(spacing: 4) {
              Image(systemName: filters.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
              if filters.activeCount > 0 {
                Text("\(filters.activeCount)")
                  .font(.caption.weight(.semibold))
                  .monospacedDigit()
              }
            }
          }
          .tint(filters.isActive ? .brand : nil)
          .accessibilityLabel(filters.isActive ? "Filters, \(filters.activeCount) active" : "Filter courses")
        }
      }
    }
    .overlay {
      if listing == nil {
        emptyInitialOverlay
      } else if groups.isEmpty && !indexedOfferings.isEmpty {
        noResultsOverlay
      } else if listing?.offerings.isEmpty == true && !model.courses.isLoading {
        ContentUnavailableView(
          "No Courses Listed",
          systemImage: "books.vertical",
          description: Text("No sections were listed for this semester and program.")
        )
      }
    }
    .sheet(isPresented: $showingFilters) {
      CourseFiltersSheet(
        filters: $filters,
        options: filterOptions,
        savedCount: savedOfferings.count,
        hasScheduleForSemester: !scheduledCoursesForSemester.isEmpty,
        semesterLabel: currentSemesterLabel
      )
    }
    .refreshable {
      loadingSemesterLabel = currentSemesterLabel
      await model.courses.load(semester: listing?.semester, program: listing?.program)
      loadingSemesterLabel = nil
    }
    .task {
      async let scheduleLoad: Void = model.schedule.load()
      async let coursesLoad: Void = model.courses.loadIfNeeded()
      _ = await (scheduleLoad, coursesLoad)
    }
    .onAppear {
      rebuildIndexIfNeeded()
    }
    .onChange(of: listing?.offerings) {
      rebuildIndexIfNeeded()
    }
    .onChange(of: searchText) { _, newValue in
      scheduleDebouncedSearch(newValue)
    }
    .onChange(of: filters) {
      runFilter()
    }
    .onChange(of: savedIDs) {
      if filters.savedOnly {
        runFilter()
      }
    }
    .onChange(of: model.schedule.value) {
      if filters.fitsSchedule {
        runFilter()
      }
    }
  }

  // MARK: - Sections

  @ViewBuilder
  private func selectorSection(listing: CourseStore.Listing) -> some View {
    Section {
      if !listing.semesters.isEmpty {
        Picker("Semester", selection: Binding(
          get: { listing.semester },
          set: { newSemester in
            guard newSemester != listing.semester else { return }
            let label = listing.semesters.first { $0.value == newSemester }?.label
            loadingSemesterLabel = label
            Task {
              await model.courses.load(semester: newSemester, program: listing.program)
              loadingSemesterLabel = nil
            }
          }
        )) {
          ForEach(listing.semesters) { option in
            Text(option.label.isEmpty ? option.value : option.label).tag(option.value)
          }
        }
        .pickerStyle(.menu)
      }

      if !listing.programs.isEmpty {
        Picker("Campus / Program", selection: Binding(
          get: { listing.program },
          set: { newProgram in
            guard newProgram != listing.program else { return }
            loadingSemesterLabel = currentSemesterLabel
            Task {
              await model.courses.load(semester: listing.semester, program: newProgram)
              loadingSemesterLabel = nil
            }
          }
        )) {
          ForEach(listing.programs) { option in
            Text(option.label.isEmpty ? "All Programs" : option.label).tag(option.value)
          }
        }
        .pickerStyle(.menu)
      }
    } footer: {
      if !indexedOfferings.isEmpty {
        let total = indexedOfferings.count
        if totalVisibleCount == total {
          Text("\(total) \(total == 1 ? "section" : "sections")")
        } else {
          Text("Showing \(totalVisibleCount) of \(total) sections")
        }
      }
    }
  }

  private var activeFiltersSection: some View {
    Section {
      HStack(alignment: .center, spacing: 8) {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 6) {
            ForEach(filters.activeBadges, id: \.self) { badge in
              Text(badge)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.brand.opacity(0.14), in: Capsule())
                .foregroundStyle(.brand)
            }
          }
        }
        Button("Clear All") {
          filters.clearAll()
        }
        .font(.footnote.weight(.medium))
        .buttonStyle(.borderless)
      }
    }
  }

  private var savedSummarySection: some View {
    let saved = savedOfferings
    let totalCredits = saved.reduce(0.0) { $0 + $1.credits }
    let scheduleConflictCount = saved.filter {
      !CourseConflictHelper.scheduleConflicts(for: $0, against: scheduledCoursesForSemester).isEmpty
    }.count
    let pairwiseConflictCount = saved.filter {
      !CourseConflictHelper.savedConflicts(for: $0, among: saved).isEmpty
    }.count

    return Section {
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text("\(saved.count) saved \(saved.count == 1 ? "section" : "sections")")
            .font(.subheadline.weight(.semibold))
          Spacer()
          Text("\(totalCredits.hoursText) \(totalCredits == 1 ? "credit" : "credits")")
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
        }

        if pairwiseConflictCount > 0 {
          Label(
            "\(pairwiseConflictCount) saved \(pairwiseConflictCount == 1 ? "section conflicts" : "sections conflict") with another saved section",
            systemImage: "exclamationmark.triangle.fill"
          )
          .font(.footnote)
          .foregroundStyle(.orange)
        }

        if scheduleConflictCount > 0 {
          Label(
            "\(scheduleConflictCount) saved \(scheduleConflictCount == 1 ? "section conflicts" : "sections conflict") with your \(currentSemesterLabel.isEmpty ? "current" : currentSemesterLabel) schedule",
            systemImage: "calendar.badge.exclamationmark"
          )
          .font(.footnote)
          .foregroundStyle(.red)
        }

        Text("Saved sections stay on this phone to help you compare options. Saving here does not register you for a class.")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
      .padding(.vertical, 2)
    }
  }

  // MARK: - Overlays

  @ViewBuilder
  private var emptyInitialOverlay: some View {
    if model.courses.isLoading {
      VStack(spacing: 12) {
        if model.courses.progress > 0 {
          ProgressView(value: model.courses.progress)
            .frame(maxWidth: 220)
        } else {
          ProgressView()
        }
        Text(activeLoadingLabel)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .monospacedDigit()
      }
      .padding()
    } else {
      LoadingOrError(
        isLoading: model.courses.isLoading,
        error: model.courses.error,
        fallbackPath: "/info/p3/CLASSSCHED.php?P3PROG=STU_CLASSSCHED"
      ) {
        await model.courses.load(semester: listing?.semester, program: listing?.program)
      }
    }
  }

  @ViewBuilder
  private var noResultsOverlay: some View {
    if filters.savedOnly && savedOfferings.isEmpty && searchText.isEmpty && filters.activeCount == 1 {
      ContentUnavailableView {
        Label("No Saved Sections", systemImage: "star")
      } description: {
        Text("Tap the star on any section to save it for comparison. Saved sections stay on this phone and do not register you for classes.")
      } actions: {
        Button("Browse All Courses") {
          filters.savedOnly = false
        }
        .buttonStyle(.brandProminent)
      }
    } else {
      ContentUnavailableView {
        Label("No Matching Courses", systemImage: "magnifyingglass")
      } description: {
        Text("Try a different search term or clear your active filters.")
      } actions: {
        if filters.isActive || !searchText.isEmpty {
          Button("Clear Search and Filters") {
            searchText = ""
            debouncedSearch = ""
            filters.clearAll()
          }
          .buttonStyle(.brandProminent)
        }
      }
    }
  }

  // MARK: - Indexing & Filtering

  private func rebuildIndexIfNeeded() {
    let offerings = listing?.offerings ?? []
    indexingTask?.cancel()
    if offerings.isEmpty {
      indexedOfferings = []
      filterOptions = CourseFilterOptions()
      groups = []
      return
    }
    indexingTask = Task {
      let (indexed, options) = await Task.detached(priority: .userInitiated) {
        CourseFiltering.index(offerings)
      }.value
      guard !Task.isCancelled else { return }
      indexedOfferings = indexed
      filterOptions = options
      if let dept = filters.department, !options.departments.contains(dept) { filters.department = nil }
      if let level = filters.level, !options.levels.contains(level) { filters.level = nil }
      if let credits = filters.credits, !options.credits.contains(where: { abs($0 - credits) < 0.001 }) { filters.credits = nil }
      runFilter()
    }
  }

  private func scheduleDebouncedSearch(_ value: String) {
    filteringTask?.cancel()
    filteringTask = Task {
      if !value.isEmpty {
        try? await Task.sleep(for: .milliseconds(150))
      }
      guard !Task.isCancelled else { return }
      debouncedSearch = value
      await executeFilter(query: value)
    }
  }

  private func runFilter() {
    filteringTask?.cancel()
    let query = debouncedSearch
    filteringTask = Task {
      await executeFilter(query: query)
    }
  }

  private func executeFilter(query: String) async {
    let indexed = indexedOfferings
    let currentFilters = filters
    let currentSaved = savedIDs
    let currentScheduled = scheduledCoursesForSemester

    let result = await Task.detached(priority: .userInitiated) {
      CourseFiltering.apply(
        indexed: indexed,
        query: query,
        filters: currentFilters,
        savedIDs: currentSaved,
        scheduledCourses: currentScheduled
      )
    }.value

    guard !Task.isCancelled else { return }
    groups = result
  }
}

// MARK: - Subviews

private struct LoadingProgressRow: View {
  let label: String
  let progress: Double

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        ProgressView()
          .controlSize(.small)
        Text(label)
          .font(.subheadline)
          .monospacedDigit()
      }
      if progress > 0 {
        ProgressView(value: progress)
          .tint(.brand)
      }
    }
    .padding(.vertical, 2)
    .accessibilityElement(children: .combine)
  }
}

private struct CourseOfferingRow: View {
  let offering: CourseOffering
  let isSaved: Bool
  let scheduleConflicts: [ScheduledCourse]
  let savedConflicts: [CourseOffering]
  let onToggleSave: () -> Void

  private var seatStatus: SeatStatus { SeatStatus(offering) }

  private var scheduleLine: String {
    if let days = offering.meeting.dayNamesText, let time = offering.meeting.timeRangeText {
      return "\(days) · \(time)"
    }
    if let days = offering.meeting.dayNamesText {
      return days
    }
    let cleanedDays = offering.meeting.daysText.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanedTime = offering.meeting.timeText.trimmingCharacters(in: .whitespacesAndNewlines)
    var parts: [String] = []
    if !cleanedDays.isEmpty && cleanedDays != "0:00 - 0:00" { parts.append(cleanedDays) }
    if !cleanedTime.isEmpty && cleanedTime != "0:00 - 0:00" && cleanedTime.caseInsensitiveCompare(cleanedDays) != .orderedSame {
      parts.append(cleanedTime)
    }
    return parts.isEmpty ? "TBA" : parts.joined(separator: " · ")
  }

  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      VStack(alignment: .leading, spacing: 4) {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            codeBadge
            Spacer(minLength: 8)
            SeatBadge(status: seatStatus)
          }
          VStack(alignment: .leading, spacing: 3) {
            codeBadge
            SeatBadge(status: seatStatus)
          }
        }

        Text(offering.title)
          .font(.headline)
          .foregroundStyle(.primary)
          .fixedSize(horizontal: false, vertical: true)

        Text(scheduleLine)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)

        if !offering.instructor.isEmpty {
          Text(offering.instructor)
            .font(.footnote)
            .foregroundStyle(.secondary)
        }

        if !scheduleConflicts.isEmpty {
          let names = scheduleConflicts.map(\.code).joined(separator: ", ")
          Label("Conflicts with your schedule: \(names)", systemImage: "calendar.badge.exclamationmark")
            .font(.caption)
            .foregroundStyle(.red)
        }

        if !savedConflicts.isEmpty {
          let names = savedConflicts.map(\.code).joined(separator: ", ")
          Label("Conflicts with saved: \(names)", systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundStyle(.orange)
        }
      }

      Button(action: onToggleSave) {
        Image(systemName: isSaved ? "star.fill" : "star")
          .foregroundStyle(isSaved ? Color.brand : Color(.tertiaryLabel))
          .padding(.top, 2)
      }
      .buttonStyle(.borderless)
      .accessibilityLabel(isSaved ? "Remove \(offering.code) from saved" : "Save \(offering.code)")
    }
    .padding(.vertical, 2)
  }

  private var codeBadge: some View {
    HStack(spacing: 6) {
      Circle()
        .fill(Color.course(offering.code))
        .frame(width: 8, height: 8)
        .accessibilityHidden(true)
      Text(offering.code)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.primary)
      if offering.credits > 0 {
        Text("· \(offering.credits.hoursText) cr")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
  }
}

struct SeatBadge: View {
  let status: SeatStatus

  private var color: Color {
    switch status {
    case .open, .openUnknownMax: .green
    case .low: .orange
    case .full: .red
    }
  }

  var body: some View {
    Label(status.text, systemImage: status.systemImage)
      .font(.caption.weight(.semibold))
      .foregroundStyle(color)
      .labelStyle(.titleAndIcon)
      .accessibilityLabel(status.accessibilityText)
  }
}
