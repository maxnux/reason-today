import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/services/providers.dart';
import '../../../core/utils/dates.dart';
import '../../../data/models/journal_record.dart';
import '../../../shared/widgets/dialogs.dart';
import '../models/sync_models.dart';
import '../providers/sync_controller.dart';
import '../services/sync_store.dart';

/// Shows both versions of each conflict and lets the user choose.
class ConflictsScreen extends ConsumerWidget {
  const ConflictsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conflicts = ref.watch(syncConflictsProvider).valueOrNull ?? const [];
    return Scaffold(
      appBar: AppBar(title: const Text('Two versions')),
      body: SafeArea(
        child: conflicts.isEmpty
            ? const Center(child: Text('Nothing left to decide.'))
            : ListView.separated(
                padding: const EdgeInsets.all(20),
                itemCount: conflicts.length,
                separatorBuilder: (_, _) => const Divider(height: 48),
                itemBuilder: (context, index) => _Conflict(conflicts[index]),
              ),
      ),
    );
  }
}

class _Conflict extends ConsumerWidget {
  const _Conflict(this.conflict);

  final OpenConflict conflict;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final (:local, :remote) = conflict;

    Widget version(String label, JournalRecord record) => Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          Text(
            record.isDeleted ? 'Deleted' : record.statement,
            style: AppTheme.words(context, size: 18),
          ),
        ],
      ),
    );

    Future<void> choose(ConflictChoice choice) => guarded(
      context,
      () => ref.read(syncStoreProvider).resolve(conflict, choice),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          DateFormat(
            'EEEE, d MMMM yyyy',
          ).format(tryParseDateKey(local.entryDate)!),
          style: theme.textTheme.titleMedium,
        ),
        version('On this phone', local),
        version('In the spreadsheet', remote),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: () => choose(ConflictChoice.keepLocal),
          child: const Text('Keep the one on this phone'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => choose(ConflictChoice.keepRemote),
          child: const Text('Keep the one in the spreadsheet'),
        ),
        if (!local.isDeleted && !remote.isDeleted) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => choose(ConflictChoice.keepBoth),
            child: const Text('Join both texts'),
          ),
        ],
      ],
    );
  }
}
