# Better INFO for iPhone

A native iPhone app for INFO (`info.obu.edu`), Ouachita Baptist University's student portal. It is the phone version of the [Better INFO browser extension](https://github.com/kickofline/better-info).

This is an unofficial student project. OBU doesn't make, endorse or support it, and OBU's name and shield belong to the university.

| Today | Schedule | Log hours | Courses | Dining | Widgets |
| --- | --- | --- | --- | --- | --- |
| ![Today](docs/today.png) | ![Schedule](docs/schedule.png) | ![Log hours](docs/log-hours.png) | ![Courses](docs/courses.png) | ![Dining](docs/dining.png) | ![Widgets](docs/widgets.png) |

The screenshots use made-up data.

## What it does

- **Today:** your next class and room, chapel seat, work study, PO box and Wi-Fi password.
- **Schedule:** a day view with your free time, a week view, a list, and a calendar file you can share. Mark breaks and holidays as days off, because INFO doesn't list them.
- **Class countdown (optional):** a notification 15 minutes before class, then a Live Activity that counts down to the start and to the end.
- **Finals:** when each final is, worked out from the class's time slot and OBU's exam schedule.
- **Final grades (optional):** a notification when one posts. It names the class, never the grade.
- **Hours:** for students with a work-study job. Log, edit and delete work-study hours by start and end time or by total. See what's waiting for sign-off, your supervisor or payroll. If INFO never confirms a change, the app keeps it at the top until you've checked it.
- **Shift timer:** start and end a shift from the app, a widget, Control Center or the Lock Screen. Ending one only fills in the form. Nothing goes to INFO until you add it.
- **Dining (optional):** your Flex Bucks balance, what you can still spend this week, meals and recent purchases, through [stu.exposed](https://stu.exposed).
- **Widgets:** next class, work study, Flex Bucks and Flex Bucks left this week.
- **Courses:** search every section, filter by open seats or by what fits your schedule, and save sections to compare.
- **More:** PO box combination with dial directions, Wi-Fi QR code, housing, chapel, grades with a what-if GPA, transcript, degree plans, arts engagement, account balance, pre-bill and the job board. Every other INFO page opens inside the app, already signed in.

Pages you have opened stay readable offline. You pick which screens sit in the tab bar.

## Your password and data

- The app talks only to `info.obu.edu`, apart from error reports and Dining, both below. There are no analytics.
- Error reports go to stu.exposed when INFO changes a page and the app can't read it. They hold the page's name, what wasn't found, the app and iOS versions, and the size of the page's tables. They hold nothing about you. You can turn them off in Settings.
- Dining uses stu.exposed, from the same developer. Connecting signs in to INFO again and sends stu.exposed your INFO username with a statement from Apple that the request came from this app. It never sends your password. If you already share your Flex Bucks with stu.exposed, it uses that. If you don't, the app opens the Flex Bucks guest page and fills in an address for you to add. Disconnecting or signing out makes stu.exposed forget the phone.
- Widgets can read your schedule, hour totals, shift and Flex Bucks. They can't read your INFO password, PO box combination or Wi-Fi password.
- "Keep me signed in" saves your password in the iPhone's Keychain. It stays on that phone, never syncs, and can be read only while the phone is unlocked. If INFO refuses the saved password, the app deletes it and asks you again.
- Saved pages are encrypted while the phone is locked, left out of backups, and removed when you sign out.
- You can require Face ID to open the app.
- Reading is automatic, changing is not. Work-study changes go out only when you confirm them. The app sends each one once, then reads your list again to check it.

## Building it

You need Xcode 27, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and Node 20 or newer. The app runs on iOS 26 and later.

```bash
xcodegen generate
node mock/server.mjs     # a stand-in for INFO with made-up data
open BetterINFO.xcodeproj
```

Debug builds use the mock server at `http://localhost:4173`. Sign in as `student` with the password `tiger`. Please don't test unfinished changes against the real INFO, because it holds real payroll records.

| Command | What it checks |
| --- | --- |
| `cd InfoKit && swift test` | Page parsers and schedule, GPA and hours logic |
| `scripts/test.sh` | Sign-in, session renewal, hours and course loading against the mock |
| `scripts/walkthrough.sh light` | Taps through the whole app and saves a screenshot of every screen |

## How it works

INFO has no API, so the app reads its web pages. INFO changes them without notice. When one stops making sense, that page fails as a whole: the app keeps its last good copy, says so, and links to the page on INFO. The other screens carry on.

Exam times are a table in `InfoKit/Sources/InfoKit/Logic/Finals.swift`. Add the new one each semester when OBU posts it.

- `InfoKit/` turns INFO's HTML into Swift types. It has no UI and no networking.
- `App/Core/` handles the session, saved pages and payroll changes. INFO's browser check blocks `URLSession`, so every request runs through one hidden `WKWebView`. If the check ever needs a person, the app shows it.
- `App/Features/` has one folder for each part of the app.
- `Widgets/` has the widgets, the Live Activities and the Control Center buttons. `Shared/` is the code they use together with the app.
- `mock/` is the stand-in server used for development and tests.

## License

[MIT](LICENSE)
