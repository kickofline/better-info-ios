import InfoKit
import SwiftUI

struct CourseDetailView: View {
  let offering: CourseOffering

  @Environment(AppModel.self) private var model
  @State private var savedStore = SavedSectionsStore.shared
  @State private var catalogCourse: CatalogCourse?
  @State private var loadedCatalog = false

  private var currentSemesterValue: String {
    model.courses.listing?.semester ?? ""
  }

  private var currentSemesterLabel: String {
    guard let listing = model.courses.listing else { return "" }
    return listing.semesters.first { $0.value == listing.semester }?.label ?? listing.semester
  }

  private var isSaved: Bool {
    savedStore.isSaved(offering.id, semester: currentSemesterValue)
  }

  private var scheduledCourses: [ScheduledCourse] {
    CourseConflictHelper.scheduledCourses(in: model.schedule.value, forSemesterLabel: currentSemesterLabel)
  }

  private var scheduleConflicts: [ScheduledCourse] {
    CourseConflictHelper.scheduleConflicts(for: offering, against: scheduledCourses)
  }

  private var savedConflicts: [CourseOffering] {
    guard isSaved, let all = model.courses.listing?.offerings else { return [] }
    let ids = savedStore.savedIDs(for: currentSemesterValue)
    let saved = all.filter { ids.contains($0.id) }
    return CourseConflictHelper.savedConflicts(for: offering, among: saved)
  }

  private var otherSections: [CourseOffering] {
    guard let all = model.courses.listing?.offerings else { return [] }
    return all
      .filter { $0.code == offering.code && $0.id != offering.id }
      .sorted { $0.seq < $1.seq }
  }

  private var seatStatus: SeatStatus { SeatStatus(offering) }

  private var displayTitle: String {
    if let catalogTitle = catalogCourse?.title, !catalogTitle.isEmpty {
      return catalogTitle
    }
    return offering.title
  }

  private var showsListingTitleSeparately: Bool {
    guard let catalogTitle = catalogCourse?.title, !catalogTitle.isEmpty else { return false }
    return catalogTitle.caseInsensitiveCompare(offering.title) != .orderedSame
  }

