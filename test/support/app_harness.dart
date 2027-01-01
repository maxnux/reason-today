import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reason_today/app/app.dart';
import 'package:reason_today/core/services/providers.dart';
import 'package:reason_today/data/database/app_database.dart';
import 'package:reason_today/data/repositories/journal_repository.dart';

import 'fakes.dart';

/// The whole app with every platform service replaced.
class AppHarness {
  final AppDatabase db = memoryDatabase();
  final clock = TestClock();
  final sheets = FakeSheets();
  final auth = FakeAuth();
  final speech = FakeSpeech();
  final notifications = FakeNotifications();
  final secrets = MemorySecrets();
  final biometrics = FakeBiometrics();
  final files = FakeFiles();
  late final journal = JournalRepository(db, clock.call);

  List<Override> get overrides => [
    databaseProvider.overrideWithValue(db),
    clockProvider.overrideWithValue(clock.call),
    journalProvider.overrideWithValue(journal),
    httpClientProvider.overrideWithValue(sheets.client),
    googleAuthProvider.overrideWithValue(auth),
    connectivityProvider.overrideWith((ref) => const Stream.empty()),
    speechProvider.overrideWithValue(speech),
    notificationGatewayProvider.overrideWithValue(notifications),
    secretStoreProvider.overrideWithValue(secrets),
    biometricsProvider.overrideWithValue(biometrics),
    fileGatewayProvider.overrideWithValue(files),
  ];

  Future<void> launch(
    WidgetTester tester, {
    Size size = const Size(412, 892),
    Brightness brightness = Brightness.light,
  }) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      ProviderScope(overrides: overrides, child: const ReasonTodayApp()),
    );
    await tester.pumpAndSettle();
  }

  /// Unmounts the app so its timers end, then closes the database.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  }
}

/// A widget test that runs in the full app.
void testApp(
  String description,
  Future<void> Function(WidgetTester tester, AppHarness app) body,
) => testWidgets(description, (tester) async {
  final app = AppHarness();
  await body(tester, app);
  await app.close(tester);
});
