import 'package:drift/drift.dart';

/// One row per statement. Deleted rows stay as tombstones, so the uniqueness of
/// a date applies to active rows only: a day can be written again after its
/// statement was deleted, and both facts reach the other devices.
@DataClassName('DailyEntryRow')
@TableIndex.sql(
  'CREATE UNIQUE INDEX idx_daily_entries_active_date '
  'ON daily_entries (entry_date) WHERE deleted_at IS NULL',
)
class DailyEntries extends Table {
  @override
  String get tableName => 'daily_entries';

  TextColumn get id => text()();
  TextColumn get entryDate => text().withLength(min: 10, max: 10)();
  TextColumn get statement => text()();
  TextColumn get inputType => text()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// The persistent upload queue and what each record looked like when this
/// device and the spreadsheet last agreed on it.
@DataClassName('SyncMetadataRow')
class SyncMetadata extends Table {
  @override
  String get tableName => 'sync_metadata';

  TextColumn get recordId => text()();
  TextColumn get syncStatus => text()();
  IntColumn get lastSyncedAt => integer().nullable()();
  TextColumn get lastError => text().nullable()();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  TextColumn get baseFingerprint => text().nullable()();
  IntColumn get baseUpdatedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {recordId};
}

/// Versions from the spreadsheet that could not be merged automatically. They
/// wait here until the user picks one; nothing is discarded meanwhile.
@DataClassName('SyncConflictRow')
class SyncConflicts extends Table {
  @override
  String get tableName => 'sync_conflicts';

  TextColumn get remoteId => text()();
  TextColumn get localId => text()();
  TextColumn get remoteJson => text()();
  IntColumn get detectedAt => integer()();

  @override
  Set<Column> get primaryKey => {remoteId};
}

/// Preferences and sync state that hold nothing secret.
@DataClassName('AppSettingRow')
class AppSettings extends Table {
  @override
  String get tableName => 'app_settings';

  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}
