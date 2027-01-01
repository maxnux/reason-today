import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/utils/dates.dart';
import '../../../data/database/app_database.dart';
import '../../../data/models/journal_record.dart';
import '../../../data/repositories/journal_repository.dart';
import '../models/sync_models.dart';
import 'sync_planner.dart';

typedef SyncCounts = ({int pending, int failed, int conflicts});

/// A conflict with both versions, ready to be shown.
typedef OpenConflict = ({JournalRecord local, JournalRecord remote});

/// Applies sync decisions to SQLite. Each public method is one transaction.
class SyncStore {
  SyncStore(this._db, this._journal, this._clock);

  final AppDatabase _db;
  final JournalRepository _journal;
  final Clock _clock;

  Future<Map<String, LocalState>> _readLocal() async {
    final entries = await _db.select(_db.dailyEntries).get();
    final metadata = {
      for (final row in await _db.select(_db.syncMetadata).get())
        row.recordId: row,
    };
    return {
      for (final entry in entries)
        entry.id: LocalState(entry.toRecord(), switch (metadata[entry.id]) {
          SyncMetadataRow(
            :final String baseFingerprint,
            :final int baseUpdatedAt,
          ) =>
            SyncBase(baseFingerprint, baseUpdatedAt),
          _ => null,
        }),
    };
  }

  Future<SyncPreview> preview(RemoteSnapshot remote) async {
    final local = await _readLocal();
    final plan = planSync(
      local: local,
      remote: remote,
      now: epochMillis(_clock),
    );
    return SyncPreview(
      localCount: local.values.where((s) => !s.record.isDeleted).length,
      remoteCount: remote.rows.where((r) => !r.record.isDeleted).length,
      toUpload: plan.pushes.length,
      toDownload: plan.writes.length,
      conflicts: plan.conflicts.length,
      malformed: remote.malformed,
    );
  }

  /// Merges [remote] into the local database and returns what to upload. The
  /// plan is made inside the transaction, so an edit saved while the sheet was
  /// downloading is taken into account.
  Future<SyncPlan> reconcile(RemoteSnapshot remote, SyncMode mode) =>
      _db.transaction(() async {
        final now = epochMillis(_clock);
        final plan = planSync(
          local: await _readLocal(),
          remote: remote,
          now: now,
          mode: mode,
        );
        final pushed = {for (final push in plan.pushes) push.record.id};
        final writes = [...plan.writes]
          ..sort(
            (a, b) =>
                (a.record.isDeleted ? 0 : 1) - (b.record.isDeleted ? 0 : 1),
          );
        for (final write in writes) {
          final synced =
              write.base?.fingerprint == write.record.fingerprint &&
              !pushed.contains(write.record.id);
          await _db
              .into(_db.dailyEntries)
              .insertOnConflictUpdate(write.record.toRow());
          await _setMetadata(
            write.record.id,
            synced ? 'synced' : 'pending',
            base: write.base,
            syncedAt: synced ? now : null,
          );
        }
        for (final entry in plan.inSync.entries) {
          await _setMetadata(
            entry.key,
            'synced',
            base: entry.value,
            syncedAt: now,
          );
        }
        for (final id in pushed) {
          await _setMetadata(id, 'pending');
        }
        await _db.delete(_db.syncConflicts).go();
        for (final conflict in plan.conflicts) {
          await _db
              .into(_db.syncConflicts)
              .insertOnConflictUpdate(
                SyncConflictRow(
                  remoteId: conflict.remote.id,
                  localId: conflict.localId,
                  remoteJson: jsonEncode(conflict.remote.toJson()),
                  detectedAt: now,
                ),
              );
          await _setMetadata(conflict.localId, 'conflict');
        }
        for (final entry in plan.blocked.entries) {
          await _setMetadata(entry.key, 'failed', error: entry.value);
        }
        return plan;
      });

  Future<void> _setMetadata(
    String id,
    String status, {
    SyncBase? base,
    int? syncedAt,
    String? error,
  }) async {
    final values = SyncMetadataCompanion(
      recordId: Value(id),
      syncStatus: Value(status),
      baseFingerprint: Value.absentIfNull(base?.fingerprint),
      baseUpdatedAt: Value.absentIfNull(base?.updatedAt),
      lastSyncedAt: Value.absentIfNull(syncedAt),
      lastError: Value(error),
      retryCount: status == 'synced' ? const Value(0) : const Value.absent(),
    );
    await _db
        .into(_db.syncMetadata)
        .insert(values, onConflict: DoUpdate((_) => values));
  }

