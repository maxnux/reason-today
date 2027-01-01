# Reason Today

*One day. One statement. Your own reason.*

A private Android journal that asks one question a day, "What's the reason today?", and keeps one statement for each date. Everything is stored on the phone. An online backup to your own Google Spreadsheet is optional.

Current version: **2.1.0**, Android only (Android 7.0 or newer). An iPhone version was set aside.

**New in 2.1.0**

- If Google ends the access, Today and Settings show a **Reconnect Google** button. Statements written meanwhile are sent afterwards.

**New in 2.0.0**

- Statements can be added for any earlier day: use **+** in History, or tap an empty day in the calendar. Future days stay closed.
- A refused Google connection is explained in a window that stays open.

- [Google Sheets setup](docs/GOOGLE_SETUP.md)
- [Development log, test results and what is untested](docs/DEVELOPMENT_LOG.md)

## Install on a phone

1. Copy `app-release.apk` to the phone, for example by USB cable.
2. Open it and allow installation from this source when Android asks.
3. On first start, allow notifications if you want the daily reminder.

Updates install over the old version and keep the journal, as long as they are signed with the same key. Uninstalling the app erases the journal, so make a backup first.

## Build

Needed: Flutter 3.38.3 or newer stable, Android SDK 36, and JDK 17 (Gradle 8.14 does not run on Java 25).

**Keep the project in a short folder path**, such as `C:\dev\reason_today`. Windows build tools fail on very long paths.

```powershell
$env:JAVA_HOME = 'C:\Program Files\Eclipse Adoptium\jdk-17.0.17.10-hotspot'
flutter pub get
dart run build_runner build --force-jit   # only after changing database tables
flutter test
flutter build apk --debug
flutter build apk --release
```

The APKs are written to `build/app/outputs/flutter-apk/`. With a phone connected, `flutter test integration_test` runs a test on it. Use a phone without a journal, because the test replaces today's statement.

### Your own signing key

Without `android/key.properties`, release builds are signed with the debug key of this computer. If that key is lost, later versions cannot be installed as updates. For lasting use, create your own key and keep a copy of it somewhere safe:

```powershell
& "$env:JAVA_HOME\bin\keytool" -genkey -v -keystore reason-today.jks -keyalg RSA -keysize 2048 -validity 10000 -alias reason
```

Then create `android/key.properties`, which Git ignores:

```properties
storeFile=C:/path/to/reason-today.jks
storePassword=...
keyAlias=reason
keyPassword=...
```

Do this **before** connecting Google and before collecting many statements: a different key means a different SHA-1 for Google, and the app has to be reinstalled.

## Permissions

| Permission | Why |
|---|---|
| Microphone | Voice input. Asked when you first use it. |
| Notifications | The daily reminder. |
| Exact alarms | Optional, for a reminder on the minute. |
| Run at startup | Android forgets reminders on restart; this restores them. |
| Biometrics | Optional unlocking by fingerprint or face. |
| Internet | Google Sheets only, if you connect it. |

## How it behaves

**Storage.** The journal is the SQLite file `reason_today.sqlite` in the app's private files directory. Android's automatic cloud backup is turned off, so no copy is made without you.

**Offline.** Everything except Google Sheets works without internet. Changes wait in a queue in the database and are sent later.

**Reminders.** The next 60 days are scheduled one by one, at 9:00 PM by default. Today's reminder is removed once you have written. Limits:

- If the app is not opened for 60 days, reminders stop until it is opened again.
- Without the exact alarm permission, Android may deliver a reminder late.
- After travelling to another time zone, reminders are corrected the next time the app is opened.
- Some manufacturers stop background alarms. If reminders do not arrive, exclude Reason Today from battery optimisation.

**Voice.** Android's own speech recognition is used. Audio is never stored by the app.

- Offline recognition needs Android 12 or newer and the language installed on the phone. On Android 13 or newer, the app can ask Android to download it.
- If a language is not available offline, nothing is recorded until you allow online recognition. Audio may then go to the speech service of the phone, usually Google's.
- One language is recognised at a time. Hinglish is **not** a supported language: the Hindi setting usually writes English words in Devanagari, and the English setting may misread Hindi. Correct the text before saving.
- On Android 12 the app cannot check which languages are installed. If one is missing, recognition ends with an error and nothing is sent.

