import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/services/providers.dart';
import '../../../shared/widgets/dialogs.dart';
import '../services/speech_service.dart';

const _languages = {'en-IN': 'English', 'hi-IN': 'Hindi'};

/// Listens, shows the words, and hands them to the editor for checking.
class VoiceScreen extends ConsumerStatefulWidget {
  const VoiceScreen({required this.date, super.key});

  final String date;

  @override
  ConsumerState<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends ConsumerState<VoiceScreen>
    with WidgetsBindingObserver {
  static const _localeKey = 'speech_locale';
  static const _onlineKey = 'speech_online_allowed';

  late final SpeechService _speech = ref.read(speechProvider);
  String _locale = 'en-IN';
  bool _onlineAllowed = false;
  OnDeviceSupport? _support;
  SpeechProblem? _problem;
  bool _listening = false;
  bool _leaving = false;

  /// Finished phrases, and the phrase being spoken right now.
  String _heard = '';
  String _partial = '';
  int _session = 0;

  String get _transcript =>
      [_heard, _partial].where((part) => part.isNotEmpty).join(' ');

  /// Audio may only leave the phone after the user agreed to it.
  bool get _mayListen =>
      _onlineAllowed ||
      _support == OnDeviceSupport.installed ||
      _support == OnDeviceSupport.unknown;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _prepare();
  }

  Future<void> _prepare() async {
    final settings = ref.read(settingsRepositoryProvider);
    final locale = await settings.read(_localeKey);
    _onlineAllowed = await settings.read(_onlineKey) == 'true';
    if (_languages.containsKey(locale)) _locale = locale!;
    await _checkSupport();
    if (mounted && _mayListen) await _listen();
  }

  Future<void> _checkSupport() async {
    final support = await _speech.onDeviceSupport(_locale);
    if (mounted) setState(() => _support = support);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // `inactive` also happens under the permission dialog, so it is ignored.
    if (state == AppLifecycleState.paused && _listening) _speech.stop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _session++;
    unawaited(_speech.cancel());
    super.dispose();
  }

  Future<void> _listen() async {
    final session = ++_session;
    bool current() => mounted && session == _session;
    void finish() {
      _heard = _transcript;
      _partial = '';
      _listening = false;
    }

    setState(() {
      _problem = null;
      _listening = true;
    });
    final onDevice =
        _support == OnDeviceSupport.installed ||
        (_support == OnDeviceSupport.unknown && !_onlineAllowed);
    await _speech.start(
      locale: _locale,
      onDevice: onDevice,
      listener: (
        onText: (text) {
          if (current()) setState(() => _partial = text.trim());
        },
        onProblem: (problem) {
          if (!current()) return;
          setState(() {
            final hadWords = _partial.isNotEmpty;
            finish();
            final silence =
                problem == SpeechProblem.noSpeech ||
                problem == SpeechProblem.timeout;
            if (!(hadWords && silence)) _problem = problem;
          });
        },
        onDone: () {
          if (current()) setState(finish);
        },
      ),
    );
  }

  Future<void> _selectLanguage(String locale) async {
    if (locale == _locale) return;
    _session++;
    await _speech.cancel();
    setState(() {
      _heard = _transcript;
      _partial = '';
      _listening = false;
      _locale = locale;
      _support = null;
      _problem = null;
    });
    await ref.read(settingsRepositoryProvider).write(_localeKey, locale);
    await _checkSupport();
  }

  Future<void> _allowOnline() async {
    final agreed = await confirm(
      context,
      title: 'Use online recognition?',
      message:
          'Your voice may be sent to the speech service of this phone, usually '
          "Google's, to be turned into text. Reason Today does not store the "
          'audio. You can turn this off in Settings.',
      action: 'Allow',
    );
    if (!agreed) return;
    await ref.read(settingsRepositoryProvider).write(_onlineKey, 'true');
    if (!mounted) return;
    setState(() => _onlineAllowed = true);
    await _listen();
  }

