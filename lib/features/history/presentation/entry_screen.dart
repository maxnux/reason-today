import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/utils/dates.dart';
import '../../today/providers/today_providers.dart';
import 'history_screen.dart';

/// One statement in full.
class EntryScreen extends ConsumerWidget {
  const EntryScreen({required this.date, super.key});

  final String date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final record = ref.watch(entryForDateProvider(date)).valueOrNull;
    return Scaffold(
      appBar: AppBar(
        title: Text(DateFormat('d MMMM yyyy').format(tryParseDateKey(date)!)),
        actions: [if (record != null) EntryMenu(record: record)],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 16, 28, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                DateFormat('EEEE').format(tryParseDateKey(date)!),
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              SelectableText(
                record?.statement ?? 'Nothing is written on this day.',
                style: AppTheme.words(context, size: 22),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
