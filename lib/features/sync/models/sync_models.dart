import '../../../data/models/journal_record.dart';

/// Which way data may travel during a sync.
enum SyncMode { both, uploadOnly, downloadOnly }

/// A valid journal row found in the spreadsheet.
class RemoteRow {
  const RemoteRow(this.rowNumber, this.record);

  /// Only valid for the read it came from; rows move when a sheet is sorted.
  final int rowNumber;
  final JournalRecord record;
}

/// A row that could not be understood. It is reported and never modified.
class MalformedRow {
  const MalformedRow(this.rowNumber, this.reason, {this.recordId});

  final int rowNumber;
  final String reason;
  final String? recordId;

  @override
  String toString() => 'Row $rowNumber: $reason';
}

class RemoteSnapshot {
  const RemoteSnapshot({required this.rows, required this.malformed});

  final List<RemoteRow> rows;
  final List<MalformedRow> malformed;
}

/// The version both sides last agreed on.
class SyncBase {
  const SyncBase(this.fingerprint, this.updatedAt);

  SyncBase.of(JournalRecord record)
    : this(record.fingerprint, record.updatedAt);

  final String fingerprint;
  final int updatedAt;
}

class LocalState {
  const LocalState(this.record, this.base);

  final JournalRecord record;

  /// Null when the record was never synced with this spreadsheet.
  final SyncBase? base;
}

/// A record to store on this device, with the spreadsheet version it is based on.
class LocalWrite {
  const LocalWrite(this.record, this.base);

  final JournalRecord record;
  final SyncBase? base;
}

/// A record to send. A null [rowNumber] means a new row is appended.
class RemotePush {
  const RemotePush(this.record, this.rowNumber);

  final JournalRecord record;
  final int? rowNumber;
}

/// Two versions that timestamps cannot order. [localId] equals the remote id
/// when one record diverged, and differs when two records claim the same day.
class SyncConflict {
  const SyncConflict({required this.localId, required this.remote});

  final String localId;
  final JournalRecord remote;

  bool get isSameRecord => localId == remote.id;
}

enum ConflictChoice { keepLocal, keepRemote, keepBoth }

class SyncPlan {
  const SyncPlan({
    required this.writes,
    required this.pushes,
    required this.conflicts,
    required this.inSync,
    required this.blocked,
  });

  final List<LocalWrite> writes;
  final List<RemotePush> pushes;
  final List<SyncConflict> conflicts;

  /// Records that already match, with the base to remember.
  final Map<String, SyncBase> inSync;

  /// Local records whose spreadsheet row is unreadable, with the reason.
  final Map<String, String> blocked;
}

class SyncReport {
  const SyncReport({
    required this.downloaded,
    required this.uploaded,
    required this.conflicts,
    required this.malformed,
  });

  final int downloaded;
  final int uploaded;
  final int conflicts;
  final List<MalformedRow> malformed;
}

/// Counts shown before the first sync, so nothing happens by surprise.
class SyncPreview {
  const SyncPreview({
    required this.localCount,
    required this.remoteCount,
    required this.toUpload,
    required this.toDownload,
    required this.conflicts,
    required this.malformed,
  });

  final int localCount;
  final int remoteCount;
  final int toUpload;
  final int toDownload;
  final int conflicts;
  final List<MalformedRow> malformed;
}
