# TaskBlasterPlus

An offline-first productivity workspace for Android and Windows.

**Architecture:** Flutter host + shared HTML/CSS/JavaScript interface + Dart application backend.

## Modules

- **Tasks:** SQLite-backed task CRUD, priorities, due dates and times, tags, managed categories, search, sorting, filters, progress and task history (up to 2,000 audit entries).
- **Quiz Studio:** paste reviewer notes, generate a copyable external-AI prompt, import versioned JSON, validate and preview questions, save quizzes, take quizzes, grade supported formats locally and review attempts.
- **Focus:** configurable Pomodoro focus/break cycles with saved timer state, a responsive animated progress ring, session statistics and recent history, plus OS timer notifications.
- **Tools:** stopwatch with laps, persistent countdown and alarms. Alarms support once, daily and weekdays, plus in-app Snooze 5 min, Dismiss and Delete controls. Android schedules notifications through the OS, requests notification/exact-alarm permission and falls back to inexact timing when exact access is denied. Windows uses scheduled one-shot notifications refreshed over a rolling 14-day horizon whenever the app opens.
- **App lock:** optional PIN stored as a platform secure-storage verifier, launch lock, five-minute inactivity relock, temporary lockout after repeated failed attempts, Android biometric unlock and Windows Hello. The app lock is a privacy barrier, not database encryption.
- **Developer Settings:** debug-build-only save inspection, bridge/storage diagnostics and rollback to the snapshot made before the last workspace restore.
- **Settings and backups:** persistent appearance preference, JSON backup/restore, diff preview before restore and rollback. Backups include tasks, categories, module documents and task history; PIN credentials and internal rollback snapshots are excluded.

## Update channels

Settings includes a manual **Check for updates** action. The channel is selected from the actual Flutter build mode, not a user-editable preference:

- Debug builds inspect GitHub prereleases tagged `debug-vMAJOR.MINOR.PATCH`.
- Release builds inspect the latest stable GitHub release tagged `vMAJOR.MINOR.PATCH`.
- Debug builds never select stable releases, and release builds never select prereleases.
- The updater selects the current platform's expected asset name and opens its HTTPS download URL. If the asset is absent, it opens the release page instead.
- Update checks are optional and do not affect offline app use. No background polling or silent installation occurs.

### Publishing a debug preview

Run **Actions → Publish Debug Preview → Run workflow** and enter a semantic version such as `0.1.1`. The workflow stamps both packages with the supplied semantic version and a shared CI build number, builds both platforms, then publishes a prerelease with these assets:

- `taskblasterplus-android-debug.apk`
- `taskblasterplus-windows-debug.zip`

Stable release publishing remains a deliberate release process. Publish a stable GitHub release with tag `vMAJOR.MINOR.PATCH` and platform assets named `taskblasterplus-android-release.apk` and `taskblasterplus-windows-release.msix`. Production signing and upgrade-install verification must be completed before distributing stable binaries. The updater only opens a download; the operating system handles installation and confirmation. CI-generated Android debug APKs use the runner's debug signing identity, so they are preview builds and are not guaranteed to upgrade a locally built APK. Keep a backup before testing preview installs. Stable APKs/MSIX packages must retain the same production signing identity across versions for in-place upgrades.

## Platform notes

- Android minimum SDK is 24. The build setup enables Java 17 core-library desugaring and registers scheduled-notification boot receivers. Allow notifications in Android settings. Exact alarms may require a separate system permission; inexact scheduling is used when exact access is denied.
- Windows scheduled notifications and reliable cancellation require the signed MSIX package because Windows notification cancellation needs package identity. The ZIP debug build does not schedule Windows notifications.
- The Windows MSIX is signed with a temporary self-signed development certificate. Install the accompanying `TaskBlasterPlus.cer` into the Current User **Trusted People** certificate store before installing the MSIX. This is a development certificate, not a public release signature.
- Windows recurring alarms are scheduled as individual one-shot notifications for the next 14 days and are refreshed when the app is opened. Windows/Android notification delivery remains subject to OS notification settings and power-management policies.

## Verification status

The update-channel filter, version parser, platform asset selection and build-version stamper are covered by CI checks. Android/Windows builds and device-level checks must still pass before distribution. Do not treat the app as release-ready until actual Android biometric/notification behavior, Windows Hello/MSIX notification behavior, clean-install and upgrade behavior are manually verified. Real Android biometric/notification behavior and Windows Hello/MSIX notification behavior still require manual device verification.

## Development

Requires Flutter 3.44+ and Dart 3.12+.

```bash
flutter create --platforms=android,windows --project-name taskblasterplus .
flutter pub get
python -m py_compile tool/prepare_android.py
dart format lib test
flutter analyze
flutter test
node tool/validate_web.mjs
flutter run -d android
flutter run -d windows
```

Windows development requires Visual Studio with the Desktop development with C++ workload and the Microsoft Edge WebView2 Runtime. The CI Windows workflow also creates a signed MSIX and its public certificate.

## Source of truth

See [the implementation plan](docs/TASKBLASTERPLUS_PLAN.md). Update milestone checkboxes only when implementation and acceptance checks are complete.
