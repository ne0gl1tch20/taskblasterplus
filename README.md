# TaskBlasterPlus

An offline-first productivity workspace for Android and Windows.

**Architecture:** Flutter host + shared HTML/CSS/JavaScript interface + Dart application backend.

## Implemented modules

- **Tasks:** create, edit, complete, reopen, delete, search, sort, filter (All, To do, Today, Upcoming, Overdue and Completed), priority, due date/time and tags. Tasks are stored in SQLite.
- **Quiz Studio:** paste reviewer notes, generate a copyable external-AI prompt, import a versioned JSON response, validate and preview questions, save quizzes, take quizzes, grade supported formats locally and review attempts.
- **Focus:** configurable Pomodoro focus/break cycles with saved timer state and focus-session history.
- **Tools:** stopwatch with laps, persistent countdown timer and a local alarm list. Alarm alerts currently run only while the app is open; background scheduling is not enabled.
- **App lock:** optional PIN, platform secure-storage verifier, launch lock, five-minute inactivity relock and temporary lockout after repeated failed attempts. This is a privacy barrier, not database encryption. Biometric and Windows Hello unlock are not implemented.
- **Developer Settings:** debug-build-only save inspection, bridge/storage diagnostics and rollback to the snapshot made before the last workspace restore.
- **Settings:** persistent appearance preference and JSON workspace backup/restore. PIN credentials are excluded from backups.

## Verification status

Implementation is in progress. Automated validation passed: Dart formatting, Flutter analysis, 16 automated tests and bundled HTML/JavaScript validation succeeded. Android and Windows debug builds are still running in GitHub Actions. Do not treat a module as release-ready until both builds pass and platform-specific behavior is checked on real Android and Windows devices. The same HTML UI is shared between platforms.

## Development

Requires Flutter 3.44+ and Dart 3.12+.

```bash
flutter create --platforms=android,windows --project-name taskblasterplus .
flutter pub get
dart format lib test
flutter analyze
flutter test
node tool/validate_web.mjs
flutter run -d android
flutter run -d windows
```

Windows development requires Visual Studio with the Desktop development with C++ workload and the Microsoft Edge WebView2 Runtime.

## Source of truth

See [the implementation plan](docs/TASKBLASTERPLUS_PLAN.md). Update its milestone checklist only when implementation and acceptance checks are complete.
