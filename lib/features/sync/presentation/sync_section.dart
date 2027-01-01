import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/errors/app_exception.dart';
import '../../../shared/widgets/dialogs.dart';
import '../models/sync_models.dart';
import '../providers/sync_controller.dart';

/// The Google Sheets part of Settings.
class SyncSection extends ConsumerWidget {
  const SyncSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncControllerProvider).valueOrNull;
    if (status == null) return const SizedBox(height: 72);
    final counts =
        ref.watch(syncCountsProvider).valueOrNull ??
        (pending: 0, failed: 0, conflicts: 0);
    final controller = ref.read(syncControllerProvider.notifier);
    final colors = Theme.of(context).colorScheme;

    Future<void> connect() async {
      if (!status.connected) {
        final agreed = await confirm(
          context,
          title: 'Connect Google Sheets?',
          message:
              'Your statements will be sent to Google and stored in a '
              'spreadsheet you choose. Google asks for access to your '
              'spreadsheets; this app only opens the one you pick.',
          action: 'Continue',
        );
        if (!agreed || !context.mounted) return;
      }
      try {
        await controller.connect();
      } catch (error) {
        // Too long and too important for a message that disappears.
        if (context.mounted) {
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Not connected'),
              content: Text(userMessage(error)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('OK'),
                ),
              ],
            ),
          );
        }
        return;
      }
      if (status.target == null && context.mounted) {
        await context.push('/sheet-setup');
      }
    }

    Future<void> sync(SyncMode mode) => guarded(context, () async {
      final report = await controller.syncNow(mode: mode);
      if (report == null || !context.mounted) return;
      showMessage(context, switch (mode) {
        SyncMode.both =>
          'Synced. Sent ${report.uploaded}, received ${report.downloaded}.',
        SyncMode.uploadOnly => 'Backup finished. Sent ${report.uploaded}.',
        SyncMode.downloadOnly =>
          'Restore finished. Received ${report.downloaded}.',
      });
    });

    if (!status.connected) {
      return Column(
        children: [
          ListTile(
            leading: const Icon(Icons.cloud_off_outlined),
            title: const Text('Disconnected'),
            subtitle: Text(
              status.spreadsheetName == null
                  ? 'Optional online backup in your own private spreadsheet.'
                  : 'Last used: ${status.spreadsheetName}',
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.tonal(
                onPressed: connect,
                child: const Text('Connect Google Account'),
              ),
            ),
          ),
        ],
      );
    }

    final last = status.lastSuccess;
    final ready = status.canSync && !status.running;
    return Column(
      children: [
        ListTile(
          leading: Icon(Icons.cloud_done_outlined, color: colors.primary),
          title: const Text('Connected'),
          subtitle: status.email == null ? null : Text(status.email!),
          trailing: TextButton(
            onPressed: () async {
              final agreed = await confirm(
                context,
                title: 'Disconnect Google?',
                message:
                    'Syncing stops. Statements on this phone and in the '
                    'spreadsheet both stay.',
                action: 'Disconnect',
              );
              if (agreed) await controller.disconnect();
            },
            child: const Text('Disconnect'),
          ),
        ),
        if (status.needsReconnect)
          ListTile(
            leading: Icon(Icons.warning_amber, color: colors.error),
            title: const Text('Google access has ended'),
            subtitle: const Text('Tap to connect again. Nothing is lost.'),
            onTap: connect,
          ),
        ListTile(
          leading: const Icon(Icons.table_view_outlined),
          title: Text(status.spreadsheetName ?? 'Choose a spreadsheet'),
          subtitle: Text(
            status.target == null
                ? 'Paste its link or ID.'
                : !status.started
                ? 'Setup is not finished. Tap to continue.'
                : 'Worksheet: ${status.target!.worksheet}',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/sheet-setup'),
        ),
        if (status.target != null && status.started) ...[
          ListTile(
            title: const Text('Last successful sync'),
            subtitle: Text(
              last == null
                  ? 'Not yet'
                  : DateFormat('d MMM yyyy, h:mm a').format(last),
            ),
          ),
          ListTile(
            title: Text('Waiting: ${counts.pending}'),
            subtitle: Text('Failed: ${counts.failed}'),
          ),
          if (status.error != null && !status.needsReconnect)
            ListTile(
              leading: Icon(Icons.error_outline, color: colors.error),
              title: const Text('Last attempt did not finish'),
              subtitle: Text(status.error!),
            ),
          if (counts.conflicts > 0)
            ListTile(
              leading: Icon(Icons.call_split, color: colors.error),
              title: Text('Needs your decision: ${counts.conflicts}'),
              subtitle: const Text('Two versions of a statement exist.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/conflicts'),
            ),
          if (status.malformed.isNotEmpty)
            ExpansionTile(
              leading: const Icon(Icons.report_outlined),
              title: Text('Unreadable rows: ${status.malformed.length}'),
              subtitle: const Text('Left unchanged in the spreadsheet.'),
              children: [
                for (final row in status.malformed.take(20))
                  ListTile(dense: true, title: Text('$row')),
              ],
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.tonal(
                  onPressed: ready ? () => sync(SyncMode.both) : null,
                  child: Text(status.running ? 'Syncing…' : 'Sync Now'),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: ready
                            ? () => sync(SyncMode.uploadOnly)
                            : null,
                        child: const Text('Backup Now'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: ready
                            ? () => sync(SyncMode.downloadOnly)
                            : null,
                        child: const Text('Restore'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
