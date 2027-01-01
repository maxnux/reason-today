import 'dart:async';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/errors/app_exception.dart';
import '../../core/utils/dates.dart';
import '../database/app_database.dart';
import '../models/journal_record.dart';

extension DailyEntryMapping on DailyEntryRow {
  JournalRecord toRecord() => JournalRecord(
    id: id,
    entryDate: entryDate,
    statement: statement,
    inputType: InputType.tryParse(inputType) ?? InputType.text,
    createdAt: createdAt,
    updatedAt: updatedAt,
    deletedAt: deletedAt,
  );
}

extension JournalRecordMapping on JournalRecord {
  /// All columns are set explicitly. A plain row would leave `deleted_at`
  /// untouched when it is null, and a restored record would stay deleted.
  DailyEntriesCompanion toRow() => DailyEntriesCompanion(
    id: Value(id),
    entryDate: Value(entryDate),
    statement: Value(statement),
    inputType: Value(inputType.name),
    createdAt: Value(createdAt),
    updatedAt: Value(updatedAt),
    deletedAt: Value(deletedAt),
  );
}

/// Every read and write of the journal. Knows nothing about Google: a change
/// is queued in `sync_metadata` and announced on [localChanges].
class JournalRepository {
  JournalRepository(this._db, this._clock, {Uuid uuid = const Uuid()})
    : _uuid = uuid;

  final AppDatabase _db;
  final Clock _clock;
  final Uuid _uuid;
  final _changes = StreamController<void>.broadcast();

  /// Fires after the user changed something on this device.
  Stream<void> get localChanges => _changes.stream;

  SimpleSelectStatement<$DailyEntriesTable, DailyEntryRow> _active() =>
      _db.select(_db.dailyEntries)..where((t) => t.deletedAt.isNull());

  Stream<JournalRecord?> watchDate(String date) =>
      (_active()..where((t) => t.entryDate.equals(date)))
          .watchSingleOrNull()
          .map((row) => row?.toRecord());

  Future<JournalRecord?> findByDate(String date) async =>
      (await (_active()..where((t) => t.entryDate.equals(date)))
              .getSingleOrNull())
          ?.toRecord();

  Future<JournalRecord?> findActive(String id) async =>
      (await (_active()..where((t) => t.id.equals(id))).getSingleOrNull())
          ?.toRecord();

  /// Active statements, latest day first, optionally containing [query].
  Stream<List<JournalRecord>> watchHistory({String query = ''}) {
    final select = _active()..orderBy([(t) => OrderingTerm.desc(t.entryDate)]);
    final text = query.trim();
    if (text.isNotEmpty) {
      final escaped = text.replaceAllMapped(
        RegExp(r'[\\%_]'),
        (match) => '\\${match[0]}',
      );
      select.where((t) => t.statement.like('%$escaped%', escapeChar: r'\'));
    }
    return select.watch().map(
      (rows) => [for (final row in rows) row.toRecord()],
    );
  }

  Future<List<JournalRecord>> allRecords({bool includeDeleted = true}) async {
    final select = _db.select(_db.dailyEntries)
      ..orderBy([(t) => OrderingTerm.asc(t.entryDate)]);
    if (!includeDeleted) select.where((t) => t.deletedAt.isNull());
    return [for (final row in await select.get()) row.toRecord()];
  }

  /// Writes the statement of [date], replacing the one already there.
  Future<JournalRecord> saveForDate(
    String date,
    String statement,
    InputType inputType,
  ) async {
    final text = _validated(statement);
    if (tryParseDateKey(date) == null) {
      throw const AppException('That date is not valid.');
    }
    final saved = await _db.transaction(() async {
      final existing = await findByDate(date);
      final now = epochMillis(_clock);
      final record = existing == null
          ? JournalRecord(
              id: _uuid.v4(),
              entryDate: date,
              statement: text,
              inputType: inputType,
              createdAt: now,
              updatedAt: now,
            )
          : existing.copyWith(
              statement: text,
              inputType: inputType,
              updatedAt: _after(existing.updatedAt, now),
            );
      await writeQueued(record);
      return record;
    });
    _changes.add(null);
    return saved;
  }

  Future<JournalRecord> edit(
    String id,
    String statement, {
    InputType? inputType,
  }) async {
    final text = _validated(statement);
    final saved = await _db.transaction(() async {
      final existing = await findActive(id);
      if (existing == null) {
        throw const AppException('This statement no longer exists.');
      }
      final record = existing.copyWith(
        statement: text,
        inputType: inputType,
        updatedAt: _after(existing.updatedAt, epochMillis(_clock)),
      );
      await writeQueued(record);
      return record;
    });
    _changes.add(null);
    return saved;
  }

  /// Erases the text and leaves a tombstone so the deletion can be synced.
  Future<void> delete(String id) async {
    await _db.transaction(() async {
      final existing = await findActive(id);
      if (existing == null) return;
      await writeQueued(existing.asTombstone(epochMillis(_clock)));
    });
    _changes.add(null);
  }

  /// Removes every statement from this device, tombstones included.
  Future<void> clearAll() => _db.transaction(() async {
    await _db.delete(_db.dailyEntries).go();
    await _db.delete(_db.syncMetadata).go();
    await _db.delete(_db.syncConflicts).go();
    await (_db.delete(
      _db.appSettings,
    )..where((t) => t.key.like('draft:%'))).go();
  });

  /// Stores [record] and puts it in the upload queue, keeping what is known
  /// about its last synced version. Call inside a transaction.
  Future<void> writeQueued(JournalRecord record) async {
    await _db.into(_db.dailyEntries).insertOnConflictUpdate(record.toRow());
    await _db
        .into(_db.syncMetadata)
        .insert(
          SyncMetadataCompanion.insert(
            recordId: record.id,
            syncStatus: 'pending',
          ),
          onConflict: DoUpdate(
            (_) => const SyncMetadataCompanion(
              syncStatus: Value('pending'),
              lastError: Value(null),
              retryCount: Value(0),
            ),
          ),
        );
  }

  void notifyChanged() => _changes.add(null);

  Future<void> dispose() => _changes.close();

  static String _validated(String statement) {
    final text = statement.trim();
    if (text.isEmpty) {
      throw const AppException('Write something before saving.');
    }
    return text;
  }

  static int _after(int previous, int now) =>
      now > previous ? now : previous + 1;
}
