import InfoKit
import SwiftUI

/// When each class's final is, worked out from its time slot.
struct FinalsView: View {
  @Environment(AppModel.self) private var model
  private static let sheet = URL(string: "https://obu.edu/academics/semester-exam-schedule.php")!

  var body: some View {
    Group {
      if let schedules = model.schedule.value {
        if let schedule = ScheduleLogic.current(schedules, on: Campus.day(Campus.clock())) {
          if let exams = ExamSchedule.covering(schedule) { list(schedule, exams) } else { missing(schedule.semester) }
        } else {
          ContentUnavailableView("No classes yet", systemImage: "calendar", description: Text("Your finals show up here once you're registered."))
        }
      } else {
        LoadingOrError(isLoading: model.schedule.isLoading, error: model.schedule.error, fallbackPath: "STUSCHED.php?P3PROG=STU_STUSCHED") { await model.schedule.refresh() }
      }
    }
    .navigationTitle("Finals")
    .navigationBarTitleDisplayMode(.inline)
    .task { await model.schedule.load() }
  }

  private func missing(_ semester: String) -> some View {
    ContentUnavailableView {
      Label("No exam times for \(semester) yet", systemImage: "calendar.badge.clock")
    } description: { Text("OBU posts a new exam schedule each semester, and this one isn't in the app.") } actions: {
      Link("See OBU's Exam Schedule", destination: Self.sheet).buttonStyle(.brandProminent)
    }
  }

  private func list(_ schedule: SemesterSchedule, _ exams: ExamSchedule) -> some View {
    let finals = ClassSlot.finals(schedule, exams)
    let days = exams.days.filter { day in finals.contains { $0.day == day } }
    // Chapel never has one, so it isn't worth a line.
    let without = schedule.courses.filter { exams.exam(for: $0) == nil && $0.dept != "CHAP" }
    return List {
      ForEach(days, id: \.self) { day in
        Section(Campus.dayText(day)) {
          ForEach(finals.filter { $0.day == day }, id: \.slot.id) { final in
            NavigationLink(value: final.slot.route) { ClassRow(slot: final.slot, title: final.slot.course.title) }
          }
        }
      }
      if !without.isEmpty {
        Section {
          ForEach(without) { course in Text(course.title) }
        } header: { Text("No set exam time") } footer: { Text("Labs and classes outside the regular time slots aren't on OBU's schedule. Ask your instructor.") }
      }
      Section {
        Link("See OBU's Exam Schedule", destination: Self.sheet)
      } footer: { Text("Worked out from OBU's \(exams.name) exam schedule and the time slot INFO lists for each class. Rooms are your usual classrooms. Your instructor has the final word.") }
    }
  }
}
