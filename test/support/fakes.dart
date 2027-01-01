import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reason_today/core/services/file_gateway.dart';
import 'package:reason_today/core/services/secret_store.dart';
import 'package:reason_today/data/database/app_database.dart';
import 'package:reason_today/features/google_sheets/authentication/google_auth_service.dart';
import 'package:reason_today/features/notifications/services/reminder_service.dart';
import 'package:reason_today/features/settings/services/app_lock.dart';
import 'package:reason_today/features/speech/services/speech_service.dart';

AppDatabase memoryDatabase() => AppDatabase(
  DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true),
);

class TestClock {
  TestClock([DateTime? start]) : now = start ?? DateTime(2026, 3, 10, 12);

  DateTime now;

  DateTime call() => now;

  void advance(Duration duration) => now = now.add(duration);
}

/// Behaves like the parts of the Google Sheets v4 API the app uses.
class FakeSheets {
  FakeSheets({Map<String, List<List<Object?>>>? worksheets})
    : worksheets = worksheets ?? {'Sheet1': []};

  final Map<String, List<List<Object?>>> worksheets;
  final requests = <String>[];
  final tokens = <String>[];
  bool offline = false;
  int? failWith;
  String? rejectedToken;

  /// Stores the next append but loses the answer on the way back.
  bool loseNextAppendResponse = false;

  /// Runs after the next read, to simulate an edit during a sync.
  Future<void> Function()? afterNextRead;

  http.Client get client => MockClient(_handle);

  List<List<Object?>> get journal => worksheets['Daily Statements']!;

  Map<String, Object?> row(int number) =>
      Map.fromIterables('ABCDEFG'.split(''), journal[number - 1]);

  Future<http.Response> _handle(http.Request request) async {
    if (offline) throw const SocketException('offline');
    final token = request.headers['authorization']!.split(' ').last;
    tokens.add(token);
    final path = Uri.decodeComponent(request.url.path);
    requests.add('${request.method} $path');
    if (token == rejectedToken) return http.Response('{}', 401);
    if (failWith case final status?) return http.Response('{}', status);
    Map<String, Object?> body() =>
        jsonDecode(request.body) as Map<String, Object?>;

    if (path.endsWith('/values:batchUpdate')) {
      assert(body()['valueInputOption'] == 'RAW');
      for (final item in body()['data']! as List) {
        final match = RegExp(
          r"^'(.+)'!A(\d+):G\d+$",
        ).firstMatch((item as Map)['range'] as String)!;
        final rows = worksheets[match[1]]!;
        final index = int.parse(match[2]!) - 1;
        while (rows.length <= index) {
          rows.add([]);
        }
        rows[index] = List.of((item['values'] as List).single as List);
      }
      return _ok({});
    }
    if (path.endsWith(':batchUpdate')) {
      final sheet = ((body()['requests']! as List).single as Map)['addSheet'];
      worksheets[((sheet as Map)['properties'] as Map)['title'] as String] = [];
      return _ok({});
    }
    final values = RegExp(r"/values/'(.+)'!A:G(:append)?$").firstMatch(path);
    if (values != null) {
      final rows = worksheets[values[1]]!;
      if (values[2] == null) {
        // Google leaves out empty cells at the end of a row.
        final answer = _ok({
          'values': [
            for (final row in rows)
              row.reversed.skipWhile((c) => c == '').toList().reversed.toList(),
          ],
        });
        final hook = afterNextRead;
        afterNextRead = null;
        await hook?.call();
        return answer;
      }
      for (final row in body()['values']! as List) {
        rows.add(List.of(row as List));
      }
      if (loseNextAppendResponse) {
        loseNextAppendResponse = false;
        throw const SocketException('connection lost');
      }
      return _ok({});
    }
    return _ok({
      'properties': {'title': 'My journal'},
      'sheets': [
        for (final name in worksheets.keys)
          {
            'properties': {'title': name},
          },
      ],
    });
  }

  static http.Response _ok(Object body) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

class FakeAuth implements GoogleAuthService {
  int serial = 1;
  bool connected = false;
  GoogleAuthException? connectError;
  GoogleAuthException? tokenError;

  String get token => 'token$serial';

  @override
  Future<String?> connect() async {
    if (connectError case final error?) throw error;
    connected = true;
    return 'me@example.com';
  }

  @override
  Future<String> accessToken() async {
    if (tokenError case final error?) throw error;
    return token;
  }

  @override
  Future<void> invalidate(String token) async => serial++;

  @override
  Future<void> disconnect() async => connected = false;
}

class FakeSpeech implements SpeechService {
  OnDeviceSupport support = OnDeviceSupport.installed;
  SpeechListener? listener;
  final starts = <({String locale, bool onDevice})>[];

  @override
  Future<OnDeviceSupport> onDeviceSupport(String locale) async => support;

  @override
  Future<bool> downloadModel(String locale) async => true;

  @override
  Future<void> start({
    required String locale,
    required bool onDevice,
    required SpeechListener listener,
  }) async {
    starts.add((locale: locale, onDevice: onDevice));
    this.listener = listener;
  }

  @override
  Future<void> stop() async => listener?.onDone();

  @override
  Future<void> cancel() async => listener = null;
}

class FakeNotifications implements NotificationGateway {
  final scheduled = <int, ScheduledReminder>{};
  final exactFlags = <bool>[];
  bool allowed = true;
  bool exact = false;
  int cancellations = 0;
  int permissionRequests = 0;
  String zone = 'Asia/Kolkata';
  void Function()? open;

  @override
  Future<void> initialise(void Function() onOpened) async => open = onOpened;

  @override
  Future<bool> isAllowed() async => allowed;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return allowed;
  }

  @override
  Future<bool> canBeExact() async => exact;

  @override
  Future<void> requestExact() async {}

  @override
  Future<void> openSystemSettings() async {}

  @override
  Future<String> timezoneName() async => zone;

  @override
  Future<void> cancelAll() async {
    cancellations++;
    scheduled.clear();
  }

  @override
  Future<void> schedule(
    ScheduledReminder reminder, {
    required bool exact,
  }) async {
    if (scheduled.containsKey(reminder.id)) throw StateError('duplicate');
    scheduled[reminder.id] = reminder;
    exactFlags.add(exact);
  }
}

class MemorySecrets implements SecretStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String? value) async =>
      value == null ? values.remove(key) : values[key] = value;
}

class FakeBiometrics implements BiometricGateway {
  bool available = false;
  bool accepts = true;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> authenticate() async => accepts;
}

class FakeFiles implements FileGateway {
  final saved = <String, Uint8List>{};
  Uint8List? next;

  @override
  Future<bool> save(String name, Uint8List bytes, String mimeType) async {
    saved[name] = bytes;
    return true;
  }

  @override
  Future<Uint8List?> pick() async => next;
}
