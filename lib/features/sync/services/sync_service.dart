import '../../../core/errors/app_exception.dart';
import '../../../data/models/journal_record.dart';
import '../../google_sheets/authentication/google_auth_service.dart';
import '../../google_sheets/services/sheet_codec.dart';
import '../../google_sheets/services/sheets_api.dart';
import '../models/sync_models.dart';
import 'sync_store.dart';

const defaultWorksheet = 'Daily Statements';

/// The worksheet this device syncs with.
class SheetTarget {
  const SheetTarget(this.spreadsheetId, this.worksheet);

  final String spreadsheetId;
  final String worksheet;
}

/// Runs one sync from start to finish. Scheduling and retries live elsewhere.
class SyncService {
  SyncService(this._api, this._auth, this._store);

  final SheetsApi _api;
  final GoogleAuthService _auth;
  final SyncStore _store;

  /// Runs [call] with an access token, renewing it once if Google rejects it.
  Future<T> _authorised<T>(Future<T> Function(String token) call) async {
    final token = await _auth.accessToken();
    try {
      return await call(token);
    } on SheetsException catch (error) {
      if (error.kind != SheetsErrorKind.auth) rethrow;
      await _auth.invalidate(token);
      return call(await _auth.accessToken());
    }
  }

  Future<SpreadsheetInfo> openSpreadsheet(String spreadsheetId) =>
      _authorised((token) => _api.getSpreadsheet(token, spreadsheetId));

  /// Creates the worksheet or its header if needed. Refuses a worksheet that
  /// already holds something else, without touching it.
  Future<void> prepareWorksheet(
    SheetTarget target,
    SpreadsheetInfo info,
  ) async {
    if (!info.worksheets.contains(target.worksheet)) {
      await _authorised(
        (t) => _api.addWorksheet(t, target.spreadsheetId, target.worksheet),
      );
    }
    final rows = await _readRows(target);
    switch (inspectHeader(rows)) {
      case WorksheetState.ready:
        return;
      case WorksheetState.foreign:
        throw _foreign(target);
      case WorksheetState.empty || WorksheetState.missing:
        await _authorised(
          (t) => _api.updateRows(t, target.spreadsheetId, target.worksheet, {
            1: sheetHeader,
          }),
        );
    }
  }

  Future<List<List<Object?>>> _readRows(SheetTarget target) => _authorised(
    (t) => _api.readRows(t, target.spreadsheetId, target.worksheet),
  );

  static AppException _foreign(SheetTarget target) => AppException(
    'The worksheet "${target.worksheet}" has other content in its first row, '
    'so nothing was changed. Choose another worksheet.',
  );

  Future<RemoteSnapshot> _fetch(SheetTarget target) async {
    final rows = await _readRows(target);
    if (inspectHeader(rows) != WorksheetState.ready) throw _foreign(target);
    return decodeRows(rows);
  }

  Future<SyncPreview> preview(SheetTarget target) async =>
      _store.preview(await _fetch(target));

  Future<SyncReport> sync(
    SheetTarget target, {
    SyncMode mode = SyncMode.both,
  }) async {
    final remote = await _fetch(target);
    final plan = await _store.reconcile(remote, mode);

    final tooLong = [
      for (final push in plan.pushes)
        if (push.record.statement.length > maxCellLength) push.record.id,
    ];
    if (tooLong.isNotEmpty) {
      await _store.markFailed(
        tooLong,
        'Longer than the $maxCellLength characters a Google Sheets cell holds.',
      );
    }
    final pushes = [
      for (final push in plan.pushes)
        if (!tooLong.contains(push.record.id)) push,
    ];
    if (pushes.isNotEmpty) await _upload(target, pushes);

    return SyncReport(
      downloaded: plan.writes.length,
      uploaded: pushes.length,
      conflicts: plan.conflicts.length,
      malformed: remote.malformed,
    );
  }

  Future<void> _upload(SheetTarget target, List<RemotePush> pushes) async {
    final ids = [for (final push in pushes) push.record.id];
    try {
      // Updates go first: appending could move rows, updating never does.
      final updates = {
        for (final push in pushes)
          if (push.rowNumber != null) push.rowNumber!: encodeRow(push.record),
      };
      final additions = [
        for (final push in pushes)
          if (push.rowNumber == null) encodeRow(push.record),
      ];
      if (updates.isNotEmpty) {
        await _authorised(
          (t) => _api.updateRows(
            t,
            target.spreadsheetId,
            target.worksheet,
            updates,
          ),
        );
      }
      if (additions.isNotEmpty) {
        await _authorised(
          (t) => _api.appendRows(
            t,
            target.spreadsheetId,
            target.worksheet,
            additions,
          ),
        );
      }

      // Only what can be read back counts as synced.
      final stored = {
        for (final row in (await _fetch(target)).rows)
          '${row.record.id}/${row.record.updatedAt}/${row.record.fingerprint}',
      };
      final confirmed = <JournalRecord>[];
      final missing = <String>[];
      for (final push in pushes) {
        final record = push.record;
        final key = '${record.id}/${record.updatedAt}/${record.fingerprint}';
        stored.contains(key) ? confirmed.add(record) : missing.add(record.id);
      }
      await _store.confirmUploaded(confirmed);
      if (missing.isNotEmpty) {
        await _store.markFailed(missing, 'Google did not confirm the upload.');
        throw const SheetsException(
          SheetsErrorKind.busy,
          'Some statements were not confirmed by Google. Trying again soon.',
        );
      }
    } on AppException catch (error) {
      if (error is! SheetsException || error.kind != SheetsErrorKind.busy) {
        await _store.markFailed(ids, error.message);
      }
      rethrow;
    }
  }
}
