import InfoKit
import SwiftUI

struct ScheduleView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dynamicTypeSize) private var typeSize
  @AppStorage("scheduleLayout") private var layout = ScheduleLayout.day
  @State private var day = Campus.day(Campus.clock())
  @State private var isMarkingDaysOff = false
  @State private var selectedID: String?

  private var schedules: [SemesterSchedule] { model.schedule.value ?? [] }
  private var selected: SemesterSchedule? {
    schedules.first { $0.id == selectedID } ?? ScheduleLogic.current(schedules, on: Campus.day(Campus.clock()))
  }

  var body: some View {
    Group {
      if let selected {
        VStack(spacing: 0) {
          Picker("View", selection: $layout) {
            ForEach(ScheduleLayout.allCases, id: \.self) { Text($0.title).tag($0) }
          }
          .pickerStyle(.segmented)
          .padding(.horizontal)
          .padding(.vertical, 8)
          content(selected)
        }
      } else if model.schedule.value != nil {
        ScrollView {
          ContentUnavailableView("No classes yet", systemImage: "calendar", description: Text("Your classes show up here once you're registered."))
            .containerRelativeFrame(.vertical)
        }
      } else {
        LoadingOrError(isLoading: model.schedule.isLoading, error: model.schedule.error, fallbackPath: "STUSCHED.php?P3PROG=STU_STUSCHED") {
          await model.schedule.refresh()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .refreshable { await model.schedule.refresh() }
    .task { await model.schedule.load() }
    .navigationTitle(selected == nil ? "Schedule" : layout == .day ? Campus.monthText(day) : selected?.semester ?? "")
    .navigationSubtitle(layout == .day ? "" : selected.map { "\($0.totalHours.hoursText) credit hours" } ?? "")
    .sheet(isPresented: $isMarkingDaysOff) { DaysOffView(day: day) }
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if let selected {
        if layout == .day, day != Campus.day(Campus.clock()) {
          ToolbarItem(placement: .topBarLeading) { Button("Today") { day = Campus.day(Campus.clock()) } }
        }
        if schedules.count > 1, layout != .day {
          ToolbarTitleMenu {
            Picker("Semester", selection: Binding(get: { selected.id }, set: { selectedID = $0 })) {
              ForEach(schedules) { Text($0.semester).tag($0.id) }
            }
          }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Menu("Options", systemImage: "ellipsis") {
            NavigationLink(value: Route.finals) { Label("Finals", systemImage: "pencil.and.list.clipboard") }
            NavigationLink(value: Route.courses) { Label("Course Listing", systemImage: "books.vertical") }
            Button("Mark Days Off", systemImage: "sun.max") { isMarkingDaysOff = true }
            ShareLink(item: CalendarFile(schedule: selected), preview: SharePreview("\(selected.semester) classes")) {
              Label("Share Calendar File", systemImage: "square.and.arrow.up")
            }
            .disabled(selected.startDate == nil || selected.endDate == nil || !selected.courses.contains(where: \.isTimed))
          }
        }
      }
    }
  }

  @ViewBuilder private func content(_ schedule: SemesterSchedule) -> some View {
    if layout == .day {
      DayView(schedules: schedules, day: $day) { notice }
    } else if schedule.courses.isEmpty {
      List { notice }
        .overlay { ContentUnavailableView("No classes in \(schedule.semester)", systemImage: "calendar") }
    } else if layout == .list {
      CourseList(schedule: schedule) { notice }
    } else if typeSize > .xLarge {
      WeekAgenda(schedule: schedule) { notice }
    } else {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if model.schedule.error != nil { notice.padding(.horizontal) }
          if schedule.courses.contains(where: \.isTimed) { WeekGrid(schedule: schedule) }
          UntimedCourses(schedule: schedule)
        }
        .padding(.bottom)
      }
    }
  }

  @ViewBuilder private var notice: some View {
    if model.schedule.error != nil { StaleNotice(updatedAt: model.schedule.updatedAt, error: model.schedule.error, path: "STUSCHED.php?P3PROG=STU_STUSCHED") }
  }
}

enum ScheduleLayout: String, CaseIterable {
  case day, week, list
  var title: String { rawValue.capitalized }
}

/// Every course once, with its days and time.
private struct CourseList<Notice: View>: View {
  let schedule: SemesterSchedule
  @ViewBuilder let notice: Notice

  var body: some View {
    List {
      notice
      Section {
        ForEach(schedule.courses) { course in
          NavigationLink(value: Route.scheduledCourse(course, semester: schedule.semester)) { CourseRow(course: course) }
        }
      } footer: {
        if !schedule.dateRangeText.isEmpty { Text(schedule.dateRangeText) }
      }
    }
  }
}

private struct CourseRow: View {
  let course: ScheduledCourse
  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(course.title).font(.headline)
      Text(course.code).font(.subheadline)
      Text(meetingText).font(.subheadline).foregroundStyle(.secondary)
      Text([course.roomText, course.instructorName].filter { !$0.isEmpty }.joined(separator: " · "))
        .font(.subheadline).foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .combine)
  }
  private var meetingText: String {
    let parts = [course.meeting.dayNamesText, course.meeting.timeRangeText].compactMap(\.self)
    return parts.isEmpty ? "Time TBA" : parts.joined(separator: " · ")
  }
}

/// The week as a list of days, for text sizes a grid can't hold.
private struct WeekAgenda<Notice: View>: View {
  let schedule: SemesterSchedule
  @ViewBuilder let notice: Notice

  var body: some View {
    List {
      notice
      ForEach(DayCode.allCases, id: \.self) { day in
        let slots = schedule.slots(on: day)
        if !slots.isEmpty {
          Section(day.fullName) {
            ForEach(slots) { slot in NavigationLink(value: slot.route) { ClassRow(slot: slot) } }
          }
        }
      }
      let untimed = schedule.courses.filter { !$0.isTimed }
      if !untimed.isEmpty {
        Section("No set time") {
          ForEach(untimed) { course in
            NavigationLink(value: Route.scheduledCourse(course, semester: schedule.semester)) { CourseRow(course: course) }
          }
        }
      }
    }
  }
}

private struct UntimedCourses: View {
  let schedule: SemesterSchedule

  var body: some View {
    let courses = schedule.courses.filter { !$0.isTimed }
    if !courses.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        Text("No set time").font(.headline).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
        ForEach(courses) { course in
          Divider()
          NavigationLink(value: Route.scheduledCourse(course, semester: schedule.semester)) {
            HStack {
              CourseRow(course: course)
              Spacer()
              Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            .padding(.vertical, 10)
            .contentShape(.rect)
          }
          .buttonStyle(.plain)
        }
      }
      .padding(.horizontal)
    }
  }
}

extension DayCode {
  var fullName: String {
    switch self { case .mon: "Monday"; case .tue: "Tuesday"; case .wed: "Wednesday"; case .thu: "Thursday"; case .fri: "Friday" }
  }
}

extension SemesterSchedule {
  /// Classes on a weekday, earliest first, whatever the date.
  func slots(on day: DayCode) -> [ClassSlot] {
    courses.compactMap { course in
      guard course.meeting.days.contains(day), let start = course.meeting.startMinute, let end = course.meeting.endMinute else { return nil }
      return ClassSlot(course: course, semester: semester, start: start, end: end)
    }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
  }
}
