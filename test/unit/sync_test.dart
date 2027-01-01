import 'package:flutter_test/flutter_test.dart';
import 'package:reason_today/core/errors/app_exception.dart';
import 'package:reason_today/data/database/app_database.dart';
import 'package:reason_today/data/models/journal_record.dart';
import 'package:reason_today/data/repositories/journal_repository.dart';
import 'package:reason_today/features/google_sheets/services/sheet_codec.dart';
import 'package:reason_today/features/google_sheets/services/sheets_api.dart';
import 'package:reason_today/features/sync/models/sync_models.dart';
import 'package:reason_today/features/sync/services/sync_service.dart';
import 'package:reason_today/features/sync/services/sync_store.dart';

import '../support/fakes.dart';

const _target = SheetTarget('sheet', defaultWorksheet);

class _Device {
  _Device(FakeSheets sheets, this.clock) {
    journal = JournalRepository(db, clock.call);
    store = SyncStore(db, journal, clock.call);
    service = SyncService(SheetsApi(sheets.client), auth, store);
  }

  final TestClock clock;
  final AppDatabase db = memoryDatabase();
  final auth = FakeAuth();
  late final JournalRepository journal;
  late final SyncStore store;
  late final SyncService service;

  Future<void> prepare() async => service.prepareWorksheet(
    _target,
    await service.openSpreadsheet(_target.spreadsheetId),
  );

  Future<SyncReport> sync([SyncMode mode = SyncMode.both]) =>
      service.sync(_target, mode: mode);

  Future<JournalRecord> write(String date, String text) {
    clock.advance(const Duration(seconds: 1));
    return journal.saveForDate(date, text, InputType.text);
  }

  Future<Map<String, String>> statements() async => {
    for (final r in await journal.allRecords(includeDeleted: false))
      r.entryDate: r.statement,
  };

  Future<SyncCounts> counts() => store.watchCounts().first;
}

