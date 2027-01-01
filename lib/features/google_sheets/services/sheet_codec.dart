import 'package:uuid/uuid.dart';

import '../../../core/utils/dates.dart';
import '../../../data/models/journal_record.dart';
import '../../sync/models/sync_models.dart';

const sheetHeader = [
  'Record ID',
  'Entry Date',
  'Statement',
  'Input Type',
  'Created At',
  'Updated At',
  'Deleted At',
];

/// Google Sheets refuses cells longer than this.
const maxCellLength = 50000;

enum WorksheetState { missing, empty, ready, foreign }

WorksheetState inspectHeader(List<List<Object?>> values) {
  final hasContent = values.any((row) => row.any((c) => '${c ?? ''}' != ''));
  if (!hasContent) return WorksheetState.empty;
  final header = [
    for (final cell in values.first) '$cell'.trim().toLowerCase(),
  ];
  while (header.isNotEmpty && header.last.isEmpty) {
    header.removeLast();
  }
  final expected = [for (final name in sheetHeader) name.toLowerCase()];
  return header.length == expected.length &&
          List.generate(
            expected.length,
            (i) => header[i] == expected[i],
          ).every((same) => same)
      ? WorksheetState.ready
      : WorksheetState.foreign;
}

List<Object> encodeRow(JournalRecord record) => [
  record.id,
  record.entryDate,
  record.statement,
  record.inputType.name,
  _iso(record.createdAt),
  _iso(record.updatedAt),
  if (record.deletedAt case final deletedAt?) _iso(deletedAt) else '',
];

String _iso(int millis) =>
    DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true).toIso8601String();

/// Reads all rows below the header. Blank rows are ignored.
RemoteSnapshot decodeRows(List<List<Object?>> values) {
  final rows = <RemoteRow>[];
  final malformed = <MalformedRow>[];
  for (var index = 1; index < values.length; index++) {
    final cells = values[index];
    final number = index + 1;
    Object? cell(int i) => i < cells.length ? cells[i] : null;
    String text(int i) => '${cell(i) ?? ''}';
    if (List.generate(7, text).every((value) => value.trim().isEmpty)) continue;

    final id = text(0).trim().toLowerCase();
    if (!Uuid.isValidUUID(fromString: id)) {
      malformed.add(MalformedRow(number, 'Record ID is not valid.'));
      continue;
    }
    void reject(String reason) =>
        malformed.add(MalformedRow(number, reason, recordId: id));

    final date = _date(cell(1));
    final type = InputType.tryParse(text(3));
    final created = _timestamp(cell(4));
    final updated = _timestamp(cell(5));
    final deletedText = text(6).trim();
    final deleted = deletedText.isEmpty ? null : _timestamp(cell(6));
    final statement = text(2).replaceAll('\r\n', '\n');
    if (date == null) {
      reject('Entry Date is not a date like 2026-01-31.');
    } else if (type == null) {
      reject('Input Type must be text or voice.');
    } else if (created == null || updated == null) {
      reject('Created At or Updated At is not a valid time.');
    } else if (deletedText.isNotEmpty && deleted == null) {
      reject('Deleted At is not a valid time.');
    } else if (deleted == null && statement.trim().isEmpty) {
      reject('Statement is empty.');
    } else {
      rows.add(
        RemoteRow(
          number,
          JournalRecord(
            id: id,
            entryDate: date,
            statement: deleted == null ? statement : '',
            inputType: type,
            createdAt: created,
            updatedAt: updated,
            deletedAt: deleted,
          ),
        ),
      );
    }
  }
  return RemoteSnapshot(rows: rows, malformed: malformed);
}

/// Sheets turns a date typed by hand into the number of days since 1899-12-30.
DateTime _fromSerial(num serial) => DateTime.utc(
  1899,
  12,
  30,
).add(Duration(milliseconds: (serial * Duration.millisecondsPerDay).round()));

String? _date(Object? cell) {
  if (cell is num) {
    return cell > 1 && cell < 2958466 ? dateKey(_fromSerial(cell)) : null;
  }
  final parsed = tryParseDateKey('${cell ?? ''}');
  return parsed == null ? null : dateKey(parsed);
}

int? _timestamp(Object? cell) {
  if (cell is num) {
    if (cell > 100000000000 && cell < 100000000000000) return cell.toInt();
    return cell > 1 && cell < 2958466
        ? _fromSerial(cell).millisecondsSinceEpoch
        : null;
  }
  final text = '${cell ?? ''}'.trim();
  if (text.isEmpty) return null;
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  // A time without a zone is UTC, like every other time in the sheet.
  final utc = parsed.isUtc
      ? parsed
      : DateTime.tryParse('${text}Z') ?? parsed.toUtc();
  return utc.millisecondsSinceEpoch;
}
