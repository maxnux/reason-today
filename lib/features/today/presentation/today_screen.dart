import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/services/providers.dart';
import '../../../core/utils/dates.dart';
import '../../../data/models/journal_record.dart';
import '../../../shared/widgets/dialogs.dart';
import '../providers/today_providers.dart';

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final date = tryParseDateKey(today)!;
    final entry = ref.watch(entryForDateProvider(today));
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Reason Today',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${DateFormat('EEEE').format(date)}, '
                          '${DateFormat('d MMMM yyyy').format(date)}',
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        SizedBox(height: constraints.maxHeight * 0.2),
                        entry.when(
                          data: (record) => record == null
                              ? _Empty(date: today)
                              : _Written(record: record),
                          loading: () => const SizedBox(height: 240),
                          error: (_, _) => const Text(
                            'The journal could not be opened. Close the app '
                            'and open it again.',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Question extends StatelessWidget {
  const _Question({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      "What's the reason today?",
      style: AppTheme.words(context, size: size).copyWith(height: 1.2),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.date});

  final String date;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const _Question(size: 42),
      const SizedBox(height: 56),
      FilledButton.icon(
        onPressed: () => context.push('/voice/$date'),
        icon: const Icon(Icons.mic_none),
        label: const Text('Record with Voice'),
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: () => context.push('/write/$date'),
        icon: const Icon(Icons.edit_outlined),
        label: const Text('Write Something'),
      ),
    ],
  );
}

class _Written extends ConsumerWidget {
  const _Written({required this.record});

  final JournalRecord record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final date = record.entryDate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Question(size: 30),
        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.only(left: 20),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: Theme.of(context).colorScheme.primary,
                width: 2,
              ),
            ),
          ),
          child: SelectableText(
            record.statement,
            style: AppTheme.words(context, size: 22),
          ),
        ),
        const SizedBox(height: 32),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: () => context.push('/write/$date'),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Edit'),
            ),
            OutlinedButton.icon(
              onPressed: () => _replace(context),
              icon: const Icon(Icons.refresh),
              label: const Text('Replace'),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
                minimumSize: const Size(64, 52),
              ),
              onPressed: () async {
                if (!await confirmDelete(context) || !context.mounted) return;
                await guarded(
                  context,
                  () => ref.read(journalProvider).delete(record.id),
                );
              },
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _replace(BuildContext context) async {
    final route = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                "Today's statement stays until you save the new one.",
              ),
            ),
            ListTile(
              leading: const Icon(Icons.mic_none),
              title: const Text('Record with Voice'),
              onTap: () => Navigator.pop(context, 'voice'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Write Something'),
              onTap: () => Navigator.pop(context, 'write'),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (route == null || !context.mounted) return;
    await context.push('/$route/${record.entryDate}?replace=1');
  }
}