  Future<void> _download() async {
    final started = await _speech.downloadModel(_locale);
    if (!mounted) return;
    showMessage(
      context,
      started
          ? 'Android is fetching the offline language. Come back in a few '
                'minutes.'
          : 'Add the offline language in the phone settings, under voice input.',
    );
    await _checkSupport();
  }

  Future<void> _edit() async {
    _session++;
    final text = _transcript;
    await _speech.stop();
    if (mounted) {
      context.pushReplacement('/write/${widget.date}', extra: text);
    }
  }

  Future<void> _leave() async {
    if (_leaving) return;
    if (_transcript.isNotEmpty) {
      final discard = await confirm(
        context,
        title: 'Discard what you said?',
        message: 'This text has not been saved.',
        action: 'Discard',
        destructive: true,
      );
      if (!discard) return;
    }
    _leaving = true;
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final transcript = _transcript;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('Voice'),
          actions: [
            TextButton(onPressed: _leave, child: const Text('Cancel')),
            const SizedBox(width: 12),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 8, 28, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<String>(
                      segments: [
                        for (final language in _languages.entries)
                          ButtonSegment(
                            value: language.key,
                            label: Text(language.value),
                          ),
                      ],
                      selected: {_locale},
                      onSelectionChanged: (value) =>
                          _selectLanguage(value.single),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Recognition works in one language at a time. Mixed Hindi '
                      'and English may need correcting afterwards.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Expanded(
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: SingleChildScrollView(
                          // Follows the newest words once the text is long.
                          reverse: transcript.isNotEmpty,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (transcript.isNotEmpty)
                                Text(
                                  transcript,
                                  style: AppTheme.words(context, size: 22),
                                ),
                              if (_problem case final problem?) ...[
                                const SizedBox(height: 16),
                                Text(
                                  problem.message,
                                  style: TextStyle(color: colors.error),
                                ),
                              ],
                              if (_support != null && !_mayListen)
                                _Unavailable(
                                  support: _support!,
                                  language: _languages[_locale]!,
                                  onDownload: _download,
                                  onAllowOnline: _allowOnline,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (_mayListen) ...[
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _listening ? 'Listening…' : 'Not listening',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _listening
                                ? colors.primary
                                : colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_listening)
                        FilledButton.icon(
                          onPressed: _speech.stop,
                          icon: const Icon(Icons.stop),
                          label: const Text('Stop'),
                        )
                      else
                        FilledButton.tonalIcon(
                          onPressed: _listen,
                          icon: const Icon(Icons.mic_none),
                          label: Text(
                            transcript.isEmpty ? 'Start' : 'Say more',
                          ),
                        ),
                    ],
                    if (transcript.isNotEmpty && !_listening) ...[
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _edit,
                        child: const Text('Check and save'),
                      ),
                    ],
                    if (transcript.isEmpty) ...[
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: () =>
                            context.pushReplacement('/write/${widget.date}'),
                        child: const Text('Type instead'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({
    required this.support,
    required this.language,
    required this.onDownload,
    required this.onAllowOnline,
  });

  final OnDeviceSupport support;
  final String language;
  final VoidCallback onDownload;
  final VoidCallback onAllowOnline;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(switch (support) {
        OnDeviceSupport.downloadable =>
          'Offline $language is not on this phone yet.',
        OnDeviceSupport.downloading =>
          'Offline $language is being downloaded by Android.',
        _ => 'This phone cannot recognise $language offline.',
      }, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      const Text(
        'You can type your statement, or allow online recognition by the '
        'speech service of this phone.',
      ),
      const SizedBox(height: 16),
      if (support == OnDeviceSupport.downloadable) ...[
        FilledButton.tonal(
          onPressed: onDownload,
          child: Text('Download offline $language'),
        ),
        const SizedBox(height: 12),
      ],
      OutlinedButton(
        onPressed: onAllowOnline,
        child: const Text('Use online recognition'),
      ),
    ],
  );
}
