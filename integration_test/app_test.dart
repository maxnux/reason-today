import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:reason_today/app/app.dart';
import 'package:reason_today/core/services/providers.dart';
import 'package:reason_today/data/database/app_database.dart';
import 'package:reason_today/data/repositories/settings_repository.dart';

/// Runs on a phone or emulator with the real SQLite file and real reminder
/// scheduling. Use a device without a journal: today's statement is replaced.
///
///     flutter test integration_test
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a statement survives a restart of the app', (tester) async {
    Future<AppDatabase> launch() async {
      final database = await AppDatabase.open();
      // The system permission dialog cannot be answered by this test.
      await SettingsRepository(
        database,
      ).write('reminder_permission_asked', 'true');
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [databaseProvider.overrideWithValue(database)],
          child: const ReasonTodayApp(),
        ),
      );
      await tester.pumpAndSettle();
      return database;
    }

    expect((await getApplicationSupportDirectory()).existsSync(), isTrue);
    final first = await launch();
    expect(find.text("What's the reason today?"), findsOneWidget);
    final write = find.text('Write Something');
    await tester.tap(write.evaluate().isEmpty ? find.text('Edit') : write);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'आज का integration test.');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('आज का integration test.'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await first.close();
    final second = await launch();
    expect(find.text('आज का integration test.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await second.close();
  });
}
