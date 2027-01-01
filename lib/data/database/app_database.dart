import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'tables/tables.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [DailyEntries, SyncMetadata, SyncConflicts, AppSettings])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  static const fileName = 'reason_today.sqlite';

  /// Opens the database in the app's private support directory.
  static Future<AppDatabase> open() async {
    final directory = await getApplicationSupportDirectory();
    return AppDatabase(
      NativeDatabase.createInBackground(File(p.join(directory.path, fileName))),
    );
  }

  /// Raise this by one for every schema change, and add the matching step to
  /// [upgradeSteps]. Never edit a step that has already been released.
  @override
  int get schemaVersion => 1;

  /// Upgrade steps keyed by the version they produce.
  Map<int, Future<void> Function(Migrator m)> get upgradeSteps => const {};

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) => transaction(() async {
      for (var version = from + 1; version <= to; version++) {
        final step = upgradeSteps[version];
        if (step == null) {
          throw StateError('No migration to schema version $version');
        }
        await step(m);
      }
    }),
  );
}
