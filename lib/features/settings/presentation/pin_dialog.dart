import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_lock.dart';

/// Asks for a new PIN twice. Returns null when cancelled.
Future<String?> askForNewPin(BuildContext context) =>
    showDialog<String>(context: context, builder: (_) => const _NewPinDialog());

/// Asks for the current PIN once. Returns null when cancelled.
Future<String?> askForPin(BuildContext context) => showDialog<String>(
  context: context,
  builder: (_) => const _NewPinDialog(confirming: false),
);

class _NewPinDialog extends StatefulWidget {
  const _NewPinDialog({this.confirming = true});

  final bool confirming;

  @override
  State<_NewPinDialog> createState() => _NewPinDialogState();
}

class _NewPinDialogState extends State<_NewPinDialog> {
  final _pin = TextEditingController();
  final _repeat = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    _repeat.dispose();
    super.dispose();
  }

  void _submit() {
    if (!AppLock.pinPattern.hasMatch(_pin.text)) {
      setState(() => _error = 'Use 4 to 8 digits.');
    } else if (widget.confirming && _pin.text != _repeat.text) {
      setState(() => _error = 'The two PINs are different.');
    } else {
      Navigator.pop(context, _pin.text);
    }
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? error,
    bool autofocus = false,
  }) => TextField(
    controller: controller,
    autofocus: autofocus,
    obscureText: true,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(8),
    ],
    decoration: InputDecoration(labelText: label, errorText: error),
    onSubmitted: (_) => _submit(),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.confirming ? 'Set a PIN' : 'Enter your current PIN'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.confirming)
          const Text(
            'A forgotten PIN cannot be recovered. You would have to reinstall '
            'the app and restore a backup.',
          ),
        _field(
          _pin,
          'PIN',
          autofocus: true,
          error: widget.confirming ? null : _error,
        ),
        if (widget.confirming) _field(_repeat, 'Repeat PIN', error: _error),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(onPressed: _submit, child: const Text('Continue')),
    ],
  );
}
