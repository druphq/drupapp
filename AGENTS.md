# Drup app

The Flutter app for Drup: airport rides, shared rides and deliveries, with a rider mode and a driver mode in one app. The backend is the sibling repo `../drup-api` (Express, Socket.IO, MongoDB).

## Stack

- **Language / Runtime**: Dart (SDK `^3.9.2`), Flutter, Android first (iOS builds exist but are not released)
- **Framework**: Flutter with Riverpod 2 (`StateNotifierProvider` for state, plain `Provider` for services in `lib/di/`) and go_router (`lib/router/app_router.dart`)
- **Key dependencies**: dio (`lib/network/dio_client.dart`), socket_io_client (`lib/network/socket_client.dart`), Firebase (auth, messaging for push), google_maps_flutter with geolocator, shorebird_code_push, flutter_dotenv
- **Package manager**: `flutter pub` (pub.dev)

## Build approach

Tracer Bullet (each feature built end to end and working, then thickened one strand at a time). Matches `../drup-api`; no scope file sets it here.

## Commands

```bash
flutter pub get
adb reverse tcp:3000 tcp:3000   # lets a USB phone reach a local drup-api on this Mac
flutter run                     # keep one session running; hot reload instead of rebuilding
flutter analyze lib test
flutter test                    # or: flutter test test/<folder>/<file>_test.dart
shorebird release android       # a new native build (new plugins or manifest changes)
shorebird patch android         # Dart only changes over the air to the latest release
```

## Specs

Stored in `docs/specs/NNNN-title/` (`index.md` to build from, `rationale.md` for the why, `verify.md` for checks). There is no `docs/scope/`. Older specs live in `../drup logistic/docs/specs/` and their numbers overlap with this repo's: code citing `spec 0010` (ad slots) or `spec 0011` (dark mode) means that repo. Cite as `spec 0007, AC-12`; when a number could mean either repo, say which (`drupapp spec 0007`).

## Rules

- Feature code lives in `lib/features/<feature>/{model,provider,repository,ui}`; files are `snake_case` with a role suffix (`ride_notifier.dart`, `ride_repository.dart`, `*_screen.dart`, `*_sheet.dart`).
- Every error a person sees is plain words. Server errors are translated in one place (`ErrorInterceptor` into `ApiException`); screens show `plainErrorMessage` / `plainServerMessage`, never raw server text.
- Colours come from `context.colors` (`lib/theme/app_colors.dart`); `FixedColors` only for surfaces that must not follow dark mode. Spacing and durations come from `lib/resources/app_dimen.dart` and `gap`.
- Honour reduced motion with `prefersLessMotion(context)` (`lib/core/animation/reduce_motion.dart`) for every animation.
- Ask for a device permission through `showPermissionExplainer` (`lib/core/widgets/permission_explainer_sheet.dart`) before the system prompt.
- Admin feature switches are read fresh from `/config/app` through `AppConfigRepository` and fail closed (hidden) while loading or on error.
- Tests use `flutter_test` (plus `fake_async`), with providers overridden through `ProviderScope(overrides: …)`; fakes live in each test file.

## Git

- integration: on
- commit: straight to `main`, no feature branches
- style: Conventional Commits with a scope, citing the spec (`fix(driver): … (spec 0007)`)

## Gotchas

- `.env` is git ignored but bundled into the app as an asset (`pubspec.yaml`); `API_BASE_URL` is force unwrapped in `dio_client.dart`, so a missing key crashes on launch. Point it at the live API before a release build, at the local one for development.
- Release builds are signed with the debug key (`android/app/build.gradle*`), and Shorebird can only patch Dart: a new plugin or an `AndroidManifest.xml` change needs a full `shorebird release`.
- Open bugs and a code audit are tracked in `docs/known-issues.md`; reviews in `docs/reviews/`.

## Agent skills

- [flutter-apply-architecture-best-practices](.claude/skills/flutter-apply-architecture-best-practices/): `flutter/agent-plugins`, layering UI, logic and data
- [flutter-add-widget-test](.claude/skills/flutter-add-widget-test/): `flutter/agent-plugins`, widget tests with `WidgetTester`
- [flutter-add-integration-test](.claude/skills/flutter-add-integration-test/): `flutter/agent-plugins`, integration tests
- [dart-add-unit-test](.claude/skills/dart-add-unit-test/): `flutter/agent-plugins`, unit tests with `package:test`
- [dart-generate-test-mocks](.claude/skills/dart-generate-test-mocks/): `flutter/agent-plugins`, mocks for external services
- [flutter-setup-declarative-routing](.claude/skills/flutter-setup-declarative-routing/): `flutter/agent-plugins`, go_router setup
- Also installed from `flutter/agent-plugins` in `.claude/skills/`: dart-run-static-analysis, flutter-fix-layout-issues, flutter-use-http-package (the app uses dio), flutter-add-widget-preview, flutter-build-responsive-layout, flutter-implement-json-serialization, flutter-setup-localization, dart-fix-runtime-errors, dart-resolve-package-conflicts, dart-collect-coverage, dart-use-pattern-matching, dart-use-primary-constructors, dart-write-documentation, dart-use-path-package, dart-use-doc-examples, dart-migrate-to-checks-package, dart-build-cli-app, dart-setup-ffi-assets, dart-use-ffigen

MCP servers: Dart and Flutter MCP server (recommended, docs.flutter.dev/ai/mcp-server), Firebase `npx firebase-tools@latest mcp` (connected)

## Context files

- [lib/network/AGENTS.md](lib/network/AGENTS.md): the dio client, interceptors, token refresh, error translation and the socket client

_Drafted by /audit from the repo, worth a quick human pass. Edit freely: once a line stops matching this draft, later runs treat it as curated and will flag rather than overwrite it._
