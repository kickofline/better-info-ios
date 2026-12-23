# Better INFO for iPhone

A native iPhone app for INFO (`info.obu.edu`), Ouachita Baptist University's student portal. It is the phone version of the [Better INFO browser extension](https://github.com/kickofline/better-info).

This is an unofficial student project. OBU doesn't make, endorse or support it, and OBU's name and shield belong to the university.

| Today | Schedule | Log hours | Courses |
| --- | --- | --- | --- |
| ![Today](docs/today.png) | ![Schedule](docs/schedule.png) | ![Log hours](docs/log-hours.png) | ![Courses](docs/courses.png) |

The screenshots use made-up data.

## What it does

- **Today:** your next class and room, unpaid work-study hours, PO box and Wi-Fi password.
- **Schedule:** a week view, a list, and a calendar file you can share.
- **Hours:** log, edit and delete work-study hours by start and end time or by total. It warns you about a second entry on the same day.
- **Courses:** search every section, filter by open seats or by what fits your schedule, and save sections to compare.
- **More:** PO box combination with dial directions, Wi-Fi QR code, housing, chapel, grades with a what-if GPA, transcript, degree plans, arts and honors, account balance, pre-bill and the job board. Every other INFO page opens inside the app, already signed in.

Pages you have opened stay readable offline.

## Your password and data

- The app talks only to `info.obu.edu`. There is no other server and no analytics.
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

INFO has no API, so the app reads its web pages.

- `InfoKit/` turns INFO's HTML into Swift types. It has no UI and no networking.
- `App/Core/` handles the session, saved pages and payroll changes. INFO's browser check blocks `URLSession`, so every request runs through one hidden `WKWebView`. If the check ever needs a person, the app shows it.
- `App/Features/` has one folder for each part of the app.
- `mock/` is the stand-in server used for development and tests.

## License

[MIT](LICENSE)
