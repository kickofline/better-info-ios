import InfoKit
import SwiftUI

extension ClassSlot {
  var route: Route { .scheduledCourse(course, semester: semester) }
}

/// A class in a list: time on the left, then the course and room.
struct ClassRow: View {
  let slot: ClassSlot
  /// Shown in place of the class's own title.
  var title: String?
  @Environment(\.dynamicTypeSize) private var typeSize
  private var isStacked: Bool { typeSize > .xLarge }
  @ScaledMetric(relativeTo: .subheadline) private var timeWidth = 76

  var body: some View {
    let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
    layout {
      VStack(alignment: .leading, spacing: 2) {
        Text(ScheduleLogic.timeText(slot.start))
        Text(ScheduleLogic.timeText(slot.end)).foregroundStyle(.secondary)
      }
      .font(.subheadline.monospacedDigit())
      .frame(minWidth: isStacked ? nil : timeWidth, alignment: .leading)
      VStack(alignment: .leading, spacing: 2) {
        Text(title ?? slot.title).font(.headline)
        Text(slot.course.roomText).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
      }
      if !isStacked { Spacer(minLength: 0) }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(title ?? slot.title), \(ScheduleLogic.timeText(slot.start)) to \(ScheduleLogic.timeText(slot.end)), \(slot.course.roomText)")
  }
}
