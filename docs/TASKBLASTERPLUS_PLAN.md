# TaskBlasterPlus — Product and Implementation Plan

**Status:** Milestone 0 and module verification in progress  
**Repository:** ne0gl1tch20/taskblasterplus  
**Target platforms:** Android and Windows  
**Architecture:** Flutter host + fully HTML/CSS/JavaScript UI + Dart application backend

This document is the implementation source of truth. Update it when a product or architecture decision changes. Do not mark a feature complete until its acceptance checks and tests pass on the platforms it supports.

## 1. Product direction

TaskBlasterPlus is an offline-first productivity workspace. Tasks are the core experience, with study tools and everyday utilities available as integrated modules rather than separate apps.

The product should feel like a polished modern Android productivity app while remaining practical on Windows. The interface is authored in HTML, CSS and JavaScript. Flutter hosts the app and exposes a controlled bridge to Dart. Dart owns application logic, persistence, validation, scheduling coordination and platform services.

### Product principles

- **One UI codebase:** the same HTML/CSS/JavaScript interface is used on Android and Windows.
- **Dart is authoritative:** JavaScript presents state and sends user intents; it must not become a second source of truth for saved data or business rules.
- **Offline-first:** core tasks, quizzes, timers, settings and history work without an account or internet connection.
- **No fake functionality:** every visible control must work, be explicitly disabled with an explanation, or be omitted until implemented.
- **Privacy by default:** no mandatory account, analytics, advertising or remote AI service is required for the planned core experience.
- **Platform-aware:** Android and Windows may expose different capabilities where their operating systems impose real differences. Explain those differences in the UI.

## 2. Technical architecture

| Layer | Responsibility | Technology |
|---|---|---|
| Application host | Lifecycle, platform integration, window/app setup | Flutter |
| Android UI renderer | Load the bundled local web interface | Android WebView hosted by Flutter |
| Windows UI renderer | Load the bundled local web interface | WebView2 hosted by Flutter |
| Complete visual UI | All screens, navigation, components, styling and motion | HTML, CSS, JavaScript |
| Application backend | State, business rules, validation, persistence and module services | Dart |
| Bridge | Typed request/response events between UI and backend | JavaScript channels / platform WebView bridge |
| Persistent data | Tasks, quizzes, settings, history and module records | Local database (SQLite; evaluate Drift for typed Dart access) |
| Sensitive values | App-lock verifier and protected secrets | Platform secure storage |

### Architecture rules

1. Flutter must not recreate screens using Flutter widgets. Flutter is the host; the complete product UI is HTML.
2. Bundle the HTML, CSS, JavaScript, fonts and icons locally. The app must not need a network connection to render its interface.
3. Do not load arbitrary remote pages or execute untrusted HTML inside the privileged application WebView.
4. Expose a small, versioned bridge API. Validate every incoming message in Dart and return structured success/error responses.
5. Treat all data received from JavaScript as untrusted input. Dart validates types, ranges, identifiers, enums and permissions before changing state.
6. Keep business logic out of JavaScript. JavaScript may manage temporary presentation state, form input and animations only.
7. Keep platform-specific code behind Dart services and small native plugins where required.
8. Use the same data models and business rules on Android and Windows.
9. Add bridge contract tests so changes to either side cannot silently break communication.
10. Do not introduce Capacitor or Electron into this architecture.

### Suggested project layout

~~~text
lib/
  main.dart
  app/
    app_bootstrap.dart
    app_config.dart
  bridge/
    bridge_host.dart
    bridge_messages.dart
    bridge_registry.dart
  data/
    database/
    repositories/
    migrations/
    models/
  services/
    app_lock/
    notifications/
    alarm_scheduler/
    import_export/
    clock/
  modules/
    tasks/
    quiz/
    pomodoro/
    stopwatch/
    timer/
    alarm/
  platform/
    android/
    windows/

assets/
  web/
    index.html
    css/
    js/
    components/
    pages/
    icons/
    fonts/

docs/
  TASKBLASTERPLUS_PLAN.md
  architecture/
  decisions/
  testing/
~~~

The exact folder structure can evolve, but the host/backend/UI boundary must remain intact.

## 3. Visual system — Material 3 Expressive in HTML

