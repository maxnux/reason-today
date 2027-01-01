import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../data/database/app_database.dart';
import '../../data/repositories/journal_repository.dart';
import '../../data/repositories/settings_repository.dart';
import '../../features/google_sheets/authentication/google_auth_service.dart';
import '../../features/google_sheets/authentication/google_sign_in_auth_service.dart';
import '../../features/google_sheets/services/sheets_api.dart';
import '../../features/notifications/services/reminder_service.dart';
import '../../features/settings/services/app_lock.dart';
import '../../features/settings/services/backup_service.dart';
import '../../features/speech/services/android_speech_service.dart';
import '../../features/speech/services/speech_service.dart';
import '../../features/sync/services/sync_service.dart';
import '../../features/sync/services/sync_store.dart';
import '../utils/dates.dart';
import 'file_gateway.dart';
import 'secret_store.dart';

/// Opened in `main` before the first frame.
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw StateError('databaseProvider must be overridden'),
);

final clockProvider = Provider<Clock>((ref) => DateTime.now);

final journalProvider = Provider<JournalRepository>((ref) {
  final repository = JournalRepository(
    ref.watch(databaseProvider),
    ref.watch(clockProvider),
  );
  ref.onDispose(repository.dispose);
  return repository;
});

final settingsRepositoryProvider = Provider(
  (ref) => SettingsRepository(ref.watch(databaseProvider)),
);

final httpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

final googleAuthProvider = Provider<GoogleAuthService>(
  (ref) => GoogleSignInAuthService(ref.watch(httpClientProvider)),
);

final syncStoreProvider = Provider(
  (ref) => SyncStore(
    ref.watch(databaseProvider),
    ref.watch(journalProvider),
    ref.watch(clockProvider),
  ),
);

final syncServiceProvider = Provider(
  (ref) => SyncService(
    SheetsApi(ref.watch(httpClientProvider)),
    ref.watch(googleAuthProvider),
    ref.watch(syncStoreProvider),
  ),
);

/// Emits true whenever the phone has some network connection.
final connectivityProvider = StreamProvider<bool>(
  (ref) => Connectivity().onConnectivityChanged.map(
    (results) => results.any((result) => result != ConnectivityResult.none),
  ),
);

final speechProvider = Provider<SpeechService>((ref) => AndroidSpeechService());

final notificationGatewayProvider = Provider<NotificationGateway>(
  (ref) => AndroidNotificationGateway(),
);

final reminderServiceProvider = Provider(
  (ref) => ReminderService(
    ref.watch(notificationGatewayProvider),
    ref.watch(clockProvider),
  ),
);

final secretStoreProvider = Provider<SecretStore>((ref) => SecureSecretStore());

final biometricsProvider = Provider<BiometricGateway>(
  (ref) => DeviceBiometrics(),
);

final appLockProvider = Provider(
  (ref) => AppLock(ref.watch(secretStoreProvider), ref.watch(clockProvider)),
);

final fileGatewayProvider = Provider<FileGateway>((ref) => SystemFileGateway());

final backupServiceProvider = Provider(
  (ref) => BackupService(
    ref.watch(databaseProvider),
    ref.watch(journalProvider),
    ref.watch(clockProvider),
    getTemporaryDirectory,
  ),
);
