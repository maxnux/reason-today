import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/providers.dart';
import '../../../data/models/journal_record.dart';

/// Active statements containing the query, latest first.
final historyProvider = StreamProvider.autoDispose
    .family<List<JournalRecord>, String>(
      (ref, query) => ref.watch(journalProvider).watchHistory(query: query),
    );
