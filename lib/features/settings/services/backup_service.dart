import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/utils/dates.dart';
import '../../../data/database/app_database.dart';
import '../../../data/models/journal_record.dart';
import '../../../data/repositories/journal_repository.dart';

enum ExportFormat {
  json('application/json'),
  csv('text/csv'),
  txt('text/plain'),
  sqlite('application/vnd.sqlite3');

  const ExportFormat(this.mimeType);

  final String mimeType;
}

/// What a backup file would do, worked out before anything is written.
class RestorePlan {
  const RestorePlan({
    required this.additions,
    required this.clashes,
    required this.unchanged,
    required this.unreadable,
  });

  final List<JournalRecord> additions;

  /// Records whose day already holds a different statement on this device.
  final List<JournalRecord> clashes;
  final int unchanged;
  final int unreadable;
}

class BackupService {
  BackupService(this._db, this._journal, this._clock, this._temporaryDirectory);

  final AppDatabase _db;
  final JournalRepository _journal;
  final Clock _clock;
  final Future<Directory> Function() _temporaryDirectory;

  static const _format = 'reason-today-backup';
  static const _version = 1;

  String fileName(ExportFormat format) =>
      'reason-today-${dateKey(_clock())}.${format.name}';

  Future<Uint8List> export(ExportFormat format) async => switch (format) {
    ExportFormat.json => _text(await _json()),
    // The byte order mark makes Excel read Hindi correctly.
    ExportFormat.csv => _text('\uFEFF${await _csv()}'),
    ExportFormat.txt => _text(await _plainText()),
    ExportFormat.sqlite => await _database(),
  };

  static Uint8List _text(String text) => utf8.encode(text);

  Future<String> _json() async => const JsonEncoder.withIndent('  ').convert({
    'format': _format,
    'version': _version,
    'exported_at': _clock().toUtc().toIso8601String(),
    'entries': [
      for (final record in await _journal.allRecords()) record.toJson(),
    ],
  });

  Future<String> _csv() async {
    String quote(String value) => '"${value.replaceAll('"', '""')}"';
    String time(int millis) => DateTime.fromMillisecondsSinceEpoch(
      millis,
      isUtc: true,
    ).toIso8601String();
    return [
      'Date,Day,Statement,Input Type,Created At,Updated At',
      for (final record in await _journal.allRecords(includeDeleted: false))
        [
          record.entryDate,
          DateFormat('EEEE').format(tryParseDateKey(record.entryDate)!),
          quote(record.statement),
          record.inputType.name,
          time(record.createdAt),
          time(record.updatedAt),
        ].join(','),
      '',
    ].join('\r\n');
  }

  Future<String> _plainText() async {
    final date = DateFormat('EEEE, d MMMM yyyy');
    return [
      'Reason Today',
      '',
      for (final record in await _journal.allRecords(
        includeDeleted: false,
      )) ...[
        date.format(tryParseDateKey(record.entryDate)!),
        record.statement,
        '',
      ],
    ].join('\n');
  }

  Future<T> _withTemporaryFile<T>(Future<T> Function(File file) action) async {
    final directory = await (await _temporaryDirectory()).createTemp('backup');
    try {
      return await action(File(p.join(directory.path, 'journal.sqlite')));
    } finally {
      await directory.delete(recursive: true);
    }
  }

  /// A consistent copy of the database, without preferences or Google details.
  Future<Uint8List> _database() => _withTemporaryFile((file) async {
    await _db.customStatement('VACUUM INTO ?', [file.path]);
    final copy = sqlite3.open(file.path);
    try {
      copy
        ..execute('DELETE FROM app_settings')
        ..execute('DELETE FROM sync_metadata')
        ..execute('DELETE FROM sync_conflicts')
        ..execute('VACUUM');
    } finally {
      copy.close();
    }
    return file.readAsBytes();
  });

