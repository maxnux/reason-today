import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/utils/dates.dart';
import '../../../data/models/journal_record.dart';
import '../../today/providers/today_providers.dart';
import '../providers/history_providers.dart';
import 'history_screen.dart';

/// A month grid starting on Monday, with the selected day's statement below.
class MonthCalendar extends ConsumerStatefulWidget {
  const MonthCalendar({super.key});

  @override
  ConsumerState<MonthCalendar> createState() => _MonthCalendarState();
}

class _MonthCalendarState extends ConsumerState<MonthCalendar> {
  late String _selected = ref.read(todayProvider);
  late DateTime _month = _firstOfMonth(tryParseDateKey(_selected)!);

  static DateTime _firstOfMonth(DateTime date) =>
      DateTime(date.year, date.month);

  void _move(int months) =>
      setState(() => _month = DateTime(_month.year, _month.month + months));

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final records = {
      for (final record
          in ref.watch(historyProvider('')).valueOrNull ??
              const <JournalRecord>[])
        record.entryDate: record,
    };
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final leading = _month.weekday - 1;
    final text = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous month',
              onPressed: () => _move(-1),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                DateFormat('MMMM yyyy').format(_month),
                textAlign: TextAlign.center,
                style: text.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Next month',
              onPressed: () => _move(1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        ExcludeSemantics(
          child: Row(
            children: [
              for (final day in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(
                  child: Text(
                    day,
                    textAlign: TextAlign.center,
                    style: text.labelMedium,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        GridView.count(
          crossAxisCount: 7,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (var i = 0; i < leading; i++) const SizedBox.shrink(),
            for (var day = 1; day <= days; day++)
              _dayCell(
                DateTime(_month.year, _month.month, day),
                records,
                today,
              ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Divider(),
        ),
        _details(records[_selected], today),
      ],
    );
  }

  Widget _dayCell(
    DateTime date,
    Map<String, JournalRecord> records,
    String today,
  ) {
    final key = dateKey(date);
    return _Day(
      key: ValueKey(key),
      date: date,
      recorded: records.containsKey(key),
      selected: key == _selected,
      today: key == today,
      onTap: () => setState(() => _selected = key),
    );
  }

  Widget _details(JournalRecord? record, String today) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                DateFormat(
                  'EEEE, d MMMM yyyy',
                ).format(tryParseDateKey(_selected)!),
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            if (record != null) EntryMenu(record: record),
          ],
        ),
        const SizedBox(height: 4),
        if (record == null && _selected.compareTo(today) > 0)
          Text(
            'This day has not come yet.',
            style: TextStyle(color: colors.onSurfaceVariant),
          )
        else if (record == null) ...[
          Text(
            'Nothing was written on this day.',
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            onPressed: () => context.push('/write/$_selected'),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Write for this day'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => context.push('/voice/$_selected'),
            icon: const Icon(Icons.mic_none),
            label: const Text('Record for this day'),
          ),
        ] else
          SelectableText(
            record.statement,
            style: AppTheme.words(context, size: 19),
          ),
      ],
    );
  }
}

class _Day extends StatelessWidget {
  const _Day({
    required this.date,
    required this.recorded,
    required this.selected,
    required this.today,
    required this.onTap,
    super.key,
  });

  final DateTime date;
  final bool recorded;
  final bool selected;
  final bool today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label:
          '${DateFormat('d MMMM').format(date)}, '
          '${recorded ? 'has a statement' : 'empty'}'
          '${today ? ', today' : ''}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Material(
          color: recorded ? colors.primaryContainer : Colors.transparent,
          shape: CircleBorder(
            side: selected
                ? BorderSide(color: colors.primary, width: 2)
                : BorderSide.none,
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Center(
              child: Text(
                '${date.day}',
                style: TextStyle(
                  color: recorded
                      ? colors.onPrimaryContainer
                      : colors.onSurfaceVariant,
                  fontWeight: recorded || today ? FontWeight.w700 : null,
                  decoration: today ? TextDecoration.underline : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
