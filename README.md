# TaskBlasterPlus

An offline-first productivity workspace for Android and Windows.

**Architecture:** Flutter host + shared HTML/CSS/JavaScript interface + Dart application backend.

## Project status

The initial Flutter host and shared WebView UI scaffold are committed. The first task-manager flow is now implemented: create, edit, complete, reopen, delete, search, filters (All, To do, Today, Upcoming, Overdue and Completed), priority and due dates. Repository writes are serialized to prevent concurrent requests from losing updates. Dart stores tasks in SQLite on Android and Windows. The previous versioned JSON save is imported transactionally once and retained as a recovery copy.

Automated SQLite repository tests cover persistence, concurrent writes, legacy JSON migration and corrupted-import safety, but have not yet been confirmed by a successful CI run. Categories, task history, backup/restore, Android/Windows runner generation and real device/desktop verification are still pending. Quiz, app lock and focus utilities are planned, not implemented.

## Development

Requires Flutter 3.44+ and Dart 3.12+.

```bash
flutter create --platforms=android,windows --project-name taskblasterplus .
flutter pub get
flutter test
flutter analyze
flutter run -d android
flutter run -d windows
```

Windows development requires Visual Studio with the Desktop development with C++ workload and the Microsoft Edge WebView2 Runtime.

## Source of truth

See [the implementation plan](docs/TASKBLASTERPLUS_PLAN.md). Update its milestone checklist only when implementation and acceptance checks are complete.
