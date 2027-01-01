import '../database/app_database.dart';

/// Key-value preferences kept in the local database.
class SettingsRepository {
  SettingsRepository(this._db);

  final AppDatabase _db;

  Future<String?> read(String key) async {
    final row = await (_db.select(
      _db.appSettings,
    )..where((t) => t.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> write(String key, String? value) async {
    if (value == null) {
      await (_db.delete(_db.appSettings)..where((t) => t.key.equals(key))).go();
    } else {
      await _db
          .into(_db.appSettings)
          .insertOnConflictUpdate(AppSettingRow(key: key, value: value));
    }
  }

  Future<void> writeAll(Map<String, String?> values) =>
      _db.transaction(() async {
        for (final entry in values.entries) {
          await write(entry.key, entry.value);
        }
      });
}
