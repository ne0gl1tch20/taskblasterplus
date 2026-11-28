# TaskBlasterPlus

An offline-first productivity workspace for Android and Windows.

**Architecture:** Flutter host + shared HTML/CSS/JavaScript interface + Dart application backend.

## Project status

Milestone 0 is in progress. The repository contains the initial Flutter package, shared HTML landing screen, Android WebView and Windows WebView2 host paths, a versioned bridge ping, bridge protocol tests and starter GitHub Actions workflows.

The native Android/Windows runner folders and actual platform builds still need to be generated and verified. Tasks, quizzes, app lock and utilities are planned, not implemented yet.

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

Windows development also requires Visual Studio with the Desktop development with C++ workload and the Microsoft Edge WebView2 Runtime.

## Source of truth

See [the implementation plan](docs/TASKBLASTERPLUS_PLAN.md). Update its milestone checklist when implementation and acceptance checks are complete.