Build a locally owned HTML/CSS design system based on public Material 3 and Material 3 Expressive guidance. Study official Google design documentation, Material Web documentation and public examples for interaction and layout patterns. Recreate the patterns in TaskBlasterPlus; do not scrape or copy Google's website HTML, private implementation code, branding or assets.

### Design-system requirements

- Define color roles as CSS custom properties, including surface, surface-container, primary, secondary, tertiary, outline, error and their on-colors.
- Support light and dark color schemes from the same token system.
- Use semantic typography roles and a consistent type scale.
- Build expressive but controlled shapes, rounded containers, tonal surfaces and clear visual hierarchy.
- Build reusable HTML components for buttons, icon buttons, navigation, cards, dialogs, sheets, text fields, chips, menus, tabs, snackbars, progress indicators and switches.
- Use Material Symbols or another appropriately licensed icon set. Bundle fonts locally where licensing permits.
- Include hover, focus, pressed, selected, disabled, loading and error states.
- Use small, purposeful transitions for navigation, dialogs, task changes and feedback. Respect prefers-reduced-motion.
- Provide keyboard navigation and visible focus indicators on Windows.
- Keep touch targets comfortable on phones while allowing compact desktop layouts.
- Use responsive breakpoints rather than separate platform-specific page implementations.

### Navigation concept

Use a clear primary navigation with Tasks as the default destination. Other destinations can include Quiz, Focus, Tools and Settings. On narrow screens use a bottom navigation pattern; on wider screens use a navigation rail or sidebar. Keep secondary tools discoverable without overcrowding the main task screen.

## 4. Core task manager

The task manager is the primary module and the default landing screen.

### Planned capabilities

- Create, view, edit, complete, reopen and delete tasks.
- Task title and optional notes/details.
- Due date and optional due time.
- Priority levels and categories/tags.
- Views for Today, Upcoming, All, Completed and overdue tasks.
- Search, sort and filter.
- Progress summaries and useful task statistics.
- Confirmation or undo for destructive actions where appropriate.
- Persistent local data and reliable restoration after app restart.
- Import/export and backup/restore for user-owned data.

### Task acceptance checks

- A task survives force-close and restart.
- Editing a task does not create a duplicate.
- Completing and reopening a task updates every relevant view and statistic.
- Search and filters work together and can be cleared.
- Date/time display respects the device's local timezone.
- Invalid or empty task data is rejected with understandable feedback.
- Deletion and bulk actions cannot silently destroy data.

## 5. App lock

Add an optional app lock for local privacy.

### Planned behavior

- Allow the user to enable or disable app lock in Settings.
- Support a user-created PIN/passcode. Add biometric unlock where the platform and device support it.
- Store only a secure verifier or platform-protected credential, never a plain-text PIN.
- Provide a confirmation step when creating or changing the PIN.
- Lock on app launch and optionally after a configurable inactivity period.
- Provide a deliberate relock action.
- Rate-limit repeated incorrect attempts and use a temporary increasing delay.
- Keep lock state and sensitive operations controlled by Dart, not by JavaScript-only checks.
- Never log the PIN, verifier or biometric result.
- Clearly explain recovery limitations before the user enables the lock. Do not create a hidden master PIN or claim that app lock encrypts the entire database unless database encryption is actually implemented.

### Platform notes

Use Android biometric/device authentication APIs where available. On Windows, use supported Windows Hello integration only if a maintained plugin or native implementation is available. PIN fallback must remain possible. App lock is an in-app privacy barrier; it is not a replacement for OS account security or full-disk encryption.

## 6. Developer Settings

Developer Settings are for development and troubleshooting, not ordinary users.

### Visibility and safety

- Show Developer Settings only in development/debug builds by default.
- Do not rely on a hidden tap sequence as the only security boundary. Release builds must not expose destructive developer actions.
- Display a clear development-build indicator.
- Keep developer operations separate from normal Settings.

### Save-data tools

- Inspect the current local save/database state in a readable way.
- Export the current save as JSON.
- Import or edit a JSON save through a guarded workflow.
- Validate JSON syntax, schema version, required fields, field types, identifiers, enum values and referential integrity before applying changes.
- Show a preview/diff of proposed changes.
- Require explicit confirmation before replacing live data.
- Create a backup/snapshot before applying edits.
- Provide rollback to the previous snapshot if an import fails or produces invalid state.
- Never execute imported JSON as code.
- Keep secrets, PIN verifiers and other protected credentials out of ordinary save exports.

