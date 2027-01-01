import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reason_today/data/models/journal_record.dart';
import 'package:reason_today/features/speech/services/speech_service.dart';

import '../support/app_harness.dart';

const today = '2026-03-10';

void main() {
  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  testApp('an empty day shows the question and both inputs', (
    tester,
    app,
  ) async {
    await app.launch(tester);
    expect(find.text('Reason Today'), findsOneWidget);
    expect(find.text('Tuesday, 10 March 2026'), findsOneWidget);
    expect(find.text("What's the reason today?"), findsOneWidget);
    expect(find.text('Record with Voice'), findsOneWidget);
    expect(find.text('Write Something'), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(3));
  });

  testApp('writing, editing and deleting today', (tester, app) async {
    await app.launch(tester);
    await tap(tester, 'Write Something');
    final save = find.widgetWithText(FilledButton, 'Save');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(find.byType(TextField), ' बस चलते रहो, yaar! ');
    await tester.pump();
    await tap(tester, 'Save');
    expect(find.text('बस चलते रहो, yaar!'), findsOneWidget);
    expect(find.text('Write Something'), findsNothing);
    final first = (await app.journal.findByDate(today))!;
    expect(first.inputType, InputType.text);

    await tap(tester, 'Edit');
    await tester.enterText(find.byType(TextField), 'Second thought');
    await tester.pump();
    await tap(tester, 'Save');
    final second = (await app.journal.findByDate(today))!;
    expect((second.id, second.statement), (first.id, 'Second thought'));

    await tap(tester, 'Delete');
    await tap(tester, 'Cancel');
    expect(find.text('Second thought'), findsOneWidget);
    await tap(tester, 'Delete');
    await tap(tester, 'Delete');
    expect(find.text('Write Something'), findsOneWidget);
    expect(await app.journal.findByDate(today), isNull);
  });

  testApp('replacing starts empty and keeps one record', (tester, app) async {
    await app.journal.saveForDate(today, 'Old', InputType.text);
    await app.launch(tester);
    await tap(tester, 'Replace');
    await tap(tester, 'Write Something');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
    await tester.enterText(find.byType(TextField), 'New');
    await tester.pump();
    await tap(tester, 'Save');
    expect(find.text('New'), findsOneWidget);
    expect(await app.journal.allRecords(), hasLength(1));
  });

  testApp('leaving with unsaved text asks first', (tester, app) async {
    await app.launch(tester);
    await tap(tester, 'Write Something');
    await tester.enterText(find.byType(TextField), 'Half a thought');
    await tester.pump(const Duration(seconds: 1));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard your changes?'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Cancel'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Half a thought'), findsOneWidget);
    await tap(tester, 'Cancel');
    await tap(tester, 'Discard');
    expect(find.text('Write Something'), findsOneWidget);
    expect(await app.journal.findByDate(today), isNull);
  });

  testApp('an unsaved draft survives a closed app', (tester, app) async {
    await app.launch(tester);
    await tap(tester, 'Write Something');
    await tester.enterText(find.byType(TextField), 'Half a thought');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox());
    await app.launch(tester);
    await tap(tester, 'Write Something');
    expect(find.text('Half a thought'), findsOneWidget);
  });

  testApp('the screen moves on at midnight', (tester, app) async {
    app.clock.now = DateTime(2026, 3, 10, 23, 59);
    await app.journal.saveForDate(today, 'Tuesday words', InputType.text);
    await app.launch(tester);
    expect(find.text('Tuesday words'), findsOneWidget);
    app.clock.now = DateTime(2026, 3, 11, 0, 0, 1);
    await tester.pump(const Duration(seconds: 62));
    await tester.pumpAndSettle();
    expect(find.text('Wednesday, 11 March 2026'), findsOneWidget);
    expect(find.text('Write Something'), findsOneWidget);
  });

  group('voice', () {
    testApp('speech becomes editable text and is saved as voice', (
      tester,
      app,
    ) async {
      await app.launch(tester);
      await tap(tester, 'Record with Voice');
      expect(find.text('Listening…'), findsOneWidget);
      expect(app.speech.starts.single, (locale: 'en-IN', onDevice: true));
      app.speech.listener!.onText('keep moving');
      app.speech.listener!.onText('keep moving forward');
      await tester.pump();
      await tap(tester, 'Stop');
      expect(find.text('keep moving forward'), findsOneWidget);
      await tap(tester, 'Say more');
      app.speech.listener!.onText('every day');
      app.speech.listener!.onDone();
      await tester.pumpAndSettle();
      await tap(tester, 'Check and save');
      await tester.enterText(
        find.byType(TextField),
        'Keep moving forward every day.',
      );
      await tester.pump();
      await tap(tester, 'Save');
      final saved = (await app.journal.findByDate(today))!;
      expect(saved.statement, 'Keep moving forward every day.');
      expect(saved.inputType, InputType.voice);
    });

    testApp('Hindi is asked for and remembered', (tester, app) async {
      await app.launch(tester);
      await tap(tester, 'Record with Voice');
      await tap(tester, 'Hindi');
      await tap(tester, 'Start');
      expect(app.speech.starts.last, (locale: 'hi-IN', onDevice: true));
      app.speech.listener!.onText('आज का दिन');
      app.speech.listener!.onDone();
      await tester.pumpAndSettle();
      expect(find.text('आज का दिन'), findsOneWidget);
      await tap(tester, 'Cancel');
      await tap(tester, 'Discard');
      await tap(tester, 'Record with Voice');
      expect(app.speech.starts.last.locale, 'hi-IN');
    });

    testApp('problems are explained and typing stays possible', (
      tester,
      app,
    ) async {
      await app.launch(tester);
      await tap(tester, 'Record with Voice');
      app.speech.listener!.onProblem(SpeechProblem.permissionDenied);
      await tester.pumpAndSettle();
      expect(find.text(SpeechProblem.permissionDenied.message), findsOneWidget);
      await tap(tester, 'Type instead');
      expect(find.byType(TextField), findsOneWidget);
    });

    testApp('words already heard survive an error', (tester, app) async {
      await app.launch(tester);
      await tap(tester, 'Record with Voice');
      app.speech.listener!.onText('almost there');
      app.speech.listener!.onProblem(SpeechProblem.network);
      await tester.pumpAndSettle();
      expect(find.text('almost there'), findsOneWidget);
      expect(find.text(SpeechProblem.network.message), findsOneWidget);
      expect(find.text('Check and save'), findsOneWidget);
    });

    testApp('audio never goes online without consent', (tester, app) async {
      app.speech.support = OnDeviceSupport.unavailable;
      await app.launch(tester);
      await tap(tester, 'Record with Voice');
      expect(app.speech.starts, isEmpty);
      await tap(tester, 'Use online recognition');
      expect(app.speech.starts, isEmpty);
      await tap(tester, 'Allow');
      expect(app.speech.starts.single.onDevice, isFalse);
    });

    testApp('a missing offline language can be downloaded', (
      tester,
      app,
    ) async {
      app.speech.support = OnDeviceSupport.downloadable;
      await app.launch(tester);
      await tap(tester, 'Record with Voice');
      app.speech.support = OnDeviceSupport.installed;
      await tap(tester, 'Download offline English');
      expect(find.text('Start'), findsOneWidget);
    });
  });

  group('history', () {
    Future<void> fill(AppHarness app) async {
      await app.journal.saveForDate(
        '2026-03-01',
        'Keep moving forward.',
        InputType.text,
      );
      await app.journal.saveForDate(
        '2026-03-02',
        'Make today count.',
        InputType.text,
      );
      await app.journal.saveForDate(
        '2026-03-03',
        'Keep moving forward.',
        InputType.text,
      );
    }

    testApp('timeline, search, open, edit and delete', (tester, app) async {
      await fill(app);
      await app.launch(tester);
      await tap(tester, 'History');
      expect(find.text('Keep moving forward.'), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('Tuesday, 3 Mar 2026')).dy,
        lessThan(tester.getTopLeft(find.text('Sunday, 1 Mar 2026')).dy),
      );

      await tester.enterText(find.byType(TextField), 'count');
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'nothing like it');
      await tester.pumpAndSettle();
      expect(find.textContaining('No statement contains'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();

      await tap(tester, 'Make today count.');
      expect(find.text('2 March 2026'), findsOneWidget);
      await tester.tap(find.byTooltip('Edit or delete'));
      await tester.pumpAndSettle();
      await tap(tester, 'Edit');
      await tester.enterText(find.byType(TextField), 'Edited later');
      await tester.pump();
      await tap(tester, 'Save');
      expect(find.text('Edited later'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Edit or delete').first);
      await tester.pumpAndSettle();
      await tap(tester, 'Delete');
      await tap(tester, 'Delete');
      expect(find.text('Tuesday, 3 Mar 2026'), findsNothing);
      expect(find.byType(ListTile), findsNWidgets(2));
    });

    testApp('calendar marks days and shows the selected one', (
      tester,
      app,
    ) async {
      await fill(app);
      await app.launch(tester);
      await tap(tester, 'History');
      await tap(tester, 'Calendar');
      expect(find.text('March 2026'), findsOneWidget);
      expect(find.text('Nothing was written on this day.'), findsOneWidget);
      expect(find.bySemanticsLabel('2 March, has a statement'), findsOneWidget);
      expect(find.bySemanticsLabel('4 March, empty'), findsOneWidget);
      expect(find.bySemanticsLabel('10 March, empty, today'), findsOneWidget);
      await tap(tester, '2');
      expect(find.text('Make today count.'), findsOneWidget);
      await tester.tap(find.byTooltip('Previous month'));
      await tester.pumpAndSettle();
      expect(find.text('February 2026'), findsOneWidget);
      expect(find.text('29'), findsNothing);
      await tester.tap(find.byTooltip('Next month'));
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
      expect(find.text('April 2026'), findsOneWidget);
    });
  });

  group('previous days', () {
    testApp('can be written from the calendar, future days cannot', (
      tester,
      app,
    ) async {
      await app.launch(tester);
      await tap(tester, 'History');
      await tap(tester, 'Calendar');
      await tap(tester, '12');
      expect(find.text('This day has not come yet.'), findsOneWidget);
      expect(find.text('Write for this day'), findsNothing);
      await tap(tester, '5');
      await tap(tester, 'Write for this day');
      expect(find.text('Thursday, 5 March'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Remembered later');
      await tester.pump();
      await tap(tester, 'Save');
      expect(find.text('Remembered later'), findsOneWidget);
      final saved = (await app.journal.findByDate('2026-03-05'))!;
      expect(saved.createdAt, app.clock.now.millisecondsSinceEpoch);
      expect(await app.journal.findByDate(today), isNull);
    });

    testApp('can be spoken from the calendar', (tester, app) async {
      await app.launch(tester);
      await tap(tester, 'History');
      await tap(tester, 'Calendar');
      await tap(tester, '5');
      await tap(tester, 'Record for this day');
      expect(find.text('Voice, 5 March'), findsOneWidget);
      app.speech.listener!.onText('spoken later');
      app.speech.listener!.onDone();
      await tester.pumpAndSettle();
      await tap(tester, 'Check and save');
      await tap(tester, 'Save');
      final saved = (await app.journal.findByDate('2026-03-05'))!;
      expect(saved.inputType, InputType.voice);
    });

    testApp('can be decades ago', (tester, app) async {
      await app.launch(tester);
      await tap(tester, 'History');
      await tester.tap(find.byTooltip('Add a previous day'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.edit_outlined).last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '15/08/1995');
      await tap(tester, 'OK');
      await tap(tester, 'Write Something');
      await tester.enterText(find.byType(TextField), 'Long ago');
      await tester.pump();
      await tap(tester, 'Save');
      expect(
        (await app.journal.findByDate('1995-08-15'))!.statement,
        'Long ago',
      );
      expect(find.text('Tuesday, 15 Aug 1995'), findsOneWidget);
    });

    testApp('can be added with the plus button', (tester, app) async {
      await app.launch(tester);
      await tap(tester, 'History');
      await tester.tap(find.byTooltip('Add a previous day'));
      await tester.pumpAndSettle();
      await tap(tester, 'OK');
      await tap(tester, 'Write Something');
      await tester.enterText(find.byType(TextField), 'Yesterday');
      await tester.pump();
      await tap(tester, 'Save');
      expect(
        (await app.journal.findByDate('2026-03-09'))!.statement,
        'Yesterday',
      );

      await tester.tap(find.byTooltip('Add a previous day'));
      await tester.pumpAndSettle();
      await tap(tester, 'OK');
      expect(find.text('9 March 2026'), findsOneWidget);
      expect(find.text('Write Something'), findsNothing);
    });
  });

  for (final (name, size, scale) in [
    ('small phone with large text', const Size(320, 568), 2.0),
    ('landscape', const Size(800, 360), 1.0),
    ('tablet', const Size(1024, 1366), 1.0),
  ]) {
    testApp('all screens fit on a $name', (tester, app) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await app.journal.saveForDate(
        today,
        'A longer statement that needs more than one line on most screens.',
        InputType.text,
      );
      await app.launch(tester, size: size, brightness: Brightness.dark);
      await tap(tester, 'History');
      await tap(tester, 'Calendar');
      await tap(tester, 'Settings');
      await tester.drag(find.byType(ListView).last, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
