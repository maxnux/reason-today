import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/providers.dart';
import '../../../core/utils/dates.dart';
import '../../../data/models/journal_record.dart';

/// The current calendar day. Moves on at midnight and when the app returns to
/// the foreground.
class TodayNotifier extends Notifier<String> {
  Timer? _midnight;

  @override
  String build() {
    ref.onDispose(() => _midnight?.cancel());
    return _arm();
  }

  void refresh() {
    final date = _arm();
    if (date != state) state = date;
  }

  String _arm() {
    final now = ref.read(clockProvider)();
    _midnight?.cancel();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(
      tomorrow.difference(now) + const Duration(seconds: 1),
      refresh,
    );
    return dateKey(now);
  }
}

final todayProvider = NotifierProvider<TodayNotifier, String>(
  TodayNotifier.new,
);

final entryForDateProvider = StreamProvider.autoDispose
    .family<JournalRecord?, String>(
      (ref, date) => ref.watch(journalProvider).watchDate(date),
    );