  var body: some View {
    List {
      headerSection

      if !scheduleConflicts.isEmpty || !savedConflicts.isEmpty {
        conflictSection
      }

      seatsSection
      meetingSection
      detailsSection

      if !offering.notes.isEmpty {
        notesSection
      }

      if let catalogCourse {
        catalogSection(catalogCourse)
      }

      if !otherSections.isEmpty {
        otherSectionsSection
      }
    }
    .navigationTitle(offering.code)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if !currentSemesterValue.isEmpty {
        ToolbarItem(placement: .topBarTrailing) {
          Button {
            savedStore.toggle(offering.id, semester: currentSemesterValue)
          } label: {
            Label(
              isSaved ? "Saved" : "Save",
              systemImage: isSaved ? "star.fill" : "star"
            )
          }
          .tint(isSaved ? .brand : nil)
          .accessibilityLabel(isSaved ? "Remove section from saved" : "Save section for comparison")
        }
      }
    }
    .task(id: offering.code) {
      async let catalogLookup = Catalog.course(offering.code)
      async let scheduleLoad: Void = model.schedule.load()
      catalogCourse = await catalogLookup
      loadedCatalog = true
      _ = await scheduleLoad
    }
  }

  // MARK: - Sections

  private var headerSection: some View {
    Section {
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 8) {
          Circle()
            .fill(Color.course(offering.code))
            .frame(width: 10, height: 10)
            .accessibilityHidden(true)
          Text(offering.code)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
          if offering.credits > 0 {
            Text("· \(offering.credits.hoursText) \(offering.credits == 1 ? "credit" : "credits")")
              .font(.subheadline)
              .foregroundStyle(.secondary)
          }
        }

        Text(displayTitle)
          .font(.title3.weight(.semibold))
          .fixedSize(horizontal: false, vertical: true)

        if showsListingTitleSeparately {
          Text("Listed as: \(offering.title)")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }
      .padding(.vertical, 2)
    } footer: {
      if isSaved {
        Text("Saved on this phone for comparison only. Saving here does not register you for this class.")
      }
    }
  }

  private var conflictSection: some View {
    Section("Schedule Conflicts") {
      ForEach(scheduleConflicts) { conflict in
        Label {
          VStack(alignment: .leading, spacing: 2) {
            Text("Conflicts with \(conflict.code)")
              .font(.subheadline.weight(.semibold))
            Text("\(conflict.title)")
              .font(.footnote)
              .foregroundStyle(.secondary)
            if let days = conflict.meeting.dayNamesText, let time = conflict.meeting.timeRangeText {
              Text("\(days) · \(time)")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
          }
        } icon: {
          Image(systemName: "calendar.badge.exclamationmark")
            .foregroundStyle(.red)
        }
      }

      ForEach(savedConflicts) { conflict in
        Label {
          VStack(alignment: .leading, spacing: 2) {
            Text("Conflicts with saved \(conflict.code)")
              .font(.subheadline.weight(.semibold))
            Text(conflict.title)
              .font(.footnote)
              .foregroundStyle(.secondary)
            if let days = conflict.meeting.dayNamesText, let time = conflict.meeting.timeRangeText {
              Text("\(days) · \(time)")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
          }
        } icon: {
          Image(systemName: "exclamationmark.triangle.fill")
            .foregroundStyle(.orange)
        }
      }
    }
  }

  private var seatsSection: some View {
    Section("Seats") {
      LabeledContent("Availability") {
        SeatBadge(status: seatStatus)
      }

      if offering.maxSeats > 0 {
        LabeledContent("Enrolled") {
          Text("\(offering.enrolled) of \(offering.maxSeats)")
            .monospacedDigit()
        }
      } else {
        LabeledContent("Enrolled") {
          Text("\(offering.enrolled)")
            .monospacedDigit()
        }
      }

      LabeledContent("Petitions") {
        Text("\(offering.petitions)")
          .monospacedDigit()
      }
    }
  }

  private var meetingSection: some View {
    Section("Schedule") {
      LabeledContent("Days") {
        Text(offering.meeting.dayNamesText ?? (offering.meeting.daysText.isEmpty ? "TBA" : offering.meeting.daysText))
      }

      LabeledContent("Time") {
        Text(offering.meeting.timeRangeText ?? fallbackTimeText)
      }

      if !offering.timeSlot.isEmpty {
        LabeledContent("Time Slot", value: offering.timeSlot)
      }

      LabeledContent("Room", value: offering.room.isEmpty ? "TBA" : offering.room)

      LabeledContent("Instructor", value: offering.instructor.isEmpty ? "TBA" : offering.instructor)

      if !offering.term.isEmpty {
        LabeledContent("Term", value: offering.term)
      }
    }
  }

  private var fallbackTimeText: String {
    let trimmed = offering.meeting.timeText.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty || trimmed == "0:00 - 0:00" { return "TBA" }
    return trimmed
  }

  private var detailsSection: some View {
    Section("Section Info") {
      LabeledContent("Sequence") {
        HStack(spacing: 8) {
          Text(offering.seq)
            .font(.body.monospaced())
          CopyButton(value: offering.seq, label: "Copy sequence number")
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
      }

      LabeledContent("Credits") {
        Text(offering.credits.hoursText)
          .monospacedDigit()
      }

      if !offering.departmentName.isEmpty {
        LabeledContent("Department", value: offering.departmentName)
      }

      if !offering.school.isEmpty {
        LabeledContent("School", value: offering.school)
      }
    }
  }

  private var notesSection: some View {
    Section("Notes") {
      ForEach(Array(offering.notes.enumerated()), id: \.offset) { _, note in
        Text(note)
          .font(.subheadline)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private func catalogSection(_ catalog: CatalogCourse) -> some View {
    Section("Catalog") {
      if let desc = catalog.desc, !desc.isEmpty {
        VStack(alignment: .leading, spacing: 4) {
          Text("Description")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
          Text(desc)
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
      }

      if let prereq = catalog.prereqText, !prereq.isEmpty {
        VStack(alignment: .leading, spacing: 4) {
          Text("Prerequisites")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
          Text(prereq)
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
      }

      if let coreq = catalog.coreqText, !coreq.isEmpty {
        VStack(alignment: .leading, spacing: 4) {
          Text("Corequisites")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
          Text(coreq)
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
      }

      if let offered = catalog.offeredText, !offered.isEmpty {
        LabeledContent("When Offered", value: offered)
      }
    }
  }

  private var otherSectionsSection: some View {
    Section("Other Sections (\(otherSections.count))") {
      ForEach(otherSections) { other in
        NavigationLink(value: Route.course(other)) {
          VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
              HStack {
                Text("Seq \(other.seq)")
                  .font(.subheadline.weight(.semibold).monospaced())
                if savedStore.isSaved(other.id, semester: currentSemesterValue) {
                  Image(systemName: "star.fill")
                    .font(.caption)
                    .foregroundStyle(.brand)
                    .accessibilityLabel("Saved")
                }
                Spacer()
                SeatBadge(status: SeatStatus(other))
              }
              VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                  Text("Seq \(other.seq)")
                    .font(.subheadline.weight(.semibold).monospaced())
                  if savedStore.isSaved(other.id, semester: currentSemesterValue) {
                    Image(systemName: "star.fill")
                      .font(.caption)
                      .foregroundStyle(.brand)
                      .accessibilityLabel("Saved")
                  }
                }
                SeatBadge(status: SeatStatus(other))
              }
            }

            let timeSummary: String = {
              if let days = other.meeting.dayNamesText, let time = other.meeting.timeRangeText {
                return "\(days) · \(time)"
              }
              return other.meeting.daysText.isEmpty ? "TBA" : other.meeting.daysText
            }()
            Text(timeSummary)
              .font(.subheadline)
              .foregroundStyle(.secondary)

            let meta = [other.instructor, other.room].filter { !$0.isEmpty }.joined(separator: " · ")
            if !meta.isEmpty {
              Text(meta)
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
