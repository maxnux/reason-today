import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../../core/utils/dates.dart';

const reminderTitle = "What's the reason today?";
const reminderBody = "Take a moment to record today's statement.";

/// How many days are scheduled ahead. Every time the app opens the window moves
/// forward again, so reminders only end if it stays unopened this long.
const reminderWindowDays = 60;

class ReminderSettings {
  const ReminderSettings({
    this.enabled = true,
    this.hour = 21,
    this.minute = 0,
  });

  final bool enabled;
  final int hour;
  final int minute;

  ReminderSettings copyWith({bool? enabled, int? hour, int? minute}) =>
      ReminderSettings(
        enabled: enabled ?? this.enabled,
        hour: hour ?? this.hour,
        minute: minute ?? this.minute,
      );
}

class ScheduledReminder {
  const ScheduledReminder(this.id, this.time);

  /// The date as a number, for example 20260131. One day can therefore never
  /// have two reminders.
  final int id;
  final tz.TZDateTime time;
}

/// One reminder per day, leaving out today when it is over or already written.
/// Android cannot decide at delivery time whether to stay silent, which is why
/// these are single reminders and not one repeating alarm.
List<ScheduledReminder> planReminders({
  required tz.TZDateTime now,
  required ReminderSettings settings,
  required bool writtenToday,
  int days = reminderWindowDays,
}) {
  if (!settings.enabled) return const [];
  final reminders = <ScheduledReminder>[];
  for (var offset = writtenToday ? 1 : 0; reminders.length < days; offset++) {
    final time = tz.TZDateTime(
      now.location,
      now.year,
      now.month,
      now.day + offset,
      settings.hour,
      settings.minute,
    );
    if (!time.isAfter(now)) continue;
    reminders.add(
      ScheduledReminder(int.parse(dateKey(time).replaceAll('-', '')), time),
    );
  }
  return reminders;
}

/// The part of the notification system the scheduler needs.
abstract interface class NotificationGateway {
  Future<void> initialise(void Function() onOpened);

  Future<bool> isAllowed();

  /// Shows the system permission dialog if it can still be shown.
  Future<bool> requestPermission();

  Future<bool> canBeExact();

  Future<void> requestExact();

  Future<void> openSystemSettings();

  Future<String> timezoneName();

  Future<void> cancelAll();

  Future<void> schedule(ScheduledReminder reminder, {required bool exact});
}

class ReminderService {
  ReminderService(this._gateway, this._clock);

  final NotificationGateway _gateway;
  final Clock _clock;
  Future<void> _queue = Future.value();
  String? _applied;

  /// Brings the scheduled reminders in line with the arguments. Calls run one
  /// after another, and a call that would change nothing does nothing.
  Future<void> refresh(
    ReminderSettings settings, {
    required bool writtenToday,
    bool force = false,
  }) => _queue = _queue.catchError((_) {}).then((_) async {
    final zone = await _location();
    final now = tz.TZDateTime.from(_clock(), zone);
    final exact = await _gateway.canBeExact();
    final state = [
      settings.enabled,
      settings.hour,
      settings.minute,
      zone.name,
      dateKey(now),
      writtenToday,
      exact,
    ].join('|');
    if (!force && state == _applied) return;
    _applied = null;
    await _gateway.cancelAll();
    for (final reminder in planReminders(
      now: now,
      settings: settings,
      writtenToday: writtenToday,
    )) {
      await _gateway.schedule(reminder, exact: exact);
    }
    _applied = state;
  });

  Future<tz.Location> _location() async {
    tz_data.initializeTimeZones();
    try {
      return tz.getLocation(await _gateway.timezoneName());
    } catch (_) {
      // Unknown zone name: fall back to the phone's current UTC offset.
      final now = _clock();
      return tz.Location(
        'offset${now.timeZoneOffset.inMinutes}',
        [tz.minTime],
        [0],
        [
          tz.TimeZone(
            now.timeZoneOffset,
            isDst: false,
            abbreviation: now.timeZoneName,
          ),
        ],
      );
    }
  }
}

class AndroidNotificationGateway implements NotificationGateway {
  final _plugin = FlutterLocalNotificationsPlugin();

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation();

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'daily_reminder',
      'Daily reminder',
      channelDescription: "Asks for today's statement once a day.",
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
      visibility: NotificationVisibility.private,
    ),
  );

  @override
  Future<void> initialise(void Function() onOpened) => _plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('ic_stat_reason'),
    ),
    onDidReceiveNotificationResponse: (_) => onOpened(),
  );

  @override
  Future<bool> isAllowed() async =>
      await _android?.areNotificationsEnabled() ?? false;

  @override
  Future<bool> requestPermission() async {
    await _android?.requestNotificationsPermission();
    return isAllowed();
  }

  @override
  Future<bool> canBeExact() async =>
      await _android?.canScheduleExactNotifications() ?? false;

  @override
  Future<void> requestExact() async => _android?.requestExactAlarmsPermission();

  @override
  Future<void> openSystemSettings() async =>
      _android?.openAppNotificationSettings();

  @override
  Future<String> timezoneName() async =>
      (await FlutterTimezone.getLocalTimezone()).identifier;

  @override
  Future<void> cancelAll() => _plugin.cancelAll();

  @override
  Future<void> schedule(
    ScheduledReminder reminder, {
    required bool exact,
  }) async {
    Future<void> send(AndroidScheduleMode mode) => _plugin.zonedSchedule(
      id: reminder.id,
      title: reminderTitle,
      body: reminderBody,
      scheduledDate: reminder.time,
      notificationDetails: _details,
      androidScheduleMode: mode,
      payload: 'today',
    );
    if (!exact) return send(AndroidScheduleMode.inexactAllowWhileIdle);
    try {
      await send(AndroidScheduleMode.exactAllowWhileIdle);
    } on PlatformException {
      // The permission was withdrawn between the check and this call.
      await send(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }
}
