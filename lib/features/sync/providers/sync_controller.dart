import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/services/providers.dart';
import '../../../core/utils/dates.dart';
import '../../google_sheets/authentication/google_auth_service.dart';
import '../../google_sheets/services/sheets_api.dart';
import '../models/sync_models.dart';
import '../services/sync_service.dart';
import '../services/sync_store.dart';

class SyncStatus {
  const SyncStatus({
    this.connected = false,
    this.email,
    this.target,
    this.spreadsheetName,
    this.started = false,
    this.running = false,
    this.lastSuccess,
    this.error,
    this.needsReconnect = false,
    this.malformed = const [],
  });

  final bool connected;
  final String? email;
  final SheetTarget? target;
  final String? spreadsheetName;

  /// True once the user chose how the first sync should go. Nothing is sent or
  /// fetched automatically before that.
  final bool started;
  final bool running;
  final DateTime? lastSuccess;
  final String? error;
  final bool needsReconnect;
  final List<MalformedRow> malformed;

  bool get canSync => connected && target != null && started;

  SyncStatus copyWith({
    bool? connected,
    String? email,
    bool? started,
    bool? running,
    DateTime? lastSuccess,
    String? Function()? error,
    bool? needsReconnect,
    List<MalformedRow>? malformed,
  }) => SyncStatus(
    connected: connected ?? this.connected,
    email: email ?? this.email,
    target: target,
    spreadsheetName: spreadsheetName,
    started: started ?? this.started,
    running: running ?? this.running,
    lastSuccess: lastSuccess ?? this.lastSuccess,
    error: error == null ? this.error : error(),
    needsReconnect: needsReconnect ?? this.needsReconnect,
    malformed: malformed ?? this.malformed,
  );
}

/// 30 s, 1 min, 2 min and so on, up to 30 min.
Duration retryDelay(int failures) {
  final seconds = 30 * (1 << (failures - 1).clamp(0, 6));
  return Duration(seconds: seconds.clamp(30, 1800));
}

final syncCountsProvider = StreamProvider<SyncCounts>(
  (ref) => ref.watch(syncStoreProvider).watchCounts(),
);

final syncConflictsProvider = StreamProvider<List<OpenConflict>>(
  (ref) => ref.watch(syncStoreProvider).watchConflicts(),
);

final syncControllerProvider =
    AsyncNotifierProvider<SyncController, SyncStatus>(SyncController.new);

/// Decides when to sync and remembers the connection. The queue itself is in
/// SQLite, so closing the app at any moment loses nothing.
class SyncController extends AsyncNotifier<SyncStatus> {
  static const _connected = 'google_connected';
  static const _email = 'google_email';
  static const _sheetId = 'sheet_id';
  static const _sheetName = 'sheet_name';
  static const _worksheet = 'sheet_worksheet';
  static const _started = 'sync_started';
  static const _lastSuccess = 'sync_last_success';
  static const _failures = 'sync_failures';

  Timer? _retry;
  Timer? _debounce;
  bool _again = false;
  Completer<void>? _active;

  SyncStatus get _status => state.requireValue;