  /// Reads a `.json` or `.sqlite` backup and compares it with the journal.
  Future<RestorePlan> inspect(Uint8List bytes) async {
    final rows = await _readRows(bytes);
    final records = <String, JournalRecord>{};
    final days = <String>{};
    var unreadable = 0;
    for (final row in rows) {
      final record = _parse(row);
      final duplicateDay =
          record != null && !record.isDeleted && !days.add(record.entryDate);
      if (record == null || duplicateDay || records.containsKey(record.id)) {
        unreadable++;
      } else {
        records[record.id] = record;
      }
    }

    final existing = {
      for (final record in await _journal.allRecords()) record.id: record,
    };
    final byDate = {
      for (final record in existing.values)
        if (!record.isDeleted) record.entryDate: record,
    };
    final additions = <JournalRecord>[];
    final clashes = <JournalRecord>[];
    var unchanged = 0;
    for (final record in records.values) {
      // Restoring brings statements back. It never deletes one.
      if (record.isDeleted) continue;
      final sameId = existing[record.id];
      final sameDay = byDate[record.entryDate];
      if (sameDay != null && sameDay.statement == record.statement) {
        unchanged++;
      } else if (sameDay != null || (sameId != null && !sameId.isDeleted)) {
        clashes.add(record);
      } else {
        additions.add(record);
      }
    }
    return RestorePlan(
      additions: additions,
      clashes: clashes,
      unchanged: unchanged,
      unreadable: unreadable,
    );
  }

  /// Adds what is missing. Days that clash are replaced only if
  /// [replaceClashes] is set.
  Future<int> restore(RestorePlan plan, {required bool replaceClashes}) async {
    final chosen = [...plan.additions, if (replaceClashes) ...plan.clashes];
    await _db.transaction(() async {
      for (final record in chosen) {
        final now = epochMillis(_clock);
        final sameDay = await _journal.findByDate(record.entryDate);
        if (sameDay != null && sameDay.id != record.id) {
          await _journal.writeQueued(sameDay.asTombstone(now));
        }
        final previous = (await (_db.select(
          _db.dailyEntries,
        )..where((t) => t.id.equals(record.id))).getSingleOrNull())?.updatedAt;
        // A restored version is a new decision, so it must win the next sync.
        final stamp = [
          record.updatedAt,
          if (previous != null) ...[previous + 1, now],
        ].reduce((a, b) => a > b ? a : b);
        await _journal.writeQueued(record.copyWith(updatedAt: stamp));
      }
    });
    if (chosen.isNotEmpty) _journal.notifyChanged();
    return chosen.length;
  }

  static const _unknownFile = AppException(
    'This is not a Reason Today backup. Choose a .json or .sqlite file that '
    'this app created.',
  );

  Future<List<Object?>> _readRows(Uint8List bytes) async {
    if (bytes.length > 16 &&
        ascii.decode(bytes.sublist(0, 15), allowInvalid: true) ==
            'SQLite format 3') {
      return _readDatabase(bytes);
    }
    try {
      final json = jsonDecode(utf8.decode(bytes));
      if (json is! Map ||
          json['format'] != _format ||
          json['entries'] is! List) {
        throw _unknownFile;
      }
      final version = json['version'];
      if (version is! int || version > _version) {
        throw const AppException(
          'This backup was made by a newer version of the app.',
        );
      }
      return json['entries'] as List;
    } on FormatException {
      throw _unknownFile;
    }
  }

  Future<List<Object?>> _readDatabase(Uint8List bytes) => _withTemporaryFile((
    file,
  ) async {
    await file.writeAsBytes(bytes);
    Database? copy;
    try {
      copy = sqlite3.open(file.path, mode: OpenMode.readOnly);
      final check = copy.select('PRAGMA integrity_check').first.values.first;
      if (check != 'ok') {
        throw const AppException('This backup file is damaged.');
      }
      return [
        for (final row in copy.select('SELECT * FROM daily_entries'))
          Map<String, Object?>.from(row),
      ];
    } on SqliteException {
      throw _unknownFile;
    } finally {
      copy?.close();
    }
  });

  static JournalRecord? _parse(Object? row) {
    if (row is! Map) return null;
    final id = row['id'];
    final date = row['entry_date'];
    final statement = row['statement'];
    final type = row['input_type'];
    final created = row['created_at'];
    final updated = row['updated_at'];
    final deleted = row['deleted_at'];
    if (id is! String ||
        !Uuid.isValidUUID(fromString: id) ||
        date is! String ||
        tryParseDateKey(date) == null ||
        statement is! String ||
        type is! String ||
        InputType.tryParse(type) == null ||
        created is! int ||
        updated is! int ||
        (deleted != null && deleted is! int) ||
        (deleted == null && statement.trim().isEmpty)) {
      return null;
    }
    return JournalRecord(
      id: id.toLowerCase(),
      entryDate: date.trim(),
      statement: statement,
      inputType: InputType.tryParse(type)!,
      createdAt: created,
      updatedAt: updated,
      deletedAt: deleted as int?,
    );
  }
}