### Developer tests and diagnostics

- Run data-model and repository validation tests.
- Run quiz parser fixture tests.
- Inspect bridge connectivity and protocol version.
- Show app version, build number, platform and database schema version.
- Provide safe reset tools for test data, with confirmation and clear scope.
- Record diagnostic errors without including private task notes or sensitive values.

### Acceptance checks

- Release builds do not expose debug-only save editing.
- Invalid JSON cannot change live data.
- A valid import creates a recoverable snapshot.
- A failed import leaves the previous save intact.
- Exported files contain the documented schema and no app-lock secrets.
- Every developer action reports success or a useful error; no silent no-ops.

## 7. Quiz and study module

The Quiz module turns a reviewer's notes, lesson contents or pasted study material into a structured quiz through a copy-and-paste AI workflow. It is part of TaskBlasterPlus, not a separate application.

### User flow

1. Open Quiz and choose **Create quiz**.
2. Paste reviewer material, lesson contents or notes into a source field.
3. Choose quiz settings such as title, question count, difficulty and supported question formats.
4. TaskBlasterPlus generates a ready-to-copy prompt. The prompt tells an external AI tool to use the pasted source as the authority, avoid unsupported facts and return the required structured format.
5. The user copies the prompt into an AI tool of their choice.
6. The user pastes the AI response back into TaskBlasterPlus.
7. Dart parses and validates the response.
8. Show a preview of the quiz, including any parsing errors or unsupported question types.
9. The user confirms and saves the quiz.
10. The user takes the quiz, reviews results and can retry it.

No AI API key, account or network connection is required by TaskBlasterPlus for this workflow. AI generation happens in the external tool chosen by the user.

### Prompt builder

The prompt builder should include:

- The exact source material pasted by the user.
- Quiz title and requested question count.
- Difficulty and language.
- Requested question types and their proportions.
- Instructions not to invent facts or use information outside the supplied source.
- Instructions to preserve key terminology, names, dates and definitions.
- Instructions to create plausible distractors and one unambiguous answer for single-answer questions.
- Instructions to include answer keys and concise explanations.
- A strict output schema and an example of the required structure.
- A final instruction to return only the requested structured output, with no surrounding commentary.

### Supported question formats

Initial formats:

- Single-choice multiple choice.
- Multiple-select questions.
- True/false.
- Short answer, with exact or accepted-answer matching where appropriate.

Later formats may include matching, ordering and fill-in-the-blank after their data models and grading rules are designed.

### Google Forms-inspired quiz behavior

Use familiar form and quiz interactions without copying Google's UI:

- Required-question behavior.
- Single-choice radio selection and multi-select checkboxes.
- Clear question numbering and progress.
- Optional sections or page breaks for longer quizzes.
- Configurable points per question.
- Answer key and feedback after submission.
- Shuffle questions and/or options when enabled.
- Quiz summary with score, correct/incorrect counts and per-question review.
- Retry behavior and attempt history.
- Draft preview before saving.

### Structured response and parser

Use a versioned JSON contract. The initial contract should include:

- schemaVersion
- title
- description
- sourceTitle (optional)
- questions[]
  - stable question ID
  - question type
  - prompt
  - options where applicable
  - correct answer value(s)
  - points
  - optional explanation/feedback
  - optional hint

Parser requirements:

- Accept only documented JSON output initially. Do not guess arbitrary prose into a quiz.
- If the AI wraps JSON in a Markdown code fence, safely extract the single JSON object and validate it.
- Reject malformed JSON and unsupported schema versions with actionable error messages.
- Validate question counts, unique IDs, option counts, answer references, type-specific fields and grading rules.
- Ensure single-choice questions have exactly one valid correct answer.
- Ensure multi-select questions have at least two valid choices and a complete answer key.
- Ensure true/false questions have one verified truth value.
- Do not silently discard malformed questions. Report the question index and reason.
- Preview the parsed quiz before saving.
- Keep parser tests with valid, invalid, partial and adversarial fixtures.

