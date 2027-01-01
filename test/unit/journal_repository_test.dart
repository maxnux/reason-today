import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reason_today/core/errors/app_exception.dart';
import 'package:reason_today/core/utils/dates.dart';
import 'package:reason_today/data/database/app_database.dart';
import 'package:reason_today/data/models/journal_record.dart';
import 'package:reason_today/data/repositories/journal_repository.dart';

import '../support/fakes.dart';

/// A later version of the app, used to prove that upgrades keep the data.
class _NextDatabase extends AppDatabase {
  _NextDatabase(super.executor);

  @override
  int get schemaVersion => 2;

  @override
  Map<int, Future<void> Function(Migrator m)> get upgradeSteps => {
    2: (m) => customStatement('ALTER TABLE daily_entries ADD COLUMN mood TEXT'),
  };
}

void main() {
  late AppDatabase db;
  late TestClock clock;
  late JournalRepository journal;

  setUp(() {
    db = memoryDatabase();
    clock = TestClock();
    journal = JournalRepository(db, clock.call);
  });
  tearDown(() => db.close());

  test('saves and reads a statement', () async {
    final saved = await journal.saveForDate(
      '2026-03-10',
      '  Keep moving forward.  ',
      InputType.text,
    );
    expect(saved.statement, 'Keep moving forward.');
    expect(saved.createdAt, clock.now.toUtc().millisecondsSinceEpoch);
    expect(await journal.findByDate('2026-03-10'), saved);
  });

  test(
    'keeps Hindi, mixed text, punctuation and spelling as written',
    () async {
      const text = 'आज का reason: “बस” chalte raho…\n\n— teh end!  🙂 =1+1';
      await journal.saveForDate('2026-03-10', text, InputType.text);
      expect((await journal.findByDate('2026-03-10'))!.statement, text);
    },
  );

  test('refuses empty statements and impossible dates', () async {
    await expectLater(
      journal.saveForDate('2026-03-10', ' \n ', InputType.text),
      throwsA(isA<AppException>()),
    );
    await expectLater(
      journal.saveForDate('2026-02-30', 'x', InputType.text),
      throwsA(isA<AppException>()),
    );
    expect(await journal.allRecords(), isEmpty);
  });

  test('saving the same day again updates the record', () async {
    final first = await journal.saveForDate('2026-03-10', 'A', InputType.text);
    clock.advance(const Duration(minutes: 5));
    final second = await journal.saveForDate(
      '2026-03-10',
      'B',
      InputType.voice,
    );
    expect(second.id, first.id);
    expect(second.createdAt, first.createdAt);
    expect(second.updatedAt, greaterThan(first.updatedAt));
    expect(await journal.allRecords(), [second]);
  });

  test('an edit gets a later timestamp even if the clock went back', () async {
    final first = await journal.saveForDate('2026-03-10', 'A', InputType.text);
    clock.advance(const Duration(hours: -3));
    final edited = await journal.edit(first.id, 'B');
    expect(edited.updatedAt, first.updatedAt + 1);
  });

  test('the database itself allows one active statement per day', () async {
    await journal.saveForDate('2026-03-10', 'A', InputType.text);
    await expectLater(
      db
          .into(db.dailyEntries)
          .insert(
            const DailyEntryRow(
              id: 'other',
              entryDate: '2026-03-10',
              statement: 'B',
              inputType: 'text',
              createdAt: 1,
              updatedAt: 1,
            ),
          ),
      throwsA(isA<SqliteException>()),
    );
  });

  test('the same words on different days stay separate records', () async {
    for (final day in ['01', '03', '05']) {
      await journal.saveForDate(
        '2026-01-$day',
        'Keep moving forward.',
        InputType.text,
      );
    }
    final all = await journal.allRecords();
    expect(all, hasLength(3));
    expect(all.map((r) => r.id).toSet(), hasLength(3));
  });

  test('deleting leaves a tombstone without text and frees the day', () async {
    final first = await journal.saveForDate('2026-03-10', 'A', InputType.text);
    clock.advance(const Duration(minutes: 1));
    await journal.delete(first.id);
    expect(await journal.findByDate('2026-03-10'), isNull);
    final tombstone = (await journal.allRecords()).single;
    expect(tombstone.isDeleted, isTrue);
    expect(tombstone.statement, isEmpty);

    final again = await journal.saveForDate('2026-03-10', 'B', InputType.text);
    expect(again.id, isNot(first.id));
    expect(await journal.allRecords(), hasLength(2));
  });

  test('editing a deleted statement fails', () async {
    final first = await journal.saveForDate('2026-03-10', 'A', InputType.text);
    await journal.delete(first.id);
    await expectLater(
      journal.edit(first.id, 'B'),
      throwsA(isA<AppException>()),
    );
  });

  test('history is latest first and search treats wildcards as text', () async {
    await journal.saveForDate('2026-03-01', '100% sure', InputType.text);
    await journal.saveForDate('2026-03-03', 'चलते रहो', InputType.text);
    await journal.saveForDate('2026-03-02', 'Make TODAY count', InputType.text);
    Future<List<String>> find(String query) async => [
      for (final r in await journal.watchHistory(query: query).first)
        r.entryDate,
    ];
    expect(await find(''), ['2026-03-03', '2026-03-02', '2026-03-01']);
    expect(await find('today'), ['2026-03-02']);
    expect(await find('रहो'), ['2026-03-03']);
    expect(await find('%'), ['2026-03-01']);
    expect(await find('_'), isEmpty);
  });

  test('every change is queued for sync', () async {
    final record = await journal.saveForDate('2026-03-10', 'A', InputType.text);
    final row = await db.select(db.syncMetadata).getSingle();
    expect((row.recordId, row.syncStatus), (record.id, 'pending'));
  });

  test('clearing removes everything', () async {
    await journal.saveForDate('2026-03-10', 'A', InputType.text);
    await journal.clearAll();
    expect(await journal.allRecords(), isEmpty);
    expect(await db.select(db.syncMetadata).get(), isEmpty);
  });

  group('on disk', () {
    late Directory directory;
    late File file;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('reason');
      file = File('${directory.path}/journal.sqlite');
    });
    tearDown(() => directory.delete(recursive: true));

    test('statements survive a restart and a schema upgrade', () async {
      final first = AppDatabase(NativeDatabase(file));
      final saved = await JournalRepository(
        first,
        clock.call,
      ).saveForDate('2026-03-10', 'Stay', InputType.voice);
      await first.close();

      final second = AppDatabase(NativeDatabase(file));
      expect(
        await JournalRepository(second, clock.call).findByDate('2026-03-10'),
        saved,
      );
      await second.close();

      final upgraded = _NextDatabase(NativeDatabase(file));
      expect(
        await JournalRepository(upgraded, clock.call).findByDate('2026-03-10'),
        saved,
      );
      await upgraded.customSelect('SELECT mood FROM daily_entries').get();
      await upgraded.close();
    });
  });

  test('date keys are strict', () {
    expect(dateKey(DateTime(2026, 1, 5)), '2026-01-05');
    expect(tryParseDateKey('2026-02-29'), isNull);
    expect(tryParseDateKey('2028-02-29'), isNotNull);
    expect(tryParseDateKey('2026-1-5'), isNull);
  });
}
