import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Lets the user speak or type the statement of [date].
Future<void> chooseInput(
  BuildContext context,
  String date, {
  required String message,
  bool replacing = false,
}) async {
  final route = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(message),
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
  await context.push('/$route/$date${replacing ? '?replace=1' : ''}');
}
