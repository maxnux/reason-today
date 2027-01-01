import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:reason_today/core/errors/app_exception.dart';
import 'package:reason_today/data/database/app_database.dart';
import 'package:reason_today/data/models/journal_record.dart';
import 'package:reason_today/data/repositories/journal_repository.dart';
import 'package:reason_today/features/notifications/services/reminder_service.dart';
import 'package:reason_today/features/settings/services/app_lock.dart';
import 'package:reason_today/features/settings/services/backup_service.dart';
import 'package:reason_today/features/speech/services/speech_service.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../support/fakes.dart';

void main() {
  group('reminders', () {
    setUpAll(tz_data.initializeTimeZones);

    List<ScheduledReminder> plan(
      String zone,
      List<int> now, {
      bool written = false,
      ReminderSettings settings = const ReminderSettings(),
      int days = 3,
    }) => planReminders(
      now: tz.TZDateTime(
        tz.getLocation(zone),
        now[0],
        now[1],
        now[2],
        now[3],
        now[4],
      ),
      settings: settings,
      writtenToday: written,
      days: days,
    );

    test('start today when the time is still ahead', () {
      expect(plan('Asia/Kolkata', [2026, 1, 30, 20, 59]).map((r) => r.id), [
        20260130,
        20260131,
        20260201,
      ]);
    });

    test('skip today when it is over or already written', () {
      expect(plan('Asia/Kolkata', [2026, 1, 30, 21, 0]).first.id, 20260131);
      expect(
        plan('Asia/Kolkata', [2026, 1, 30, 9, 0], written: true).first.id,
        20260131,
      );
    });

    test('keep the wall clock time across a daylight saving change', () {
      final times = plan('Europe/Berlin', [2026, 3, 28, 12, 0]);
      expect(times.map((r) => r.time.hour), [21, 21, 21]);
      expect(times[1].time.difference(times[0].time).inHours, 23);
    });

    test('none when disabled', () {
      expect(
        plan('Asia/Kolkata', [
          2026,
          1,
          30,
          9,
          0,
        ], settings: const ReminderSettings(enabled: false)),
        isEmpty,
      );
    });

    group('service', () {
      late FakeNotifications gateway;
      late TestClock clock;
      late ReminderService service;
      const settings = ReminderSettings();

      setUp(() {
        gateway = FakeNotifications();
        clock = TestClock(DateTime.utc(2026, 3, 10, 6));
        service = ReminderService(gateway, clock.call);
      });

      test('schedules once and never twice', () async {
        await Future.wait([
          service.refresh(settings, writtenToday: false),
          service.refresh(settings, writtenToday: false),
        ]);
        expect(gateway.scheduled, hasLength(reminderWindowDays));
        expect(gateway.cancellations, 1);
      });

      test('reschedules for a new time', () async {
        await service.refresh(settings, writtenToday: false);
        await service.refresh(
          settings.copyWith(hour: 7, minute: 30),
          writtenToday: false,
        );
        final times = gateway.scheduled.values.map((r) => r.time);
        expect(times.every((t) => t.hour == 7 && t.minute == 30), isTrue);
        expect(gateway.scheduled, hasLength(reminderWindowDays));
      });

      test('disabling removes all of them', () async {
        await service.refresh(settings, writtenToday: false);
        await service.refresh(
          settings.copyWith(enabled: false),
          writtenToday: false,
        );
        expect(gateway.scheduled, isEmpty);
      });

      test('writing today removes only the reminder of today', () async {
        await service.refresh(settings, writtenToday: false);
        expect(gateway.scheduled.keys, contains(20260310));
        await service.refresh(settings, writtenToday: true);
        expect(gateway.scheduled.keys, isNot(contains(20260310)));
        expect(gateway.scheduled.keys, contains(20260311));
      });

      test('follows the phone into another timezone', () async {
        await service.refresh(settings, writtenToday: false);
        final before = gateway.scheduled[20260311]!.time;
        gateway.zone = 'America/New_York';
        await service.refresh(settings, writtenToday: false);
        final after = gateway.scheduled[20260311]!.time;
        expect((before.hour, after.hour), (21, 21));
        expect(after.isAtSameMomentAs(before), isFalse);
      });

      test('works with an unknown timezone name', () async {
        gateway.zone = 'Mars/Base';
        await service.refresh(settings, writtenToday: false);
        expect(gateway.scheduled, hasLength(reminderWindowDays));
      });

      test('uses exact alarms only when allowed', () async {
        await service.refresh(settings, writtenToday: false);
        expect(gateway.exactFlags.toSet(), {false});
        gateway
          ..exact = true
          ..exactFlags.clear();
        await service.refresh(settings, writtenToday: false);
        expect(gateway.exactFlags.toSet(), {true});
      });
    });
  });

  group('app lock', () {
    late MemorySecrets secrets;
    late TestClock clock;
    late AppLock lock;

    setUp(() {
      secrets = MemorySecrets();
      clock = TestClock();
      lock = AppLock(secrets, clock.call);
    });

    test('accepts the right PIN and stores only a hash', () async {
      await lock.setPin('4821');
      expect(secrets.values.values.any((v) => v.contains('4821')), isFalse);
      expect(await lock.verify('4821'), isA<PinAccepted>());
      expect(await lock.verify('4822'), isA<PinRejected>());
      expect(await AppLock(secrets, clock.call).isEnabled, isTrue);
    });

    test('refuses weak input', () async {
      for (final pin in ['123', '123456789', 'abcd', '12 4']) {
        await expectLater(lock.setPin(pin), throwsA(isA<AppException>()));
      }
    });

    test('slows down guessing, even with the right PIN', () async {
      await lock.setPin('4821');
      for (var i = 0; i < 4; i++) {
        await lock.verify('0000');
      }
      final fifth = await lock.verify('0000') as PinRejected;
      expect(fifth.wait, const Duration(seconds: 30));
      expect(await lock.verify('4821'), isA<PinRejected>());
      clock.advance(const Duration(seconds: 31));
      expect(await lock.verify('4821'), isA<PinAccepted>());
    });

    test('can be removed', () async {
      await lock.setPin('4821');
      await lock.setBiometrics(true);
      await lock.remove();
      expect(secrets.values, isEmpty);
    });
  });

  group('backup', () {
    late AppDatabase db;
    late TestClock clock;
    late JournalRepository journal;
    late BackupService backup;

    BackupService serviceFor(AppDatabase db, JournalRepository journal) =>
        BackupService(
          db,
          journal,
          clock.call,
          () async => Directory.systemTemp,
        );

    setUp(() {
      db = memoryDatabase();
      clock = TestClock();
      journal = JournalRepository(db, clock.call);
      backup = serviceFor(db, journal);
    });
    tearDown(() => db.close());

    Future<void> fill() async {
      await journal.saveForDate('2026-03-01', 'आज, "यही"', InputType.voice);
      await journal.saveForDate('2026-03-02', 'Line 1\nLine 2', InputType.text);
      final gone = await journal.saveForDate(
        '2026-03-03',
        'Gone',
        InputType.text,
      );
      await journal.delete(gone.id);
    }

    for (final format in [ExportFormat.json, ExportFormat.sqlite]) {
      test('${format.name} restores on an empty phone', () async {
        await fill();
        final bytes = await backup.export(format);

        final otherDb = memoryDatabase();
        final other = JournalRepository(otherDb, clock.call);
        final target = serviceFor(otherDb, other);
        final plan = await target.inspect(bytes);
        expect(plan.additions, hasLength(2));
        expect(await target.restore(plan, replaceClashes: false), 2);
        expect(
          await other.allRecords(includeDeleted: false),
          await journal.allRecords(includeDeleted: false),
        );
        await otherDb.close();
      });
    }

    test('the database backup holds no Google or preference data', () async {
      await db
          .into(db.appSettings)
          .insert(
            const AppSettingRow(key: 'google_email', value: 'me@example.com'),
          );
      await fill();
      final bytes = await backup.export(ExportFormat.sqlite);
      expect(latin1.decode(bytes).contains('me@example.com'), isFalse);
    });

    test('csv quotes text and starts with a byte order mark', () async {
      await fill();
      final bytes = await backup.export(ExportFormat.csv);
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
      final text = utf8.decode(bytes);
      expect(text, contains('2026-03-01,Sunday,"आज, ""यही""",voice,'));
      expect(text, contains('"Line 1\nLine 2"'));
      expect(text, isNot(contains('Gone')));
    });

    test('txt lists the days in order', () async {
      await fill();
      final text = utf8.decode(await backup.export(ExportFormat.txt));
      expect(
        text.indexOf('Sunday, 1 March 2026'),
        lessThan(text.indexOf('Monday, 2 March 2026')),
      );
    });

    test('a different text is only replaced on request', () async {
      await journal.saveForDate('2026-03-01', 'Old', InputType.text);
      final bytes = await backup.export(ExportFormat.json);
      clock.advance(const Duration(days: 1));
      await journal.saveForDate('2026-03-01', 'New', InputType.text);

      final plan = await backup.inspect(bytes);
      expect((plan.additions.length, plan.clashes.length), (0, 1));
      expect(await backup.restore(plan, replaceClashes: false), 0);
      expect((await journal.findByDate('2026-03-01'))!.statement, 'New');
      final newer = (await journal.findByDate('2026-03-01'))!.updatedAt;
      expect(await backup.restore(plan, replaceClashes: true), 1);
      final restored = (await journal.findByDate('2026-03-01'))!;
      expect(restored.statement, 'Old');
      expect(restored.updatedAt, greaterThan(newer));
    });

    test('a deleted statement can be brought back', () async {
      final record = await journal.saveForDate(
        '2026-03-01',
        'Back',
        InputType.text,
      );
      final bytes = await backup.export(ExportFormat.json);
      await journal.delete(record.id);
      final plan = await backup.inspect(bytes);
      await backup.restore(plan, replaceClashes: false);
      expect((await journal.findByDate('2026-03-01'))!.statement, 'Back');
    });

    test('foreign, damaged and newer files are refused', () async {
      for (final content in [
        'hello',
        '{"entries": []}',
        '{"format":"reason-today-backup","version":99,"entries":[]}',
        'SQLite format 3\u0000 and then nonsense that is long enough',
        '',
      ]) {
        await expectLater(
          backup.inspect(Uint8List.fromList(utf8.encode(content))),
          throwsA(isA<AppException>()),
          reason: content,
        );
      }
    });

    test('unreadable entries are counted, not imported', () async {
      final bytes = utf8.encode(
        jsonEncode({
          'format': 'reason-today-backup',
          'version': 1,
          'entries': [
            {'id': 'x'},
            7,
          ],
        }),
      );
      final plan = await backup.inspect(bytes);
      expect((plan.unreadable, plan.additions.length), (2, 0));
    });
  });

  test('speech errors become problems the user understands', () {
    expect({
      for (final code in [
        'error_permission',
        'error_audio_error',
        'error_no_match',
        'error_speech_timeout',
        'error_language_unavailable',
        'error_network',
        'error_busy',
        'whatever',
      ])
        speechProblemFor(code),
    }, {...SpeechProblem.values}..remove(SpeechProblem.recognitionUnavailable));
    for (final problem in SpeechProblem.values) {
      expect(problem.message, isNotEmpty);
    }
  });
}
