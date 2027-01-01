import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reason_today/data/models/journal_record.dart';
import 'package:reason_today/features/google_sheets/authentication/google_auth_service.dart';
import 'package:reason_today/features/settings/presentation/lock_screen.dart';
import 'package:reason_today/features/settings/services/app_lock.dart';

import '../support/app_harness.dart';

const _link =
    'https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKlMnOpQrStUvWxYz012/edit';

void main() {
  Future<void> tap(WidgetTester tester, String text) async {
    final target = find.text(text).last;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> scrollTo(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(
      find.text(text),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
  }

  Future<void> openSettings(WidgetTester tester, AppHarness app) async {
    await app.launch(tester);
    await tap(tester, 'Settings');
  }

  testApp('reminders are scheduled at 9 PM and can be turned off', (
    tester,
    app,
  ) async {
    await openSettings(tester, app);
    expect(app.notifications.permissionRequests, 1);
    expect(app.notifications.scheduled.values.first.time.hour, 21);
    expect(find.text('9:00 PM'), findsOneWidget);
    await tap(tester, 'Daily reminder');
    expect(app.notifications.scheduled, isEmpty);
    await tap(tester, 'Daily reminder');
    expect(app.notifications.scheduled, isNotEmpty);
  });

  testApp('writing today removes the reminder of today', (tester, app) async {
    await app.launch(tester);
    final todayId = app.notifications.scheduled.keys.first;
    await app.journal.saveForDate('2026-03-10', 'Done', InputType.text);
    await tester.pumpAndSettle();
    expect(app.notifications.scheduled.keys, isNot(contains(todayId)));
  });

  testApp('blocked notifications are pointed out', (tester, app) async {
    app.notifications.allowed = false;
    await openSettings(tester, app);
    expect(find.text('Notifications are blocked'), findsOneWidget);
  });

  testApp('opening a notification shows Today', (tester, app) async {
    await openSettings(tester, app);
    app.notifications.open!();
    await tester.pumpAndSettle();
    expect(find.text('Write Something'), findsOneWidget);
  });

  testApp('connecting a spreadsheet, syncing and disconnecting', (
    tester,
    app,
  ) async {
    await app.journal.saveForDate('2026-03-01', 'One', InputType.text);
    await openSettings(tester, app);
    expect(find.text('Disconnected'), findsOneWidget);
    await tap(tester, 'Connect Google Account');
    await tap(tester, 'Continue');
    await tester.enterText(find.byType(TextField), 'nonsense');
    await tap(tester, 'Open spreadsheet');
    expect(find.textContaining('does not look like'), findsOneWidget);
    await tester.enterText(find.byType(TextField), _link);
    await tap(tester, 'Open spreadsheet');
    expect(find.text('Daily Statements'), findsOneWidget);
    await tap(tester, 'Use this worksheet');
    expect(find.text('On this phone: 1 statements'), findsOneWidget);
    expect(app.sheets.journal, hasLength(1));
    await tap(tester, 'Start');
    expect(app.sheets.journal, hasLength(2));
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('me@example.com'), findsOneWidget);
    expect(find.text('My journal'), findsOneWidget);
    await scrollTo(tester, 'Waiting: 0');

    await app.journal.saveForDate('2026-03-02', 'Two', InputType.text);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(app.sheets.journal, hasLength(3));

    await tester.drag(find.byType(ListView).last, const Offset(0, 2000));
    await tester.pumpAndSettle();
    await tap(tester, 'Disconnect');
    await tap(tester, 'Disconnect');
    expect(find.text('Disconnected'), findsOneWidget);
    expect(await app.journal.allRecords(), hasLength(2));
  });

  testApp('a refused Google connection is explained until dismissed', (
    tester,
    app,
  ) async {
    app.auth.connectError = const GoogleAuthException(
      AuthErrorKind.notConfigured,
      'Setup is missing.',
    );
    await openSettings(tester, app);
    await tap(tester, 'Connect Google Account');
    await tap(tester, 'Continue');
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('Setup is missing.'), findsOneWidget);
    await tap(tester, 'OK');
    expect(find.text('Disconnected'), findsOneWidget);
  });

  testApp('ended Google access is renewed with one button on Today', (
    tester,
    app,
  ) async {
    await openSettings(tester, app);
    await tap(tester, 'Connect Google Account');
    await tap(tester, 'Continue');
    await tester.enterText(find.byType(TextField), _link);
    await tap(tester, 'Open spreadsheet');
    await tap(tester, 'Use this worksheet');
    await tap(tester, 'Start');
    await tap(tester, 'Today');
    expect(find.text('Reconnect Google'), findsNothing);

    app.auth.tokenError = const GoogleAuthException(
      AuthErrorKind.reconnect,
      'ended',
    );
    await app.journal.saveForDate('2026-03-10', 'Offline', InputType.text);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Reconnect Google'), findsOneWidget);
    expect(app.sheets.journal, hasLength(1));

    // Refused: explained, and the button stays.
    app.auth.connectError = const GoogleAuthException(
      AuthErrorKind.cancelled,
      'No access given.',
    );
    await tap(tester, 'Reconnect Google');
    expect(find.text('No access given.'), findsOneWidget);
    await tap(tester, 'OK');
    expect(find.text('Reconnect Google'), findsOneWidget);

    app.auth
      ..connectError = null
      ..tokenError = null;
    await tap(tester, 'Reconnect Google');
    expect(find.text('Google is connected again.'), findsOneWidget);
    expect(find.text('Reconnect Google'), findsNothing);
    expect(app.sheets.journal, hasLength(2));
  });

  testApp('a conflict is shown and can be decided', (tester, app) async {
    await app.journal.saveForDate('2026-03-01', 'Phone', InputType.text);
    await openSettings(tester, app);
    await tap(tester, 'Connect Google Account');
    await tap(tester, 'Continue');
    await tester.enterText(find.byType(TextField), _link);
    await tap(tester, 'Open spreadsheet');
    await tap(tester, 'Use this worksheet');
    app.sheets.journal.add([
      '11111111-1111-4111-8111-111111111111',
      '2026-03-01',
      'Sheet',
      'text',
      '2026-03-01T10:00:00.000Z',
      '2026-03-01T10:00:00.000Z',
      '',
    ]);
    await tap(tester, 'Start');
    await scrollTo(tester, 'Needs your decision: 1');
    await tap(tester, 'Needs your decision: 1');
    expect(find.text('Phone'), findsOneWidget);
    expect(find.text('Sheet'), findsOneWidget);
    await tap(tester, 'Join both texts');
    expect(find.text('Nothing left to decide.'), findsOneWidget);
    expect(
      (await app.journal.findByDate('2026-03-01'))!.statement,
      'Phone\n\nSheet',
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  testApp('export, clear and restore', (tester, app) async {
    await app.journal.saveForDate('2026-03-01', 'Precious', InputType.text);
    await openSettings(tester, app);
    await scrollTo(tester, 'Export JSON');
    await tap(tester, 'Export JSON');
    final file = app.files.saved['reason-today-2026-03-10.json']!;
    // Lets the "File saved." message go away.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await scrollTo(tester, 'Clear data');
    await tap(tester, 'Clear data');
    await tap(tester, 'Cancel');
    expect(await app.journal.allRecords(), hasLength(1));
    await tap(tester, 'Clear data');
    await tap(tester, 'Clear data');
    expect(await app.journal.allRecords(), isEmpty);

    app.files.next = file;
    await tester.pump(const Duration(seconds: 5));
    await tap(tester, 'Restore from a file');
    expect(find.text('New statements: 1'), findsOneWidget);
    await tap(tester, 'Restore');
    expect((await app.journal.findByDate('2026-03-01'))!.statement, 'Precious');
  });

  group('PIN', () {
    Future<void> enter(WidgetTester tester, String pin) async {
      for (final digit in pin.split('')) {
        await tester.tap(find.text(digit));
        await tester.pump();
      }
      await tester.tap(find.byIcon(Icons.check));
      await tester.pumpAndSettle();
    }

    Future<void> protect(AppHarness app) =>
        AppLock(app.secrets, app.clock.call).setPin('4821');

    testApp('hides the journal until it is entered', (tester, app) async {
      await app.journal.saveForDate('2026-03-10', 'Secret', InputType.text);
      await protect(app);
      await app.launch(tester);
      expect(find.byType(LockScreen), findsOneWidget);
      expect(find.text('Secret'), findsNothing);
      await enter(tester, '1111');
      expect(find.text('Wrong PIN. Try again.'), findsOneWidget);
      await enter(tester, '4821');
      expect(find.byType(LockScreen), findsNothing);
      expect(find.text('Secret'), findsOneWidget);
    });

    testApp('is asked again after a longer absence', (tester, app) async {
      await protect(app);
      await app.launch(tester);
      await enter(tester, '4821');
      Future<void> leaveFor(Duration duration) async {
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pump();
        app.clock.advance(duration);
        for (final state in [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pumpAndSettle();
      }

      await leaveFor(const Duration(seconds: 5));
      expect(find.byType(LockScreen), findsNothing);
      await leaveFor(const Duration(minutes: 2));
      expect(find.byType(LockScreen), findsOneWidget);
    });

    testApp('a fingerprint opens it too', (tester, app) async {
      await protect(app);
      await AppLock(app.secrets, app.clock.call).setBiometrics(true);
      await app.launch(tester);
      expect(find.byType(LockScreen), findsNothing);
    });

    testApp('can be set and removed in Settings', (tester, app) async {
      await openSettings(tester, app);
      await scrollTo(tester, 'PIN lock');
      await tap(tester, 'PIN lock');
      await tester.enterText(find.byType(TextField).first, '2468');
      await tester.enterText(find.byType(TextField).last, '2469');
      await tap(tester, 'Continue');
      expect(find.text('The two PINs are different.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '2468');
      await tap(tester, 'Continue');
      expect(find.text('Change PIN'), findsOneWidget);
      await tap(tester, 'PIN lock');
      await tester.enterText(find.byType(TextField), '0000');
      await tap(tester, 'Continue');
      expect(find.text('Change PIN'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tap(tester, 'PIN lock');
      await tester.enterText(find.byType(TextField), '2468');
      await tap(tester, 'Continue');
      expect(find.text('Change PIN'), findsNothing);
      expect(app.secrets.values, isEmpty);
    });
  });
}