  /// Marks uploads that were read back from the sheet. A record edited again
  /// in the meantime stays in the queue.
  Future<void> confirmUploaded(Iterable<JournalRecord> records) =>
      _db.transaction(() async {
        final now = epochMillis(_clock);
        for (final record in records) {
          final current = await (_db.select(
            _db.dailyEntries,
          )..where((t) => t.id.equals(record.id))).getSingleOrNull();
          if (current == null) continue;
          final unchanged =
              current.updatedAt == record.updatedAt &&
              current.toRecord().fingerprint == record.fingerprint;
          await _setMetadata(
            record.id,
            unchanged ? 'synced' : 'pending',
            base: SyncBase.of(record),
            syncedAt: now,
          );
        }
      });

  Future<void> markFailed(Iterable<String> ids, String error) =>
      _db.transaction(() async {
        for (final id in ids) {
          await (_db.update(
            _db.syncMetadata,
          )..where((t) => t.recordId.equals(id))).write(
            SyncMetadataCompanion.custom(
              syncStatus: const Constant('failed'),
              lastError: Constant(error),
              retryCount: _db.syncMetadata.retryCount + const Constant(1),
            ),
          );
        }
      });

  /// Forgets everything about the previous spreadsheet and queues all records.
  Future<void> resetForNewSpreadsheet() => _db.transaction(() async {
    await _db.delete(_db.syncConflicts).go();
    await _db.delete(_db.syncMetadata).go();
    for (final entry in await _db.select(_db.dailyEntries).get()) {
      await _setMetadata(entry.id, 'pending');
    }
  });

  Stream<SyncCounts> watchCounts() => _db
      .customSelect(
        'SELECT '
        "(SELECT COUNT(*) FROM sync_metadata WHERE sync_status = 'pending') AS p, "
        "(SELECT COUNT(*) FROM sync_metadata WHERE sync_status = 'failed') AS f, "
        '(SELECT COUNT(*) FROM sync_conflicts) AS c',
        readsFrom: {_db.syncMetadata, _db.syncConflicts},
      )
      .watchSingle()
      .map(
        (row) => (
          pending: row.read<int>('p'),
          failed: row.read<int>('f'),
          conflicts: row.read<int>('c'),
        ),
      );

  Stream<List<OpenConflict>> watchConflicts() {
    final query = _db.select(_db.syncConflicts).join([
      innerJoin(
        _db.dailyEntries,
        _db.dailyEntries.id.equalsExp(_db.syncConflicts.localId),
      ),
    ]);
    return query.watch().map(
      (rows) => [
        for (final row in rows)
          (
            local: row.readTable(_db.dailyEntries).toRecord(),
            remote: _decode(row.readTable(_db.syncConflicts).remoteJson),
          ),
      ],
    );
  }

  static JournalRecord _decode(String json) {
    final map = jsonDecode(json) as Map<String, Object?>;
    return JournalRecord(
      id: map['id']! as String,
      entryDate: map['entry_date']! as String,
      statement: map['statement']! as String,
      inputType: InputType.tryParse(map['input_type']! as String)!,
      createdAt: map['created_at']! as int,
      updatedAt: map['updated_at']! as int,
      deletedAt: map['deleted_at'] as int?,
    );
  }

  /// Applies the user's [choice]. The outcome gets a newer timestamp than both
  /// versions, so every device ends up with it.
  Future<void> resolve(OpenConflict conflict, ConflictChoice choice) async {
    await _db.transaction(() async {
      final now = epochMillis(_clock);
      final remote = conflict.remote;
      final row = await (_db.select(
        _db.dailyEntries,
      )..where((t) => t.id.equals(conflict.local.id))).getSingle();
      final local = row.toRecord();
      final stamp = [
        now,
        local.updatedAt + 1,
        remote.updatedAt + 1,
      ].reduce((a, b) => a > b ? a : b);
      final both = '${local.statement}\n\n${remote.statement}'.trim();

      if (local.id == remote.id) {
        await _journal.writeQueued(switch (choice) {
          ConflictChoice.keepLocal => local.copyWith(updatedAt: stamp),
          ConflictChoice.keepRemote => remote.copyWith(
            createdAt: local.createdAt,
            updatedAt: stamp,
          ),
          ConflictChoice.keepBoth => JournalRecord(
            id: local.id,
            entryDate: local.entryDate,
            statement: both,
            inputType: local.inputType,
            createdAt: local.createdAt,
            updatedAt: stamp,
          ),
        });
      } else if (choice == ConflictChoice.keepRemote) {
        await _journal.writeQueued(local.asTombstone(stamp));
        await _journal.writeQueued(remote.copyWith(updatedAt: stamp));
      } else {
        await _journal.writeQueued(remote.asTombstone(stamp));
        await _journal.writeQueued(
          local.copyWith(
            statement: choice == ConflictChoice.keepBoth ? both : null,
            updatedAt: stamp,
          ),
        );
      }
      await _setMetadata(remote.id, 'pending', base: SyncBase.of(remote));
      await (_db.delete(
        _db.syncConflicts,
      )..where((t) => t.remoteId.equals(remote.id))).go();
    });
    _journal.notifyChanged();
  }
}
