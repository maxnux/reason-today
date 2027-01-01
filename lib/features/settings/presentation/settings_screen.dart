import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/providers.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../notifications/services/reminder_service.dart';
import '../../sync/presentation/sync_section.dart';
import '../../sync/providers/sync_controller.dart';
import '../providers/lock_controller.dart';
import '../providers/reminder_controller.dart';
import '../services/app_lock.dart';
import '../services/backup_service.dart';
import 'pin_dialog.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: const [
              SectionTitle('Notifications'),
              _Reminders(),
              SectionTitle('Google Sheets'),
              SyncSection(),
              SectionTitle('Privacy'),
              _Privacy(),
              SectionTitle('Data'),
              _Data(),
            ],
          ),
        ),
      ),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    ),
  );
}

class _Reminders extends ConsumerWidget {
  const _Reminders();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(reminderControllerProvider).valueOrNull ??
        const ReminderSettings();
    final permission = ref.watch(reminderPermissionProvider).valueOrNull;
    final controller = ref.read(reminderControllerProvider.notifier);
    final gateway = ref.read(notificationGatewayProvider);
    final time = TimeOfDay(hour: settings.hour, minute: settings.minute);

    return Column(
      children: [
        SwitchListTile(
          title: const Text('Daily reminder'),
          subtitle: const Text('Skipped on days you have already written.'),
          value: settings.enabled,
          onChanged: (enabled) => guarded(context, () async {
            await controller.save(settings.copyWith(enabled: enabled));
            if (enabled) {
              await gateway.requestPermission();
              ref.invalidate(reminderPermissionProvider);
            }
          }),
        ),
        ListTile(
          enabled: settings.enabled,
          title: const Text('Reminder time'),
          trailing: Text(
            time.format(context),
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          onTap: () async {
            final picked = await showTimePicker(
              context: context,
              initialTime: time,
            );
            if (picked == null || !context.mounted) return;
            await guarded(
              context,
              () => controller.save(
                settings.copyWith(hour: picked.hour, minute: picked.minute),
              ),
            );
          },
        ),
        if (settings.enabled && permission != null) ...[
          if (!permission.allowed)
            ListTile(
              leading: const Icon(Icons.notifications_off_outlined),
              title: const Text('Notifications are blocked'),
              subtitle: const Text('Tap to allow them in the phone settings.'),
              onTap: gateway.openSystemSettings,
            )
          else if (!permission.exact)
            ListTile(
              leading: const Icon(Icons.schedule),
              title: const Text('The reminder may arrive late'),
              subtitle: const Text(
                'Android may delay it to save battery. Tap to allow exact '
                'timing.',
              ),
              onTap: gateway.requestExact,
            ),
        ],
      ],
    );
  }
}

class _Privacy extends ConsumerWidget {
  const _Privacy();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(lockControllerProvider).valueOrNull;
    final controller = ref.read(lockControllerProvider.notifier);
    final biometrics =
        ref.watch(biometricsAvailableProvider).valueOrNull ?? false;
    final enabled = lock?.enabled ?? false;

    Future<void> changePin() async {
      final pin = await askForNewPin(context);
      if (pin == null || !context.mounted) return;
      await guarded(context, () => controller.setPin(pin));
    }

    /// The lock can only be weakened by someone who knows the PIN.
    Future<bool> pinConfirmed() async {
      final pin = await askForPin(context);
      if (pin == null) return false;
      final result = await ref.read(appLockProvider).verify(pin);
      if (result is PinAccepted) return true;
      if (context.mounted) showMessage(context, 'Wrong PIN.');
      return false;
    }

    return Column(
      children: [
        SwitchListTile(
          title: const Text('PIN lock'),
          subtitle: const Text('Asks for a PIN when the app opens.'),
          value: enabled,
          onChanged: lock == null
              ? null
              : (on) async {
                  if (on) return changePin();
                  if (await pinConfirmed()) await controller.remove();
                },
        ),
        if (enabled) ...[
          ListTile(
            title: const Text('Change PIN'),
            onTap: () async {
              if (await pinConfirmed()) await changePin();
            },
          ),
          if (biometrics)
            SwitchListTile(
              title: const Text('Fingerprint or face'),
              subtitle: const Text('The PIN keeps working too.'),
              value: lock!.biometrics,
              onChanged: controller.setBiometrics,
            ),
        ],
        const _OnlineSpeech(),
        const ListTile(
          leading: Icon(Icons.phone_android),
          title: Text('Your statements stay on this phone'),
          subtitle: Text(
            'There is no account, no server, no advertising and no tracking. '
            'Voice recordings are never stored.',
          ),
        ),
        const ListTile(
          leading: Icon(Icons.cloud_outlined),
          title: Text('Unless you connect Google Sheets'),
          subtitle: Text(
            'Then your statements are also sent to Google and stored in your '
            'own spreadsheet. Keep that spreadsheet private: anyone you share '
            'it with can read your journal.',
          ),
        ),
      ],
    );
  }
}

