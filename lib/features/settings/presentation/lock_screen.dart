import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/lock_controller.dart';
import '../services/app_lock.dart';

/// Covers the whole app until the PIN or a fingerprint is accepted. Has its own
/// keypad, so it works above the navigator.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  String _pin = '';
  String _message = '';
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _biometrics());
  }

  Future<void> _biometrics() =>
      ref.read(lockControllerProvider.notifier).unlockWithBiometrics();

  void _press(String digit) {
    if (_checking || _pin.length >= 8) return;
    setState(() {
      _pin += digit;
      _message = '';
    });
  }

  Future<void> _submit() async {
    if (_checking || _pin.length < 4) return;
    setState(() => _checking = true);
    final result = await ref.read(lockControllerProvider.notifier).unlock(_pin);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _pin = '';
      if (result case PinRejected(:final wait)) {
        _message = wait == Duration.zero
            ? 'Wrong PIN. Try again.'
            : 'Too many attempts. Wait ${_describe(wait)}.';
      }
    });
  }

  static String _describe(Duration wait) => wait.inSeconds < 90
      ? '${wait.inSeconds} seconds'
      : '${(wait.inSeconds / 60).ceil()} minutes';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final biometrics =
        ref.watch(lockControllerProvider).valueOrNull?.biometrics ?? false;
    Widget key(Widget child, String label, VoidCallback? onTap) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Semantics(
          button: true,
          enabled: onTap != null,
          label: label,
          excludeSemantics: true,
          child: Material(
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(32),
            child: InkWell(
              borderRadius: BorderRadius.circular(32),
              onTap: onTap,
              child: SizedBox(height: 64, child: Center(child: child)),
            ),
          ),
        ),
      ),
    );
    Widget digit(String value) => key(
      Text(value, style: theme.textTheme.headlineSmall),
      value,
      () => _press(value),
    );

    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Column(
                children: [
                  Text('Reason Today', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(
                    _message.isEmpty ? 'Enter your PIN' : _message,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _message.isEmpty
                          ? theme.colorScheme.onSurfaceVariant
                          : theme.colorScheme.error,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Semantics(
                    label: '${_pin.length} digits entered',
                    excludeSemantics: true,
                    child: SizedBox(
                      height: 28,
                      child: Text(
                        '●' * _pin.length,
                        style: TextStyle(
                          letterSpacing: 8,
                          fontSize: 18,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  for (final row in const ['123', '456', '789'])
                    Row(children: [for (final d in row.split('')) digit(d)]),
                  Row(
                    children: [
                      key(
                        const Icon(Icons.backspace_outlined),
                        'Delete digit',
                        _pin.isEmpty
                            ? null
                            : () => setState(
                                () => _pin = _pin.substring(0, _pin.length - 1),
                              ),
                      ),
                      digit('0'),
                      key(
                        Icon(
                          Icons.check,
                          color: _pin.length >= 4
                              ? theme.colorScheme.primary
                              : theme.disabledColor,
                        ),
                        'Unlock',
                        _pin.length >= 4 ? _submit : null,
                      ),
                    ],
                  ),
                  if (biometrics) ...[
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: _biometrics,
                      icon: const Icon(Icons.fingerprint),
                      label: const Text('Use fingerprint or face'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