### Quiz data and grading rules

- Store the original pasted source separately from the generated quiz only when the user chooses to retain it.
- Allow the user to delete retained source material.
- Grade objective question types locally in Dart.
- For short answer, support normalized exact matching and user-defined accepted answers initially. Do not claim semantic AI grading.
- Keep attempts and scores separate from the quiz definition so editing a quiz does not corrupt historical attempts.
- Provide clear behavior when a quiz is edited after attempts exist.

### Quiz acceptance checks

- A user can paste notes, generate a prompt, copy it and return with a response without leaving the app's data intact.
- Valid structured output imports into a preview.
- Invalid or incomplete output is rejected with specific diagnostics.
- A saved quiz remains available offline.
- Each question type grades according to its documented rules.
- Results and attempt history survive restart.
- The app never claims it generated questions with an internal AI model.

## 8. Focus and utility modules

Modules should share the same design system, navigation, storage conventions and Dart service layer.

### Pomodoro / Focus

- Configurable focus duration, short break and long break.
- Start, pause, resume, skip and reset.
- Configurable cycles before a long break.
- Optional session labels linked to a task.
- Session history and focus totals.
- Clear behavior when the app is backgrounded or closed.
- Timer state must be based on timestamps/deadlines rather than assuming a periodic UI tick always runs.

### Stopwatch

- Start, pause, resume and reset.
- Lap recording with lap number, split time and elapsed time.
- Accurate elapsed-time calculation using a monotonic clock while running.
- Preserve state when navigating between modules.

### Countdown timer

- User-defined duration.
- Start, pause, resume, reset and repeat.
- Preset durations.
- Completion sound/notification where supported.
- Handle app suspension and system clock changes deliberately.

### Alarm

- Create, edit, enable, disable and delete alarms.
- One-time and repeating schedules.
- Label and sound selection where supported.
- Snooze and dismiss controls.
- Clear permission onboarding and status.
- Android scheduling must account for notification permission and exact-alarm restrictions.
- Windows support must use an available notification/background mechanism and explain its limitations. Do not promise guaranteed alarms when the OS cannot guarantee background execution.
- Reconcile scheduled alarms after reboot or app update where platform APIs permit it.

### Shared utility requirements

- Use one Dart time/scheduling service where possible.
- Persist timer/alarm configuration and required timestamps.
- Recalculate remaining time from a deadline when the UI resumes.
- Keep the UI responsive without relying on a JavaScript interval as the source of truth.
- Make sound and vibration optional and configurable.
- Explain permission requirements before requesting them.

## 9. Settings and data management

Settings should include:

- Appearance: system, light and dark.
- Optional accent/color preferences after the base design system is stable.
- App lock controls.
- Notification and sound preferences.
- Timer and focus defaults.
- Data export/import and backup/restore.
- About page with version/build information.
- Developer Settings only in eligible development builds.

All settings must persist locally and be validated by Dart.

## 10. Data model and persistence

Use a local database with explicit schema versions and migrations. SQLite is the proposed storage engine; evaluate Drift for typed Dart queries and migrations before implementation.

Initial entities:

- Task
- Category/tag
- Quiz
- QuizQuestion
- QuizAttempt
- QuizAnswer
- FocusSession
- TimerPreset
- Alarm
- AppSettings
- DeveloperSaveSnapshot (debug builds only)

Keep app-lock credentials outside normal exports. Store timestamps consistently and convert to local time for display. Define deletion and migration behavior before shipping schema changes.

## 11. Reliability, security and accessibility

- Validate all data at the Dart boundary.
- Use parameterized database operations.
- Avoid loading remote scripts in the privileged WebView.
- Restrict bridge methods to explicit allowlisted operations.
- Version the bridge protocol and return structured errors.
- Handle WebView reloads and bridge reconnection without losing committed data.
- Avoid storing secrets in HTML local storage.
- Add database migrations and backup/restore tests.
- Respect reduced-motion preferences.
- Support keyboard navigation, screen readers where practical, readable contrast and scalable text.
- Never rely on color alone to communicate priority, status or correctness.
- Make destructive actions reversible where practical.
- Keep crash/error logs free of private notes, quiz source content and app-lock secrets.

