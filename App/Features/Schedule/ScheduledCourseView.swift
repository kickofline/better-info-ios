import InfoKit
import SwiftUI

struct ScheduledCourseView: View {
  let course: ScheduledCourse
  let semester: String
  @Environment(AppModel.self) private var model
  @State private var catalog: CatalogCourse?

  var body: some View {
    List {
      Section {
        VStack(alignment: .leading, spacing: 4) {
          Text(course.title).font(.title2.bold())
          Text(semester).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
      }
      Section("Meets") {
        if nextMeeting(Campus.clock()) != nil {
          TimelineView(.everyMinute) { context in
            if let next = nextMeeting(Campus.clock(context.date)) { LabeledContent(next.label, value: next.text) }
          }
        }
        if let schedule = model.schedule.value?.first(where: { $0.semester == semester }), let exam = ExamSchedule.covering(schedule)?.exam(for: course) {
          LabeledContent("Final", value: "\(Campus.shortDayText(exam.day)), \(ScheduleLogic.timeText(exam.start)) to \(ScheduleLogic.timeText(exam.end))")
        }
        LabeledContent("Days", value: course.meeting.dayNamesText ?? "TBA")
        LabeledContent("Time", value: course.meeting.timeRangeText ?? "TBA")
        LabeledContent("Room", value: course.room.isEmpty ? "TBA" : course.room)
        LabeledContent("Instructor", value: course.instructor.isEmpty ? "TBA" : course.instructorName)
      }
      Section("Details") {
        LabeledContent("Credit hours", value: course.credits.hoursText)
        if !course.seq.isEmpty { LabeledContent("Seq#", value: course.seq) }
        if !course.timeSlot.isEmpty { LabeledContent("Time slot", value: course.timeSlot) }
      }
      if let catalog {
        Section("From the catalog") {
          VStack(alignment: .leading, spacing: 6) {
            Text(catalog.title).font(.headline)
            if let text = catalog.desc, !text.isEmpty { Text(text) }
          }
          detail("Prerequisites", catalog.prereqText)
          detail("Corequisites", catalog.coreqText)
          detail("Offered", catalog.offeredText)
        }
        .textSelection(.enabled)
      }
    }
    .navigationTitle(course.code)
    .navigationBarTitleDisplayMode(.inline)
    .task { catalog = await Catalog.course(course.code) }
  }

  @ViewBuilder private func detail(_ label: String, _ text: String?) -> some View {
    if let text, !text.isEmpty {
      VStack(alignment: .leading, spacing: 4) {
        Text(label).font(.subheadline).foregroundStyle(.secondary)
        Text(text)
      }
    }
  }

  private func nextMeeting(_ now: Date) -> (label: String, text: String)? {
    guard course.isTimed, let schedules = model.schedule.value?.filter({ $0.semester == semester && $0.endDate != nil }) else { return nil }
    let today = Campus.day(now), minute = Campus.minute(now)
    let mine: (ClassSlot) -> Bool = { $0.course.id == course.id }
    if let slot = ClassSlot.on(today, in: schedules).first(where: mine), minute < slot.end {
      return minute >= slot.start ? ("In class now", "Until \(ScheduleLogic.timeText(slot.end))") : ("Next class", "Today at \(ScheduleLogic.timeText(slot.start))")
    }
    guard let next = ClassSlot.nextDay(from: Campus.adding(1, to: today), in: schedules, where: mine), let slot = next.slots.first else { return nil }
    return ("Next class", "\(Campus.shortDayText(next.day)) at \(ScheduleLogic.timeText(slot.start))")
  }
}
