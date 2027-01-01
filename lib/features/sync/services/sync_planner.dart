import '../../../data/models/journal_record.dart';
import '../models/sync_models.dart';

/// Decides what has to change on each side. Pure: reads nothing, writes nothing.
///
/// Rules, in order:
/// 1. Equal content is in sync, whatever the timestamps say.
/// 2. A row edited by hand in the spreadsheet (content changed, `Updated At`
///    untouched) is accepted if this device did not change the record since
///    the last sync, and is a conflict otherwise.
/// 3. The later `Updated At` wins. Deletions are ordinary versions.
/// 4. Equal timestamps with different content are a conflict.
/// 5. Two different active records for one day are a conflict, unless their
///    text is identical; then the older record stays and the other becomes a
///    tombstone.
/// 6. `Created At` never changes once a record exists on this device.
///
/// A row missing from the spreadsheet is not a deletion; it is uploaded again.
SyncPlan planSync({
  required Map<String, LocalState> local,
  required RemoteSnapshot remote,
  required int now,
  SyncMode mode = SyncMode.both,
}) {
  final download = mode != SyncMode.uploadOnly;
  final upload = mode != SyncMode.downloadOnly;

  final remoteById = <String, RemoteRow>{};
  for (final row in remote.rows) {
    final known = remoteById[row.record.id];
    if (known == null || row.record.updatedAt > known.record.updatedAt) {
      remoteById[row.record.id] = row;
    }
  }

  final blocked = <String, String>{
    for (final row in remote.malformed)
      if (local.containsKey(row.recordId) &&
          !remoteById.containsKey(row.recordId))
        row.recordId!: 'Row ${row.rowNumber} in the sheet: ${row.reason}',
  };

  final current = {
    for (final entry in local.entries) entry.key: entry.value.record,
  };
  final activeByDate = {
    for (final record in current.values)
      if (!record.isDeleted) record.entryDate: record.id,
  };
  final writes = <String, LocalWrite>{};
  final pushes = <String>{};
  final conflicts = <SyncConflict>[];
  final inSync = <String, SyncBase>{};

  void setLocal(JournalRecord record) {
    final previous = current[record.id];
    if (previous != null && activeByDate[previous.entryDate] == record.id) {
      activeByDate.remove(previous.entryDate);
    }
    current[record.id] = record;
    if (!record.isDeleted) activeByDate[record.entryDate] = record.id;
    final row = remoteById[record.id];
    writes[record.id] = LocalWrite(
      record,
      row == null ? null : SyncBase.of(row.record),
    );
    inSync.remove(record.id);
  }

  void addConflict(String localId, JournalRecord incoming) {
    conflicts.add(SyncConflict(localId: localId, remote: incoming));
  }

  /// Returns true when [incoming] may be stored as it is.
  bool dayIsFree(JournalRecord incoming) {
    if (incoming.isDeleted) return true;
    final otherId = activeByDate[incoming.entryDate];
    if (otherId == null || otherId == incoming.id) return true;
    final other = current[otherId]!;
    if (other.statement != incoming.statement) {
      addConflict(otherId, incoming);
    } else if (mode == SyncMode.both) {
      final keepOther =
          other.createdAt < incoming.createdAt ||
          (other.createdAt == incoming.createdAt &&
              other.id.compareTo(incoming.id) < 0);
      final loser = keepOther ? incoming : other;
      setLocal(loser.asTombstone(now));
      pushes.add(loser.id);
      if (!keepOther) {
        setLocal(incoming);
        pushes.remove(incoming.id);
      }
    }
    return false;
  }

  // Deletions first, so a freed day does not look like a clash.
  final incomingRows = remoteById.values.toList()
    ..sort((a, b) {
      if (a.record.isDeleted != b.record.isDeleted) {
        return a.record.isDeleted ? -1 : 1;
      }
      return a.record.updatedAt.compareTo(b.record.updatedAt);
    });

  for (final row in incomingRows) {
    final theirs = row.record;
    final state = local[theirs.id];
    final ours = current[theirs.id];

    if (ours == null || state == null) {
      if (dayIsFree(theirs) && download) setLocal(theirs);
      continue;
    }

    final base = state.base;
    if (ours.fingerprint == theirs.fingerprint) {
      if (theirs.updatedAt > ours.updatedAt) {
        if (download) {
          setLocal(theirs.copyWith(createdAt: ours.createdAt));
        }
      } else if (theirs.updatedAt < ours.updatedAt) {
        pushes.add(ours.id);
      } else {
        inSync[ours.id] = SyncBase.of(theirs);
      }
      continue;
    }

    final editedByHand =
        base != null &&
        theirs.updatedAt == base.updatedAt &&
        theirs.fingerprint != base.fingerprint;
    if (editedByHand) {
      final changedHere =
          ours.fingerprint != base.fingerprint ||
          ours.updatedAt != base.updatedAt;
      if (changedHere) {
        addConflict(ours.id, theirs);
      } else if (download && dayIsFree(theirs)) {
        // A fresh timestamp lets other devices see the manual edit too.
        setLocal(
          theirs.copyWith(
            createdAt: ours.createdAt,
            updatedAt: now > theirs.updatedAt ? now : theirs.updatedAt + 1,
          ),
        );
        pushes.add(ours.id);
      }
    } else if (theirs.updatedAt > ours.updatedAt) {
      if (download && dayIsFree(theirs)) {
        setLocal(theirs.copyWith(createdAt: ours.createdAt));
      }
    } else if (theirs.updatedAt < ours.updatedAt) {
      pushes.add(ours.id);
    } else {
      addConflict(ours.id, theirs);
    }
  }

  for (final state in local.values) {
    final id = state.record.id;
    if (remoteById.containsKey(id) || blocked.containsKey(id)) continue;
    final record = current[id]!;
    if (record.isDeleted && state.base == null) {
      // Deleted before the spreadsheet ever knew about it.
      pushes.remove(id);
      inSync[id] = SyncBase.of(record);
      continue;
    }
    pushes.add(id);
  }

  final waiting = {
    for (final conflict in conflicts) ...[conflict.localId, conflict.remote.id],
  };
  return SyncPlan(
    writes: writes.values.toList(),
    pushes: [
      if (upload)
        for (final id in pushes)
          if (!waiting.contains(id) && !blocked.containsKey(id))
            RemotePush(current[id]!, remoteById[id]?.rowNumber),
    ],
    conflicts: conflicts,
    inSync: inSync,
    blocked: blocked,
  );
}