## 12. Testing and CI

Use GitHub Actions with separate **Build** and **Validate** workflows.

### Validate workflow

- Dart formatting check.
- Flutter static analysis.
- Dart unit tests for repositories, business rules, parser, timers, alarm calculations and app-lock state.
- Bridge protocol and message-validation tests.
- HTML/JavaScript linting and tests.
- Quiz parser fixtures covering valid and malformed AI responses.
- Data migration and import/export tests.
- Build Android and Windows debug targets on relevant branches and pull requests.

### Build workflow

- Trigger on pushes to the primary branch (and the explicitly configured release/debug branch policy).
- Build Android debug APK.
- Build Windows debug desktop package.
- Package Windows output with all required runtime files.
- Upload Android and Windows artifacts with a seven-day retention period.
- Publish or replace a debug-latest release only after both platform builds succeed.
- Include version, build number, commit and SHA-256 checksums in release manifests.
- Never publish a partial cross-platform release as if both builds succeeded.

### Required manual/device checks

- Android: clean install, upgrade install, offline launch, lock/unlock, notifications, timers, alarms, import/export and WebView bridge recovery.
- Windows: clean launch, keyboard navigation, window resize, lock/unlock, timers, notifications where supported, import/export and WebView2 runtime handling.
- Verify the HTML interface is the actual rendered UI on both platforms.
- Verify that the same saved data model and quiz behavior are used on both platforms.

## 13. Implementation milestones

Milestones are ordered by dependency. Do not start broad feature work before the foundation is proven.

### Milestone 0 — Repository and architecture foundation

- [ ] Establish and commit generated Flutter Android and Windows host projects.
- [x] Add bundled HTML/CSS/JavaScript assets.
- [x] Add the Android WebView and Windows WebView2 host integration code.
- [x] Define a versioned JavaScript-to-Dart bridge with request validation and a ping method.
- [ ] Prove the same HTML screen renders and completes a bridge round-trip on physical Android and Windows.
- [ ] Run and pass the Build and Validate workflows on both platforms.
- [ ] Complete local development and build documentation.

**Current implementation:** Flutter package configuration, the shared HTML landing screen, platform-specific WebView host code, bridge protocol tests and initial CI workflows have been committed. Native runner generation and actual Android/Windows builds remain unverified.

**Exit criteria:** one shared HTML screen runs on Android and Windows, can call a Dart method and display a Dart response, and both debug builds pass CI.

### Milestone 1 — HTML Material 3 Expressive design system

- [ ] Define tokens, typography, shapes, themes and responsive breakpoints.
- [ ] Implement shared HTML components and navigation.
- [ ] Add accessible interaction states and reduced-motion behavior.
- [ ] Validate phone and desktop layouts.

**Exit criteria:** the same responsive design system works in both WebViews without platform-specific duplicate screens.

### Milestone 2 — Task manager

- [ ] Verify the SQLite store, one-time legacy JSON migration and schema initialization with passing CI tests.
- [ ] Verify the SQLite task model, repository and input validation.
- [ ] Implement categories/tags and task history.
- [ ] Verify Upcoming and Overdue views, including local-date boundary behavior.
- [ ] Verify create, edit, complete, reopen and delete through the validated Dart bridge.
- [ ] Verify All, To do, Today, Upcoming, Overdue and Completed filters, search and summary counts.
- [ ] Add backup/export and restore/import.
- [ ] Verify restart persistence and platform behavior on Android and Windows.

**Current implementation:** tasks are stored in SQLite on Android and Windows. A one-time transactional importer brings forward the previous versioned JSON save and keeps that source file intact. The database has a schema version, task table, due/status index and migration marker so deleted legacy tasks are not re-imported on later launches. The UI communicates through `tasks.list`, `tasks.create`, `tasks.update`, `tasks.complete` and `tasks.delete`. Repository tests cover persistence after reopening, validation, update, completion, deletion, concurrent creates, successful legacy migration and corrupted-import safety. The HTML includes All, To do, Today, Upcoming, Overdue and Completed views. These changes are committed, but tests and platform behavior have not yet been verified by a successful CI run.

**Exit criteria:** task workflows are fully functional offline and survive restarts on both platforms.

### Milestone 3 — Settings and app lock