void main() {
  late FakeSheets sheets;
  late TestClock clock;
  late _Device a;
  late _Device b;

  setUp(() async {
    sheets = FakeSheets();
    clock = TestClock();
    a = _Device(sheets, clock);
    b = _Device(sheets, clock);
    await a.prepare();
  });
  tearDown(() async {
    await a.db.close();
    await b.db.close();
  });

  group('worksheet', () {
    test('is created with a header and then recognised', () async {
      expect(sheets.journal, [sheetHeader]);
      await b.prepare();
      expect(sheets.journal, [sheetHeader]);
    });

    test('with other content is refused and left alone', () async {
      sheets.worksheets['Budget'] = [
        ['Rent', 500],
      ];
      const budget = SheetTarget('sheet', 'Budget');
      final info = await a.service.openSpreadsheet('sheet');
      await expectLater(
        a.service.prepareWorksheet(budget, info),
        throwsA(isA<AppException>()),
      );
      await expectLater(a.service.sync(budget), throwsA(isA<AppException>()));
      expect(sheets.worksheets['Budget'], [
        ['Rent', 500],
      ]);
    });
  });

  test('initial backup uploads everything once', () async {
    await a.write('2026-03-01', 'One');
    await a.write('2026-03-02', '=1+1');
    final report = await a.sync(SyncMode.uploadOnly);
    expect(report.uploaded, 2);
    expect(sheets.row(3)['C'], '=1+1');
    expect((await a.counts()).pending, 0);
    await a.sync();
    expect(sheets.journal, hasLength(3));
  });

  test('preview counts without changing anything', () async {
    await a.write('2026-03-01', 'One');
    await a.sync();
    await b.write('2026-03-02', 'Two');
    final preview = await b.service.preview(_target);
    expect((preview.localCount, preview.remoteCount), (1, 1));
    expect((preview.toUpload, preview.toDownload), (1, 1));
    expect(await b.statements(), {'2026-03-02': 'Two'});
    expect(sheets.journal, hasLength(2));
  });

  test('import only downloads', () async {
    await a.write('2026-03-01', 'One');
    await a.sync();
    await b.write('2026-03-02', 'Two');
    await b.sync(SyncMode.downloadOnly);
    expect(await b.statements(), {'2026-03-01': 'One', '2026-03-02': 'Two'});
    expect(sheets.journal, hasLength(2));
    expect((await b.counts()).pending, 1);
  });

  test('a second device restores and both stay in step', () async {
    final one = await a.write('2026-03-01', 'आज');
    await a.sync();
    await b.sync();
    expect(await b.journal.allRecords(), [one]);

    clock.advance(const Duration(minutes: 1));
    await b.journal.edit(one.id, 'कल');
    await b.sync();
    await a.sync();
    final merged = (await a.journal.allRecords()).single;
    expect((merged.statement, merged.createdAt), ('कल', one.createdAt));
    expect(sheets.journal, hasLength(2));
  });

  test('a deletion reaches the other device and does not come back', () async {
    final one = await a.write('2026-03-01', 'One');
    await a.sync();
    await b.sync();
    clock.advance(const Duration(minutes: 1));
    await a.journal.delete(one.id);
    await a.sync();
    await b.sync();
    expect(await b.statements(), isEmpty);
    await b.sync();
    await a.sync();
    expect(await a.statements(), isEmpty);
    expect(sheets.row(2)['G'], isNotEmpty);
    expect(sheets.row(2)['C'], '');
  });

  test('a day rewritten after deletion syncs without conflict', () async {
    final one = await a.write('2026-03-01', 'One');
    await a.sync();
    await b.sync();
    await a.journal.delete(one.id);
    await a.write('2026-03-01', 'New');
    await a.sync();
    final report = await b.sync();
    expect(report.conflicts, 0);
    expect(await b.statements(), {'2026-03-01': 'New'});
  });

  test('the later edit wins on both devices', () async {
    final one = await a.write('2026-03-01', 'One');
    await a.sync();
    await b.sync();
    clock.advance(const Duration(minutes: 1));
    await a.journal.edit(one.id, 'from A');
    clock.advance(const Duration(minutes: 1));
    await b.journal.edit(one.id, 'from B');
    await b.sync();
    await a.sync();
    expect(await a.statements(), {'2026-03-01': 'from B'});
    expect(sheets.row(2)['C'], 'from B');
  });

  test('offline changes wait and are sent later', () async {
    await a.write('2026-03-01', 'One');
    sheets.offline = true;
    await expectLater(
      a.sync(),
      throwsA(
        isA<SheetsException>().having((e) => e.isTemporary, 'temporary', true),
      ),
    );
    expect((await a.counts()).pending, 1);
    sheets.offline = false;
    await a.sync();
    expect((await a.counts()).pending, 0);
  });

  test('a lost answer does not create a duplicate row', () async {
    await a.write('2026-03-01', 'One');
    sheets.loseNextAppendResponse = true;
    await expectLater(a.sync(), throwsA(isA<SheetsException>()));
    expect((await a.counts()).failed, 1);
    final row = await a.db.select(a.db.syncMetadata).getSingle();
    expect(row.retryCount, 1);
    expect(row.lastError, isNotEmpty);
    await a.sync();
    expect(sheets.journal, hasLength(2));
    expect((await a.counts()).failed, 0);
  });

  test('an edit made during a sync stays queued', () async {
    final one = await a.write('2026-03-01', 'One');
    sheets.afterNextRead = () async {
      sheets.afterNextRead = () async {
        clock.advance(const Duration(seconds: 1));
        await a.journal.edit(one.id, 'Later');
      };
    };
    await a.sync();
    expect((await a.counts()).pending, 1);
    await a.sync();
    expect(sheets.row(2)['C'], 'Later');
    expect(sheets.journal, hasLength(2));
  });

  test('an expired token is renewed once', () async {
    await a.write('2026-03-01', 'One');
    sheets.rejectedToken = a.auth.token;
    await a.sync();
    expect(sheets.journal, hasLength(2));
    expect(sheets.tokens.last, 'token2');
  });

  test('sorting the sheet does not confuse records', () async {
    final one = await a.write('2026-03-01', 'One');
    await a.write('2026-03-02', 'Two');
    await a.sync();
    final header = sheets.journal.removeAt(0);
    sheets.worksheets['Daily Statements'] = [
      header,
      ...sheets.journal.reversed,
    ];
    await a.journal.edit(one.id, 'Edited');
    await a.sync();
    expect(sheets.row(3)['C'], 'Edited');
    expect(sheets.row(2)['C'], 'Two');
  });

  test('a row removed from the sheet is uploaded again', () async {
    await a.write('2026-03-01', 'One');
    await a.sync();
    sheets.journal.removeAt(1);
    await a.sync();
    expect(await a.statements(), {'2026-03-01': 'One'});
    expect(sheets.journal, hasLength(2));
  });

  test('removing Deleted At in the sheet brings a statement back', () async {
    final one = await a.write('2026-03-01', 'One');
    await a.sync();
    await a.journal.delete(one.id);
    await a.sync();
    sheets.journal[1]
      ..[2] = 'Back'
      ..[6] = '';
    await a.sync();
    expect(await a.statements(), {'2026-03-01': 'Back'});
  });

  group('edits made by hand in the sheet', () {
    test('are accepted and passed on', () async {
      final one = await a.write('2026-03-01', 'One');
      await a.sync();
      await b.sync();
      sheets.journal[1][2] = 'By hand';
      clock.advance(const Duration(minutes: 1));
      await a.sync();
      await b.sync();
      expect(await a.statements(), {'2026-03-01': 'By hand'});
      expect(await b.statements(), {'2026-03-01': 'By hand'});
      expect((await a.journal.findActive(one.id))!.createdAt, one.createdAt);
    });

    test('conflict with an edit on the phone', () async {
      final one = await a.write('2026-03-01', 'One');
      await a.sync();
      sheets.journal[1][2] = 'By hand';
      clock.advance(const Duration(minutes: 1));
      await a.journal.edit(one.id, 'On phone');
      final report = await a.sync();
      expect(report.conflicts, 1);
      expect(sheets.row(2)['C'], 'By hand');
      expect(await a.statements(), {'2026-03-01': 'On phone'});
    });
  });

  group('conflicts', () {
    Future<OpenConflict> sameDay() async {
      await a.write('2026-03-01', 'from A');
      await a.sync();
      await b.write('2026-03-01', 'from B');
      expect((await b.sync()).conflicts, 1);
      // Neither version is lost or sent before the user decides.
      expect(sheets.journal, hasLength(2));
      expect(await b.statements(), {'2026-03-01': 'from B'});
      return (await b.store.watchConflicts().first).single;
    }

    for (final (choice, expected) in [
      (ConflictChoice.keepLocal, 'from B'),
      (ConflictChoice.keepRemote, 'from A'),
      (ConflictChoice.keepBoth, 'from B\n\nfrom A'),
    ]) {
      test('same day, ${choice.name}', () async {
        final conflict = await sameDay();
        clock.advance(const Duration(minutes: 1));
        await b.store.resolve(conflict, choice);
        expect((await b.sync()).conflicts, 0);
        expect((await a.sync()).conflicts, 0);
        expect(await b.statements(), {'2026-03-01': expected});
        expect(await a.statements(), {'2026-03-01': expected});
        expect((await b.counts()), (pending: 0, failed: 0, conflicts: 0));
      });
    }

    test('identical text on one day is merged on its own', () async {
      await a.write('2026-03-01', 'Same');
      await a.sync();
      await b.write('2026-03-01', 'Same');
      expect((await b.sync()).conflicts, 0);
      await a.sync();
      expect(await a.statements(), {'2026-03-01': 'Same'});
      expect(await b.statements(), {'2026-03-01': 'Same'});
      final activeA = (await a.journal.findByDate('2026-03-01'))!.id;
      expect((await b.journal.findByDate('2026-03-01'))!.id, activeA);
    });

    for (final (choice, expected) in [
      (ConflictChoice.keepLocal, 'Phone'),
      (ConflictChoice.keepRemote, 'Sheet'),
    ]) {
      test('equal timestamps, ${choice.name}', () async {
        await a.write('2026-03-01', 'Phone');
        await a.sync();
        await a.store.resetForNewSpreadsheet();
        sheets.journal[1][2] = 'Sheet';
        expect((await a.sync()).conflicts, 1);
        expect(sheets.row(2)['C'], 'Sheet');
        final conflict = (await a.store.watchConflicts().first).single;
        clock.advance(const Duration(minutes: 1));
        await a.store.resolve(conflict, choice);
        expect((await a.sync()).conflicts, 0);
        expect(sheets.row(2)['C'], expected);
        expect(await a.statements(), {'2026-03-01': expected});
      });
    }
  });

  group('malformed rows', () {
    test('are reported, skipped and never changed', () async {
      final one = await a.write('2026-03-01', 'One');
      await a.sync();
      sheets.journal[1][5] = 'yesterday';
      sheets.journal.add(['not-an-id', '2026-03-05', 'x', 'text', '', '', '']);
      await a.journal.edit(one.id, 'Edited');
      final report = await a.sync();
      expect(report.malformed.map((m) => m.rowNumber), [2, 3]);
      expect(sheets.row(2)['C'], 'One');
      expect((await a.counts()).failed, 1);
      expect(sheets.journal, hasLength(3));
    });
  });

  test('text too long for a cell fails alone', () async {
    await a.write('2026-03-01', 'x' * 50001);
    await a.write('2026-03-02', 'Short');
    await a.sync();
    expect(sheets.journal, hasLength(2));
    expect(await a.counts(), (pending: 0, failed: 1, conflicts: 0));
  });

  group('codec', () {
    test('a record survives the round trip', () {
      const record = JournalRecord(
        id: '11111111-1111-4111-8111-111111111111',
        entryDate: '2026-03-01',
        statement: "'=SUM(A1)\nआज",
        inputType: InputType.voice,
        createdAt: 1770000000123,
        updatedAt: 1770000000456,
      );
      final decoded = decodeRows([sheetHeader, encodeRow(record)]);
      expect(decoded.rows.single.record, record);
    });

    test('dates and numbers typed by hand are understood', () {
      final snapshot = decodeRows([
        sheetHeader,
        [
          '11111111-1111-4111-8111-111111111111',
          46082,
          42,
          'Text',
          46082.5,
          '2026-03-01 12:00:00',
        ],
      ]);
      final record = snapshot.rows.single.record;
      expect(record.entryDate, '2026-03-01');
      expect(record.statement, '42');
      expect(
        record.createdAt,
        DateTime.utc(2026, 3, 1, 12).millisecondsSinceEpoch,
      );
      expect(record.updatedAt, record.createdAt);
    });
  });

  test('links and IDs are recognised', () {
    const id = '1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789';
    expect(
      parseSpreadsheetId(
        'https://docs.google.com/spreadsheets/d/$id/edit#gid=0',
      ),
      id,
    );
    expect(parseSpreadsheetId(' $id '), id);
    expect(parseSpreadsheetId('https://example.com'), isNull);
    expect(parseSpreadsheetId(''), isNull);
  });
}