  @override
  Future<SyncStatus> build() async {
    final settings = ref.watch(settingsRepositoryProvider);
    final changes = ref.watch(journalProvider).localChanges.listen((_) {
      // Waits a moment so that quick successive edits become one upload.
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 800), syncIfPossible);
    });
    ref.listen(connectivityProvider, (previous, next) {
      if (next.valueOrNull == true && previous?.valueOrNull != true) {
        syncIfPossible();
      }
    });
    ref.onDispose(() {
      changes.cancel();
      _retry?.cancel();
      _debounce?.cancel();
    });

    final id = await settings.read(_sheetId);
    final last = int.tryParse(await settings.read(_lastSuccess) ?? '');
    return SyncStatus(
      connected: await settings.read(_connected) == 'true',
      email: await settings.read(_email),
      target: id == null
          ? null
          : SheetTarget(
              id,
              await settings.read(_worksheet) ?? defaultWorksheet,
            ),
      spreadsheetName: await settings.read(_sheetName),
      started: await settings.read(_started) == 'true',
      lastSuccess: last == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(last),
    );
  }

  Future<void> connect() async {
    await future;
    final email = await ref.read(googleAuthProvider).connect();
    await ref.read(settingsRepositoryProvider).writeAll({
      _connected: 'true',
      _email: email,
    });
    state = AsyncData(
      SyncStatus(
        connected: true,
        email: email,
        target: _status.target,
        spreadsheetName: _status.spreadsheetName,
        started: _status.started,
        lastSuccess: _status.lastSuccess,
      ),
    );
    unawaited(syncIfPossible());
  }

  /// Checks that the spreadsheet exists and can be opened.
  Future<(String id, SpreadsheetInfo info)> findSpreadsheet(
    String linkOrId,
  ) async {
    final id = parseSpreadsheetId(linkOrId);
    if (id == null) {
      throw const AppException(
        'That does not look like a Google Sheets link or ID.',
      );
    }
    return (id, await ref.read(syncServiceProvider).openSpreadsheet(id));
  }

  /// Prepares the worksheet and reports what a first sync would do. Nothing
  /// from the journal is sent yet.
  Future<SyncPreview> useWorksheet(
    String id,
    SpreadsheetInfo info,
    String worksheet,
  ) async {
    final service = ref.read(syncServiceProvider);
    final target = SheetTarget(id, worksheet);
    await service.prepareWorksheet(target, info);

    final previous = _status.target;
    final changed =
        previous?.spreadsheetId != id || previous?.worksheet != worksheet;
    await _active?.future;
    if (changed) await ref.read(syncStoreProvider).resetForNewSpreadsheet();
    final started = !changed && _status.started;
    await ref.read(settingsRepositoryProvider).writeAll({
      _sheetId: id,
      _sheetName: info.title,
      _worksheet: worksheet,
      _started: '$started',
      if (changed) _lastSuccess: null,
    });
    state = AsyncData(
      SyncStatus(
        connected: true,
        email: _status.email,
        target: target,
        spreadsheetName: info.title,
        started: started,
        lastSuccess: changed ? null : _status.lastSuccess,
      ),
    );
    return service.preview(target);
  }

  /// Runs the first sync the way the user chose, then keeps both sides in step.
  Future<SyncReport?> start(SyncMode mode) async {
    await ref.read(settingsRepositoryProvider).write(_started, 'true');
    state = AsyncData(_status.copyWith(started: true));
    return syncNow(mode: mode);
  }

  /// An automatic sync. Silent when there is nothing to sync with.
  Future<void> syncIfPossible() async {
    final status = await future;
    if (!status.canSync || status.needsReconnect) return;
    if (_active != null) {
      _again = true;
      return;
    }
    try {
      await _run(SyncMode.both);
    } on AppException {
      // Already shown in the status; the retry timer is running.
    }
  }

  /// A sync the user asked for. Waits for one that is already running, and
  /// reports failures to the caller.
  Future<SyncReport?> syncNow({SyncMode mode = SyncMode.both}) async {
    final status = await future;
    if (!status.canSync) return null;
    while (_active != null) {
      await _active!.future;
    }
    return _run(mode);
  }

  Future<SyncReport> _run(SyncMode mode) async {
    final active = _active = Completer<void>();
    final settings = ref.read(settingsRepositoryProvider);
    final target = _status.target!;
    _retry?.cancel();
    state = AsyncData(_status.copyWith(running: true));
    try {
      final report = await ref
          .read(syncServiceProvider)
          .sync(target, mode: mode);
      final now = ref.read(clockProvider)();
      await settings.writeAll({
        _lastSuccess: '${epochMillis(() => now)}',
        _failures: null,
      });
      state = AsyncData(
        _status.copyWith(
          running: false,
          lastSuccess: now,
          error: () => null,
          needsReconnect: false,
          malformed: report.malformed,
        ),
      );
      return report;
    } catch (error) {
      final reconnect =
          (error is GoogleAuthException &&
              error.kind == AuthErrorKind.reconnect) ||
          (error is SheetsException && error.kind == SheetsErrorKind.auth);
      state = AsyncData(
        _status.copyWith(
          running: false,
          error: () => userMessage(error),
          needsReconnect: reconnect,
        ),
      );
      final temporary =
          (error is SheetsException && error.isTemporary) ||
          (error is GoogleAuthException &&
              error.kind == AuthErrorKind.unavailable);
      if (temporary) {
        final failures =
            (int.tryParse(await settings.read(_failures) ?? '') ?? 0) + 1;
        await settings.write(_failures, '$failures');
        _retry = Timer(retryDelay(failures), syncIfPossible);
      }
      if (error is AppException) rethrow;
      throw AppException(userMessage(error));
    } finally {
      _active = null;
      active.complete();
      if (_again) {
        _again = false;
        unawaited(syncIfPossible());
      }
    }
  }

  /// Stops syncing and gives up Google access. Statements on this phone and in
  /// the spreadsheet both stay as they are.
  Future<void> disconnect() async {
    await future;
    _retry?.cancel();
    _again = false;
    while (_active != null) {
      await _active!.future;
    }
    await ref.read(settingsRepositoryProvider).writeAll({
      _connected: null,
      _email: null,
      _failures: null,
    });
    state = AsyncData(
      SyncStatus(
        target: _status.target,
        spreadsheetName: _status.spreadsheetName,
        started: _status.started,
        lastSuccess: _status.lastSuccess,
      ),
    );
    try {
      await ref.read(googleAuthProvider).disconnect();
    } catch (_) {
      // Offline or already revoked. The app no longer uses the account anyway.
    }
  }

  /// Forgets the spreadsheet too, so that erased data is not downloaded again.
  Future<void> forgetSpreadsheet() async {
    await disconnect();
    await ref.read(settingsRepositoryProvider).writeAll({
      _sheetId: null,
      _sheetName: null,
      _worksheet: null,
      _started: null,
      _lastSuccess: null,
    });
    state = const AsyncData(SyncStatus());
  }
}