- [ ] Implement settings persistence.
- [ ] Implement PIN setup/change/disable and lock lifecycle.
- [ ] Add platform biometric/Windows Hello integration where supported.
- [ ] Add inactivity relock and incorrect-attempt throttling.
- [ ] Verify credentials never enter ordinary save exports.

**Exit criteria:** lock behavior is enforced by Dart/platform services and tested on supported platforms.

### Milestone 4 — Developer Settings and save tools

- [ ] Add debug-build gating.
- [ ] Add save inspection and JSON export.
- [ ] Add schema validation and import preview.
- [ ] Add snapshots and rollback.
- [ ] Add parser, bridge and data diagnostics.

**Exit criteria:** malformed edits cannot corrupt live data; release builds do not expose developer-only editing.

### Milestone 5 — Quiz module

- [ ] Implement source-material input and quiz settings.
- [ ] Implement copyable prompt generation.
- [ ] Define and document versioned quiz JSON schema.
- [ ] Implement strict parser and detailed validation errors.
- [ ] Implement preview, save, quiz-taking, grading and results.
- [ ] Add attempts, retry and history.

**Exit criteria:** the complete paste-source → copy-prompt → external-AI → paste-response → validate → preview → save → take-quiz flow works offline except for the user's external AI interaction.

### Milestone 6 — Focus and utility modules

- [ ] Pomodoro/focus sessions.
- [ ] Stopwatch and laps.
- [ ] Countdown timer and presets.
- [ ] Alarm scheduling, permissions, snooze and dismiss.
- [ ] Platform-specific behavior and limitations.

**Exit criteria:** each utility persists required state, calculates time from reliable timestamps and passes platform-specific tests.

### Milestone 7 — Hardening and release readiness

- [ ] Accessibility and responsive-layout pass.
- [ ] Data migration, backup/restore and corruption recovery tests.
- [ ] Android and Windows clean-install/upgrade testing.
- [ ] Performance and memory review.
- [ ] Security review of WebView, bridge, imports and app lock.
- [ ] Complete Build + Validate CI and debug-latest packaging.
- [ ] Update user-facing documentation and known platform limitations.

**Exit criteria:** no placeholder flows, no known data-loss defects, all advertised features work, and both platform builds and required tests pass.

## 14. Explicit non-goals for the initial release

- Mandatory user accounts or cloud sync.
- A built-in hosted AI model or required paid AI API.
- Automatic upload of reviewers, notes, tasks or quiz content.
- Advertising or analytics.
- A claim that Windows alarms are guaranteed when the app is not running.
- A Flutter-widget duplicate of the HTML interface.
- Shipping developer save-editing tools in ordinary release builds.

## 15. Definition of done

A feature is complete only when:

1. Its user-facing flow is implemented in the shared HTML UI.
2. Its business rules and persistent state are implemented in Dart.
3. Its bridge messages are validated and documented.
4. Its data survives restart where persistence is expected.
5. It has relevant automated tests and platform checks.
6. Errors, permission denial and unsupported platform behavior are handled visibly.
7. It works offline unless the feature explicitly depends on an external user action.
8. No visible control is fake, inert or a placeholder.
9. The plan's milestone checklist and any related documentation are updated.

---

**Current status (2026-11-28):** The shared HTML UI and Dart backend now include task management with managed categories and a bounded audit history; Quiz Studio with strict JSON import validation, local grading and attempt history; persisted Pomodoro focus sessions; stopwatch/laps; countdown; OS-scheduled alarms and timer notifications; PIN app lock with Android biometric and Windows Hello quick unlock; debug-only developer diagnostics; and JSON backup/restore with diff preview and rollback. Backups include categories and task history while excluding app-lock credentials and internal rollback snapshots.

**Platform implementation:** Android notification permissions, exact-alarm fallback, boot rescheduling and biometric host configuration are applied to the generated runner in CI. Windows scheduled notifications require the signed MSIX package so pending alerts can be cancelled; CI produces a development-signed MSIX and its public certificate. The ZIP debug build intentionally does not enable Windows scheduled notifications.

