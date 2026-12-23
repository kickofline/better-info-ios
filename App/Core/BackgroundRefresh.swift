import BackgroundTasks
import UIKit

/// iOS decides when this really runs, and may skip it for days if the app isn't used.
enum BackgroundRefresh {
  static let id = "com.drewdettmer.betterinfo.refresh"

  static func schedule(for model: AppModel) {
    guard let date = Alerts.shared.nextWake(isPostingGrades: model.isPostingGrades) else { return BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id) }
    let request = BGAppRefreshTaskRequest(identifier: id)
    request.earliestBeginDate = date
    try? BGTaskScheduler.shared.submit(request)
  }

  static func run(_ model: AppModel) async {
    schedule(for: model)
    await Alerts.shared.sync()
    // The saved sign-in can only be read while the phone is unlocked.
    if UIApplication.shared.isProtectedDataAvailable { await model.checkGrades(maxAge: 1800) }
  }
}
