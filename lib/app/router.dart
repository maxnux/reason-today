import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/utils/dates.dart';
import '../features/history/presentation/entry_screen.dart';
import '../features/history/presentation/history_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/speech/presentation/voice_screen.dart';
import '../features/sync/presentation/conflicts_screen.dart';
import '../features/sync/presentation/sheet_setup_screen.dart';
import '../features/today/presentation/editor_screen.dart';
import '../features/today/presentation/today_screen.dart';

String? _validDate(BuildContext context, GoRouterState state) =>
    tryParseDateKey(state.pathParameters['date'] ?? '') == null ? '/' : null;

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => _Tabs(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/', builder: (_, _) => const TodayScreen()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/history',
                builder: (_, _) => const HistoryScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                builder: (_, _) => const SettingsScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/write/:date',
        redirect: _validDate,
        builder: (_, state) => EditorScreen(
          date: state.pathParameters['date']!,
          transcript: state.extra as String?,
          replacing: state.uri.queryParameters.containsKey('replace'),
        ),
      ),
      GoRoute(
        path: '/voice/:date',
        redirect: _validDate,
        builder: (_, state) => VoiceScreen(date: state.pathParameters['date']!),
      ),
      GoRoute(
        path: '/entry/:date',
        redirect: _validDate,
        builder: (_, state) => EntryScreen(date: state.pathParameters['date']!),
      ),
      GoRoute(
        path: '/sheet-setup',
        builder: (_, _) => const SheetSetupScreen(),
      ),
      GoRoute(path: '/conflicts', builder: (_, _) => const ConflictsScreen()),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

class _Tabs extends StatelessWidget {
  const _Tabs({required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: shell,
    bottomNavigationBar: NavigationBar(
      selectedIndex: shell.currentIndex,
      onDestinationSelected: (index) =>
          shell.goBranch(index, initialLocation: index == shell.currentIndex),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.edit_note_outlined),
          selectedIcon: Icon(Icons.edit_note),
          label: 'Today',
        ),
        NavigationDestination(
          icon: Icon(Icons.history_outlined),
          selectedIcon: Icon(Icons.history),
          label: 'History',
        ),
        NavigationDestination(
          icon: Icon(Icons.settings_outlined),
          selectedIcon: Icon(Icons.settings),
          label: 'Settings',
        ),
      ],
    ),
  );
}