**Remaining verification:** CI formatting, analysis, tests, APK build, Windows build/MSIX packaging and bundled HTML validation must all pass on the final commit. Real-device checks for Android biometric unlock, notification delivery/reboot behavior and Windows Hello/MSIX notification delivery remain pending. The app lock is a privacy barrier, not database encryption. Keep platform acceptance checkboxes open until those checks pass.

**Known limitations and remaining verification:** the feature list above is the current implemented scope, not a claim that every platform acceptance check has passed. The app lock is a privacy barrier, not database encryption. Windows scheduled notifications require the signed MSIX package; the ZIP debug build does not have package identity. Real Android biometric/notification behavior, Windows Hello/MSIX notification behavior, clean-install and upgrade behavior still need manual verification. Stable update publishing and production signing are not configured. Keep milestone checkboxes open until automated and platform acceptance checks pass.


## 18. Post-install feedback — 2026-11-28

- Default appearance is **System default**. The HTML interface must follow the Android/Windows system color preference at startup and respond when the system preference changes. Explicit Light and Dark selections remain persistent overrides.
- The workspace connection indicator must verify the native Dart bridge with `app.ping` before reporting a connected/saved state. A failed ping must be reported as **Disconnected** with a useful diagnostic rather than being confused with a storage failure.
- Acceptance checks: fresh install follows the OS theme; changing the OS theme updates the UI while System default is selected; Light/Dark overrides remain stable; bridge ping succeeds before the UI reports connected; bridge failure produces a clear diagnostic and does not imply that internet access is required.


## 19. Update channels — 2026-12-06

**Implemented:** Settings now exposes a manual update check through the Dart bridge. `UpdateService` reads the installed package version, chooses its channel from Flutter's actual build mode, queries GitHub Releases, compares semantic versions and selects a platform-specific HTTPS asset when present. The user explicitly opens the download; the app does not silently install or replace itself.

- Debug builds only consider prereleases tagged `debug-vMAJOR.MINOR.PATCH`.
- Release builds only consider stable releases tagged `vMAJOR.MINOR.PATCH`.
- Debug assets: `taskblasterplus-android-debug.apk` and `taskblasterplus-windows-debug.zip`.
- Stable assets: `taskblasterplus-android-release.apk` and `taskblasterplus-windows-release.msix`.
- A manual **Publish Debug Preview** workflow builds both debug targets and publishes a prerelease only after both jobs succeed.
- Invalid release tags are ignored. Network failures are surfaced to the user and do not affect offline app use.
- Version comparison has automated unit tests. CI must still pass on the final commit, and actual update installation must be manually verified on Android and Windows.
- Stable release signing and publishing remain manual until production signing credentials and upgrade-install checks are configured. Do not distribute unsigned or development-signed binaries as production releases.

**Acceptance checks still required:** run the debug-preview publishing workflow with a test version; confirm debug installs discover only that prerelease; confirm a release-mode build discovers only stable releases; verify the platform asset link; test Android APK upgrade signature continuity; test Windows MSIX upgrade identity/signature continuity; verify no-update, missing-asset, rate-limit and offline error states.


**Updater hardening addendum (2026-12-06):** Android runner generation now adds `android.permission.INTERNET` to the main manifest so the opt-in updater also works in release builds. Build and Validate workflows cancel stale runs on newer commits to avoid wasting CI capacity. The final commit's CI status is tracked separately; do not infer success from an earlier commit.

## 20. Updater and Focus polish — 2026-12-06

- Added direct tests for debug/stable release isolation, draft release rejection, strict semantic-version tags and Android/Windows package-name selection.
- Update discovery now examines up to 100 releases, excludes drafts and rejects prerelease suffixes for stable tags. The version parser accepts Flutter build metadata (for example `0.1.0+12`) but compares the three numeric version components.
- Debug preview publishing stamps both platform builds with the requested `MAJOR.MINOR.PATCH` and the same GitHub Actions run number. This is necessary because the updater compares the installed package version against the release tag; without stamping, an installed preview could repeatedly offer itself.
- Focus now has a responsive animated circular progress ring, a visible Focus/Break label and a persisted total duration so the ring remains correct after pause, resume and app restart. Reduced-motion preferences continue to disable CSS animation and transitions.
- The updater remains manual and download-only. It does not silently install packages. Stable production signing and in-place upgrade checks remain open.