**PIN.** Only a salted hash is stored, protected by the Android Keystore. Wrong attempts are slowed down. A forgotten PIN cannot be recovered. The PIN protects the app's screen; the database file itself is not encrypted beyond Android's own storage encryption.

## Backup and restore

| Way | Contents | Can be restored |
|---|---|---|
| Back up to a file (`.sqlite`) | Whole journal | Yes |
| Export JSON | Whole journal | Yes |
| Export CSV, TXT | Statements for reading elsewhere | No |
| Google Sheets | Whole journal | Yes, on any phone |

Restoring shows first what the file contains. It adds missing days and never deletes anything. Days with a different text are replaced only if you tick the box.

On a new phone: install the app, connect the same Google account, paste the same spreadsheet link, and choose *Import* or *Merge both*.

## How syncing works

The phone is always the primary copy. A sync runs at startup, after saving, when the connection returns, and on *Sync Now*. Failed attempts are repeated after 30 seconds, then at doubling intervals up to 30 minutes, while the app is open. There is no syncing in the background.

Records are matched by Record ID, never by row number. Rows may be sorted freely. Every upload is read back before it counts as done.

**Conflict rule**

1. Equal content is in sync.
2. Otherwise the version with the later *Updated At* wins. A deletion is a version like any other.
3. A cell edited by hand in the sheet, without touching *Updated At*, is accepted if the phone has not changed that record since the last sync.
4. Everything else is shown under *Needs your decision*, with both texts: equal timestamps with different text, a hand edit together with an edit on the phone, or two different statements for one day from two phones. Nothing is overwritten until you choose.
5. *Created At* never changes.

Timestamps come from the phones, so a phone with a wrong clock can win or lose unfairly.

Deleting a statement erases its text and leaves a marker with the date of deletion, here and in the sheet. Without it, the other phone would bring the statement back. Deleting a whole row in the sheet does not delete the statement; it is uploaded again. To delete from the sheet, enter a time such as `2026-03-01T12:00:00Z` in *Deleted At*.

## Code

```
lib/
  app/             routes, theme, lifecycle
  core/            clock, errors, dependency injection, platform gateways
  data/            Drift tables, migrations, journal and settings repositories
  features/
    today/ history/ settings/ speech/ notifications/
    sync/          planner (pure rules), store (transactions), service, controller
    google_sheets/ sign-in, REST client, row encoding
```

The journal knows nothing about Google. It records changes in `sync_metadata`, and the sync feature picks them up from there.

Two deliberate differences from the specification:

- The unique index on `entry_date` covers active records only. Otherwise the marker of a deleted statement would block its day for good.
- The daily reminder is a series of single reminders, because a repeating one cannot be skipped on days that are already written.

To change the database, raise `schemaVersion` in `app_database.dart` and add a step to `upgradeSteps`. Analytics in a later version can read `daily_entries` as it is.

## Dependencies

Drift and sqlite3 (database), Riverpod (state), GoRouter (navigation), flutter_local_notifications, timezone and flutter_timezone (reminders), speech_to_text (voice), google_sign_in and http (Google Sheets), flutter_secure_storage, local_auth and crypto (PIN), file_picker (export and restore), connectivity_plus, intl, uuid, path and path_provider.

Riverpod stays at 2.6 because version 3 could not be resolved together with the other packages on Flutter 3.38.3.

## Troubleshooting

| Problem | Try |
|---|---|
| "Google did not give access" or "Google refused the connection" | The one-time Google setup is missing, or the package name or SHA-1 of the Android OAuth client does not match. See the Google guide. |
| "This Google account cannot edit the spreadsheet…" | Enable the Google Sheets API, or open the sheet with the connected account. |
| "Google access has ended" every week | The Google project is still in *Testing*. See the Google guide. |
| Voice says it cannot recognise a language offline | Download the language, or allow online recognition. |
| Build fails with "path" or "canonicalize" errors | Move the project to a shorter path. |
| Gradle reports an unsupported class file version | Set `JAVA_HOME` to JDK 17. |
