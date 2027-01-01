import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reason_today/core/errors/app_exception.dart';
import 'package:reason_today/data/models/journal_record.dart';
import 'package:reason_today/features/google_sheets/authentication/google_auth_service.dart';
import 'package:reason_today/features/sync/models/sync_models.dart';
import 'package:reason_today/features/sync/providers/sync_controller.dart';
import 'package:reason_today/features/sync/services/sync_service.dart';

import '../support/app_harness.dart';

const _link =
    'https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKlMnOpQrStUvWxYz012/edit';

void main() {
  late AppHarness app;
  late ProviderContainer container;
  late SyncController sync;

  ProviderContainer start() => ProviderContainer(overrides: app.overrides);
  SyncStatus status() => container.read(syncControllerProvider).requireValue;

  setUp(() async {
    app = AppHarness();
    container = start();
    sync = container.read(syncControllerProvider.notifier);
    await container.read(syncControllerProvider.future);
  });
  tearDown(() async {
    container.dispose();
    await app.db.close();
  });

  Future<SyncPreview> setUpSheet() async {
    await sync.connect();
    final (id, info) = await sync.findSpreadsheet(_link);
    return sync.useWorksheet(id, info, defaultWorksheet);
  }

  Future<void> save(String date, String text) =>
      app.journal.saveForDate(date, text, InputType.text);

  Future<void> settle() => Future.delayed(const Duration(milliseconds: 1100));

  test('nothing is sent before the user starts the first sync', () async {
    await save('2026-03-01', 'Private');
    final preview = await setUpSheet();
    expect(preview.toUpload, 1);
    await save('2026-03-02', 'Also private');
    await settle();
    expect(app.sheets.journal, hasLength(1));
    await sync.start(SyncMode.both);
    expect(app.sheets.journal, hasLength(3));
    expect(status().lastSuccess, isNotNull);
  });

  test('saving syncs on its own afterwards', () async {
    await setUpSheet();
    await sync.start(SyncMode.both);
    await save('2026-03-01', 'One');
    await settle();
    expect(app.sheets.journal, hasLength(2));
  });

  test('being offline is shown, and the connection is kept', () async {
    await setUpSheet();
    await sync.start(SyncMode.both);
    app.sheets.offline = true;
    await save('2026-03-01', 'One');
    await settle();
    expect(status().error, contains('No internet'));
    expect(status().connected, isTrue);
    app.sheets.offline = false;
    await sync.syncNow();
    expect(status().error, isNull);
    expect(app.sheets.journal, hasLength(2));
  });

  test('ended access asks for a reconnect and stops automatic syncs', () async {
    await setUpSheet();
    await sync.start(SyncMode.both);
    app.auth.tokenError = const GoogleAuthException(
      AuthErrorKind.reconnect,
      'ended',
    );
    await expectLater(sync.syncNow(), throwsA(isA<AppException>()));
    expect(status().needsReconnect, isTrue);
    final before = app.sheets.requests.length;
    await sync.syncIfPossible();
    expect(app.sheets.requests, hasLength(before));
    app.auth.tokenError = null;
    await sync.connect();
    await settle();
    expect(status().needsReconnect, isFalse);
  });

  test('disconnecting keeps local data, reconnecting continues', () async {
    await save('2026-03-01', 'One');
    await setUpSheet();
    await sync.start(SyncMode.both);
    await sync.disconnect();
    expect(app.auth.connected, isFalse);
    expect(status().connected, isFalse);
    await save('2026-03-02', 'Two');
    await settle();
    expect(app.sheets.journal, hasLength(2));
    expect(await app.journal.allRecords(), hasLength(2));
    await sync.connect();
    await settle();
    expect(app.sheets.journal, hasLength(3));
  });

  test('a cancelled sign-in leaves everything disconnected', () async {
    app.auth.connectError = const GoogleAuthException(
      AuthErrorKind.cancelled,
      'cancelled',
    );
    await expectLater(sync.connect(), throwsA(isA<GoogleAuthException>()));
    expect(status().connected, isFalse);
  });

  test('the connection survives a restart', () async {
    await setUpSheet();
    await sync.start(SyncMode.both);
    container.dispose();
    container = start();
    await container.read(syncControllerProvider.future);
    expect(status().canSync, isTrue);
    expect(status().spreadsheetName, 'My journal');
    expect(status().email, 'me@example.com');
  });

  test('a link that is not a spreadsheet is refused', () async {
    await sync.connect();
    await expectLater(
      sync.findSpreadsheet('https://example.com'),
      throwsA(isA<AppException>()),
    );
  });

  test('a missing spreadsheet is explained', () async {
    await sync.connect();
    app.sheets.failWith = 404;
    await expectLater(
      sync.findSpreadsheet(_link),
      throwsA(
        isA<AppException>().having(
          (e) => e.message,
          'm',
          contains('not found'),
        ),
      ),
    );
  });

  test('retries wait longer each time, up to half an hour', () {
    expect(
      [for (var i = 1; i <= 8; i++) retryDelay(i).inSeconds],
      [30, 60, 120, 240, 480, 960, 1800, 1800],
    );
  });
}