class _OnlineSpeech extends ConsumerStatefulWidget {
  const _OnlineSpeech();

  @override
  ConsumerState<_OnlineSpeech> createState() => _OnlineSpeechState();
}

class _OnlineSpeechState extends ConsumerState<_OnlineSpeech> {
  static const _key = 'speech_online_allowed';
  bool _allowed = false;

  @override
  void initState() {
    super.initState();
    ref.read(settingsRepositoryProvider).read(_key).then((value) {
      if (mounted) setState(() => _allowed = value == 'true');
    });
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    title: const Text('Online speech recognition'),
    subtitle: const Text(
      'Used only when this phone cannot recognise the language offline. Your '
      'voice may then be sent to the speech service of the phone.',
    ),
    value: _allowed,
    onChanged: (value) async {
      setState(() => _allowed = value);
      await ref.read(settingsRepositoryProvider).write(_key, '$value');
    },
  );
}

class _Data extends ConsumerWidget {
  const _Data();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> export(ExportFormat format) => guarded(context, () async {
      final service = ref.read(backupServiceProvider);
      final saved = await ref
          .read(fileGatewayProvider)
          .save(
            service.fileName(format),
            await service.export(format),
            format.mimeType,
          );
      if (saved && context.mounted) showMessage(context, 'File saved.');
    });

    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.save_alt),
          title: const Text('Back up to a file'),
          subtitle: const Text('A complete copy of the database.'),
          onTap: () => export(ExportFormat.sqlite),
        ),
        ListTile(
          leading: const Icon(Icons.restore),
          title: const Text('Restore from a file'),
          subtitle: const Text('Reads a database backup or a JSON export.'),
          onTap: () => _restore(context, ref),
        ),
        ListTile(
          leading: const Icon(Icons.data_object),
          title: const Text('Export JSON'),
          onTap: () => export(ExportFormat.json),
        ),
        ListTile(
          leading: const Icon(Icons.table_chart_outlined),
          title: const Text('Export CSV'),
          onTap: () => export(ExportFormat.csv),
        ),
        ListTile(
          leading: const Icon(Icons.notes),
          title: const Text('Export TXT'),
          onTap: () => export(ExportFormat.txt),
        ),
        ListTile(
          leading: const Icon(Icons.delete_forever_outlined),
          iconColor: Theme.of(context).colorScheme.error,
          textColor: Theme.of(context).colorScheme.error,
          title: const Text('Clear data'),
          onTap: () => _clear(context, ref),
        ),
      ],
    );
  }

  Future<void> _restore(BuildContext context, WidgetRef ref) => guarded(
    context,
    () async {
      final bytes = await ref.read(fileGatewayProvider).pick();
      if (bytes == null) return;
      final service = ref.read(backupServiceProvider);
      final plan = await service.inspect(bytes);
      if (!context.mounted) return;
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => RestoreDialog(plan: plan),
      );
      if (replace == null) return;
      final count = await service.restore(plan, replaceClashes: replace);
      if (context.mounted) {
        showMessage(
          context,
          count == 1 ? '1 statement restored.' : '$count statements restored.',
        );
      }
    },
  );

  Future<void> _clear(BuildContext context, WidgetRef ref) async {
    final agreed = await confirm(
      context,
      title: 'Clear all statements?',
      message:
          'Every statement on this phone is erased, and Google Sheets is '
          'disconnected. Your spreadsheet and your backup files are not '
          'touched. This cannot be undone.',
      action: 'Clear data',
      destructive: true,
    );
    if (!agreed || !context.mounted) return;
    await guarded(context, () async {
      await ref.read(syncControllerProvider.notifier).forgetSpreadsheet();
      await ref.read(journalProvider).clearAll();
      await ref.read(reminderControllerProvider.notifier).apply();
      if (context.mounted) showMessage(context, 'All statements erased.');
    });
  }
}

/// Explains what a backup file contains. Returns whether clashing days are
/// replaced, or null when cancelled.
class RestoreDialog extends StatefulWidget {
  const RestoreDialog({required this.plan, super.key});

  final RestorePlan plan;

  @override
  State<RestoreDialog> createState() => _RestoreDialogState();
}

class _RestoreDialogState extends State<RestoreDialog> {
  bool _replace = false;

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final hasWork =
        plan.additions.isNotEmpty || (_replace && plan.clashes.isNotEmpty);
    return AlertDialog(
      title: const Text('Restore this backup?'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('New statements: ${plan.additions.length}'),
          Text('Already here: ${plan.unchanged}'),
          Text('Days with different text: ${plan.clashes.length}'),
          if (plan.unreadable > 0)
            Text('Skipped, not readable: ${plan.unreadable}'),
          if (plan.clashes.isNotEmpty)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Replace those days with the backup'),
              subtitle: const Text('What is on this phone now is lost.'),
              value: _replace,
              onChanged: (value) => setState(() => _replace = value!),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: hasWork ? () => Navigator.pop(context, _replace) : null,
          child: const Text('Restore'),
        ),
      ],
    );
  }
}
