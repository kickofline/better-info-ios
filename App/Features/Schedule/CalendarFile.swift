import CoreTransferable
import InfoKit
import UniformTypeIdentifiers

/// A semester as an .ics file, written only when it is shared.
nonisolated struct CalendarFile: Transferable {
  let schedule: SemesterSchedule

  static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(exportedContentType: UTType(filenameExtension: "ics") ?? .calendarEvent) { file in
      let name = "OBU \(file.schedule.semester)".replacingOccurrences(of: "/", with: "-")
      let url = URL.temporaryDirectory.appending(path: "\(name).ics")
      try Data(ScheduleLogic.ics(for: file.schedule).utf8).write(to: url, options: .atomic)
      return SentTransferredFile(url)
    }
  }
}
