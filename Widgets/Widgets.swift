import SwiftUI
import WidgetKit

@main struct BetterInfoWidgets: WidgetBundle {
  var body: some Widget {
    NextClassWidget()
    WorkStudyWidget()
    FlexWidget()
    FlexWeekWidget()
    ShiftActivity()
    ClassActivity()
    ShiftControl()
    LogHoursControl()
    BoxControl()
  }
}

struct ShiftControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "shift-control", provider: Provider()) { isRunning in
      ControlWidgetToggle("Work Shift", isOn: isRunning, action: SetShiftIntent()) { on in
        Label(on ? "On shift" : "Off", systemImage: on ? "stopwatch.fill" : "stopwatch")
      }
      .tint(.brand)
    }
    .displayName("Work Shift")
    .description("Starts or ends a work-study shift.")
  }
  struct Provider: ControlValueProvider {
    let previewValue = false
    func currentValue() async -> Bool { await MainActor.run { ShiftClock.shared.reload(); return ShiftClock.shared.isRunning } }
  }
}

struct LogHoursControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "log-control") {
      ControlWidgetButton(action: OpenScreenIntent(.logHours)) { Label("Log Hours", systemImage: "clock.badge.plus") }
    }
    .displayName("Log Hours")
    .description("Opens the Log Hours form.")
  }
}

struct BoxControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "box-control") {
      ControlWidgetButton(action: OpenScreenIntent(.poBox)) { Label("PO Box", systemImage: "lock.rectangle") }
    }
    .displayName("PO Box")
    .description("Shows your combination after Face ID.")
  }
}
