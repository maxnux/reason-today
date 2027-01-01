import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/services/providers.dart';
import '../features/settings/presentation/lock_screen.dart';
import '../features/settings/providers/lock_controller.dart';
import '../features/settings/providers/reminder_controller.dart';
import '../features/sync/providers/sync_controller.dart';
import '../features/today/providers/today_providers.dart';
import 'router.dart';
import 'theme/app_theme.dart';

class ReasonTodayApp extends ConsumerStatefulWidget {
  const ReasonTodayApp({super.key});

  @override
  ConsumerState<ReasonTodayApp> createState() => _ReasonTodayAppState();
}

class _ReasonTodayAppState extends ConsumerState<ReasonTodayApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  Future<void> _start() async {
    unawaited(ref.read(syncControllerProvider.notifier).syncIfPossible());
    try {
      await ref.read(notificationGatewayProvider).initialise(_openToday);
      final reminders = ref.read(reminderControllerProvider.notifier);
      await reminders.askOnce();
      await reminders.apply(force: true);
    } catch (error) {
      // The journal works without reminders; Settings shows their state.
      debugPrint('Reminders could not be scheduled: ${error.runtimeType}');
    }
  }

  void _openToday() {
    ref.read(todayProvider.notifier).refresh();
    ref.read(routerProvider).go('/');
  }

  void _updateReminders() => unawaited(
    ref.read(reminderControllerProvider.notifier).apply().catchError((_) {}),
  );

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref.read(lockControllerProvider.notifier).onLifecycle(state);
    if (state == AppLifecycleState.resumed) {
      ref.read(todayProvider.notifier).refresh();
      ref
        ..invalidate(reminderPermissionProvider)
        ..invalidate(biometricsAvailableProvider);
      _updateReminders();
      unawaited(ref.read(syncControllerProvider.notifier).syncIfPossible());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Today's statement decides whether tonight's reminder is needed.
    ref.listen(
      entryForDateProvider(ref.watch(todayProvider)),
      (_, _) => _updateReminders(),
    );
    final lock = ref.watch(lockControllerProvider);
    return MaterialApp.router(
      title: 'Reason Today',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      routerConfig: ref.watch(routerProvider),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('en', 'IN'), Locale('en')],
      builder: (context, child) {
        final state = lock.valueOrNull;
        // A secure storage failure must not reveal the journal.
        final locked = state?.locked ?? true;
        final covered = locked || (state?.covered ?? false);
        return Stack(
          fit: StackFit.expand,
          children: [
            // Stays alive underneath, so an unfinished text is not lost.
            Offstage(
              offstage: covered,
              child: TickerMode(enabled: !covered, child: child!),
            ),
            if (lock.hasError)
              const _StorageError()
            else if (state != null && locked)
              const LockScreen()
            else if (covered)
              ColoredBox(color: Theme.of(context).colorScheme.surface),
          ],
        );
      },
    );
  }
}

class _StorageError extends ConsumerWidget {
  const _StorageError();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Material(
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'The secure storage of this phone could not be read, so the '
              'journal stays locked.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => ref.invalidate(lockControllerProvider),
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    ),
  );
}
