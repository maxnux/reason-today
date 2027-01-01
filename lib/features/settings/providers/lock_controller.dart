import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/providers.dart';
import '../services/app_lock.dart';

class LockState {
  const LockState({
    required this.enabled,
    required this.biometrics,
    required this.locked,
    this.covered = false,
  });

  final bool enabled;
  final bool biometrics;
  final bool locked;

  /// Hides the journal while the app is in the background.
  final bool covered;

  LockState copyWith({bool? biometrics, bool? locked, bool? covered}) =>
      LockState(
        enabled: enabled,
        biometrics: biometrics ?? this.biometrics,
        locked: locked ?? this.locked,
        covered: covered ?? this.covered,
      );
}

class LockController extends AsyncNotifier<LockState> {
  /// Short absences, such as choosing a file, do not ask for the PIN again.
  static const grace = Duration(seconds: 30);

  DateTime? _left;

  AppLock get _lock => ref.read(appLockProvider);

  @override
  Future<LockState> build() async {
    final enabled = await ref.watch(appLockProvider).isEnabled;
    return LockState(
      enabled: enabled,
      biometrics: enabled && await _lock.biometricsEnabled,
      locked: enabled,
    );
  }

  void onLifecycle(AppLifecycleState lifecycle) {
    final current = state.valueOrNull;
    if (current == null || !current.enabled) return;
    final now = ref.read(clockProvider)();
    if (lifecycle == AppLifecycleState.resumed) {
      final away = _left == null ? Duration.zero : now.difference(_left!).abs();
      _left = null;
      state = AsyncData(
        current.copyWith(
          covered: false,
          locked: current.locked || away >= grace,
        ),
      );
    } else {
      if (lifecycle == AppLifecycleState.paused) _left ??= now;
      if (!current.covered) state = AsyncData(current.copyWith(covered: true));
    }
  }

  Future<PinResult> unlock(String pin) async {
    final result = await _lock.verify(pin);
    if (result is PinAccepted) _open();
    return result;
  }

  Future<void> unlockWithBiometrics() async {
    final current = state.valueOrNull;
    if (current == null || !current.locked || !current.biometrics) return;
    if (await ref.read(biometricsProvider).authenticate()) _open();
  }

  void _open() => state = AsyncData(state.requireValue.copyWith(locked: false));

  Future<void> setPin(String pin) async {
    await _lock.setPin(pin);
    state = AsyncData(
      LockState(
        enabled: true,
        biometrics: await _lock.biometricsEnabled,
        locked: false,
      ),
    );
  }

  Future<void> remove() async {
    await _lock.remove();
    state = const AsyncData(
      LockState(enabled: false, biometrics: false, locked: false),
    );
  }

  /// Turning it on requires one successful check first.
  Future<bool> setBiometrics(bool enabled) async {
    if (enabled && !await ref.read(biometricsProvider).authenticate()) {
      return false;
    }
    await _lock.setBiometrics(enabled);
    state = AsyncData(state.requireValue.copyWith(biometrics: enabled));
    return true;
  }
}

final lockControllerProvider = AsyncNotifierProvider<LockController, LockState>(
  LockController.new,
);

final biometricsAvailableProvider = FutureProvider<bool>(
  (ref) => ref.watch(biometricsProvider).isAvailable(),
);
