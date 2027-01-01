import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../shared/widgets/dialogs.dart';
import '../providers/sync_controller.dart';

/// Opens Google's permission window. Returns whether access was given; a
/// refusal is explained in a dialog, because it is too long and too important
/// for a message that disappears.
Future<bool> connectGoogle(BuildContext context, WidgetRef ref) async {
  try {
    await ref.read(syncControllerProvider.notifier).connect();
    return true;
  } catch (error) {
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
    return false;
  }
}

/// Appears only when Google has ended the access, with one button to renew it.
class ReconnectGoogle extends ConsumerStatefulWidget {
  const ReconnectGoogle({super.key, this.margin = EdgeInsets.zero});

  final EdgeInsets margin;

  @override
  ConsumerState<ReconnectGoogle> createState() => _ReconnectGoogleState();
}

class _ReconnectGoogleState extends ConsumerState<ReconnectGoogle> {
  bool _busy = false;

  Future<void> _reconnect() async {
    setState(() => _busy = true);
    final done = await connectGoogle(context, ref);
    if (!mounted) return;
    setState(() => _busy = false);
    if (done) showMessage(context, 'Google is connected again.');
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(syncControllerProvider).valueOrNull;
    if (status == null || !status.connected || !status.needsReconnect) {
      return const SizedBox.shrink();
    }
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: widget.margin,
      child: Material(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Online saving is paused because Google access has ended. '
                'Your statements are safe on this phone.',
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _busy ? null : _reconnect,
                icon: const Icon(Icons.sync),
                label: const Text('Reconnect Google'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
