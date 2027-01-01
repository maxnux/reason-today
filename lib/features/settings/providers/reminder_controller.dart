import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/providers.dart';
import '../../notifications/services/reminder_service.dart';
import '../../today/providers/today_providers.dart';

/// Reminder preferences. Reschedules whenever they, the day or today's
/// statement change.
class ReminderController extends AsyncNotifier<ReminderSettings> {
  static const _enabled = 'reminder_enabled';
  static const _time = 'reminder_time';
  static const _asked = 'reminder_permission_asked';

  @override
  Future<ReminderSettings> build() async {
    final settings = ref.watch(settingsRepositoryProvider);
    final time = (await settings.read(_time))?.split(':');
    return ReminderSettings(
      enabled: await settings.read(_enabled) != 'false',
      hour: int.tryParse(time?.first ?? '') ?? 21,
      minute: int.tryParse(time?.last ?? '') ?? 0,
    );
  }

  /// Asks for the notification permission once, on the first start.
  Future<void> askOnce() async {
    final settings = ref.read(settingsRepositoryProvider);
    if (await settings.read(_asked) == 'true') return;
    await settings.write(_asked, 'true');
    await ref.read(notificationGatewayProvider).requestPermission();
    ref.invalidate(reminderPermissionProvider);
  }

  Future<void> save(ReminderSettings value) async {
    await ref.read(settingsRepositoryProvider).writeAll({
      _enabled: '${value.enabled}',
      _time: '${value.hour}:${value.minute}',
    });
    state = AsyncData(value);
    await apply();
  }

  Future<void> apply({bool force = false}) async {
    final settings = await future;
    final today = ref.read(todayProvider);
    final entry = await ref.read(journalProvider).findByDate(today);
    await ref
        .read(reminderServiceProvider)
        .refresh(settings, writtenToday: entry != null, force: force);
  }
}

final reminderControllerProvider =
    AsyncNotifierProvider<ReminderController, ReminderSettings>(
      ReminderController.new,
    );

typedef ReminderPermission = ({bool allowed, bool exact});

final reminderPermissionProvider = FutureProvider<ReminderPermission>((
  ref,
) async {
  final gateway = ref.watch(notificationGatewayProvider);
  return (
    allowed: await gateway.isAllowed(),
    exact: await gateway.canBeExact(),
  );
});
