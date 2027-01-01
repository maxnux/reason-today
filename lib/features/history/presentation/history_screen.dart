import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/services/providers.dart';
import '../../../core/utils/dates.dart';
import '../../../data/models/journal_record.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/input_chooser.dart';
import '../../today/providers/today_providers.dart';
import '../providers/history_providers.dart';
import 'month_calendar.dart';

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  final _search = TextEditingController();
  bool _calendar = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// A day that already has a statement is opened instead of overwritten.
  Future<void> _addPreviousDay() async {
    final today = tryParseDateKey(ref.read(todayProvider))!;
    final picked = await showDatePicker(
      context: context,
      helpText: 'Which day?',
      firstDate: DateTime(1900),
      lastDate: today,
      initialDate: DateTime(today.year, today.month, today.day - 1),
    );
    if (picked == null) return;
    final date = dateKey(picked);
    final existing = await ref.read(journalProvider).findByDate(date);
    if (!mounted) return;
    if (existing != null) {
      await context.push('/entry/$date');
    } else {
      await chooseInput(
        context,
        date,
        message: DateFormat('EEEE, d MMMM yyyy').format(picked),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim();
    return Scaffold(
      appBar: AppBar(
        title: const Text('History'),
        actions: [
          IconButton(
            tooltip: 'Add a previous day',
            icon: const Icon(Icons.add),
            onPressed: _addPreviousDay,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Timeline')),
                      ButtonSegment(value: true, label: Text('Calendar')),
                    ],
                    selected: {_calendar},
                    onSelectionChanged: (value) =>
                        setState(() => _calendar = value.single),
                  ),
                ),
                if (!_calendar)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'Search statements',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                icon: const Icon(Icons.close),
                                onPressed: () => setState(_search.clear),
                              ),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                Expanded(
                  child: _calendar
                      ? const MonthCalendar()
                      : _Timeline(query: query),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Timeline extends ConsumerWidget {
  const _Timeline({required this.query});

  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = ref.watch(historyProvider(query));
    return records.when(
      data: (list) => list.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  query.isEmpty
                      ? 'Your statements will appear here, one for each day.'
                      : 'No statement contains "$query".',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: list.length,
              separatorBuilder: (_, _) =>
                  const Divider(indent: 20, endIndent: 20),
              itemBuilder: (context, index) => _Tile(record: list[index]),
            ),
      loading: () => const SizedBox.shrink(),
      error: (_, _) =>
          const Center(child: Text('The journal could not be read.')),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.record});

  final JournalRecord record;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.fromLTRB(20, 10, 4, 10),
    onTap: () => context.push('/entry/${record.entryDate}'),
    title: Text(
      DateFormat('EEEE, d MMM yyyy').format(tryParseDateKey(record.entryDate)!),
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
    subtitle: Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        record.statement,
        maxLines: 4,
        overflow: TextOverflow.ellipsis,
        style: AppTheme.words(context, size: 17),
      ),
    ),
    trailing: EntryMenu(record: record),
  );
}

/// Edit and Delete for one record.
class EntryMenu extends ConsumerWidget {
  const EntryMenu({required this.record, super.key});

  final JournalRecord record;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PopupMenuButton<String>(
    tooltip: 'Edit or delete',
    onSelected: (choice) async {
      if (choice == 'edit') {
        await context.push('/write/${record.entryDate}');
      } else if (await confirmDelete(context) && context.mounted) {
        await guarded(
          context,
          () => ref.read(journalProvider).delete(record.id),
        );
      }
    },
    itemBuilder: (_) => const [
      PopupMenuItem(value: 'edit', child: Text('Edit')),
      PopupMenuItem(value: 'delete', child: Text('Delete')),
    ],
  );
}
