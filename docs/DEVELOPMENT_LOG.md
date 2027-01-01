# Development log

## Environment (1 January 2027)

Windows 11, Flutter 3.38.3, Dart 3.10.1, Android SDK 36, JDK 17. No phone and no emulator were connected.

## Decisions

- **iOS removed.** The project owner chose Android only for version 1.
- **Speech check in Kotlin.** `speech_to_text` falls back to the default, possibly online, recogniser when no offline one exists. `MainActivity.kt` checks first, so audio never leaves the phone without consent.
- **Android OAuth client only.** Authorisation is granted to package and signing key. No web client, client secret or rebuild is needed.
- **Three-way comparison.** `sync_metadata` remembers the version both sides last agreed on. Hand edits in the sheet are recognised this way.
- **Deleted text is erased**, on the phone and in the sheet. Only the marker stays.
- **No R8 shrinking** in release builds, to avoid failures in plugins that use reflection.

## Problems found and fixed

- Restoring a deleted statement left it deleted: Drift skips null columns when a row object is upserted. All columns are now written explicitly.
- `build_runner` cannot compile ahead of time with build hooks: use `--force-jit`.
- Build hooks fail in very long Windows paths: keep the project path short.

## Test results

| Check | Result |
|---|---|
| `dart analyze` | No issues |
| `flutter test` | 111 passed (version 2.0.0) |
| `flutter build apk --debug` | Built, 184 MB. Package, permissions, SQLite libraries and signature inspected |
| `flutter build apk --release` | Built, 68 MB, signed with the debug key. Not installed on a device |

Covered by automated tests: database rules, persistence, upgrade, tombstones, search; all screens including large text, landscape, tablet and dark theme; drafts; midnight; voice flow and its errors; reminder planning, daylight saving and time zones; PIN; all export and restore formats; sync between two simulated phones, offline queue, retries, lost answers, expired tokens, conflicts, malformed rows, disconnecting and reconnecting.

## Version 2.0.0 (2 January 2027)

- Statements for any earlier day, by typing or voice, from the calendar or the **+** button. Future days are not offered.
- First installation on a phone (Android 13). The app starts. Google sign-in opened and returned without access, as expected while no OAuth client exists.
- Sign-in errors name the missing Google setup. A token request that fails for an unclear reason is retried later.

## Version 2.1.0 (2 January 2027)

- **Reconnect Google** button on Today and in Settings, shown only when Google has ended the access.

## Not tested

These parts need a real phone or a real Google project. Tests use stand-ins for them.

- [x] Starting the app on a phone (reported by the owner)
- [ ] `integration_test` on a phone
- [ ] Real speech recognition in English and Hindi, and offline in flight mode
- [ ] Delivery of a reminder, also after a restart of the phone
- [ ] Real Google sign-in and a real spreadsheet (the test server imitates the API)
- [ ] Real fingerprint prompt, file picker and permission dialogs
