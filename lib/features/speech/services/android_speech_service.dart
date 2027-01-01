import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'speech_service.dart';

/// Android's own speech recognition.
///
/// The plugin falls back to the default, possibly online, recogniser when an
/// on-device one is requested but missing. [start] therefore checks first and
/// reports a problem instead of letting audio leave the phone unnoticed.
class AndroidSpeechService implements SpeechService {
  static const _channel = MethodChannel('reason_today/on_device_speech');

  final _speech = SpeechToText();
  SpeechListener? _listener;

  @override
  Future<OnDeviceSupport> onDeviceSupport(String locale) async {
    try {
      final name = await _channel
          .invokeMethod<String>('support', {'locale': locale})
          .timeout(const Duration(seconds: 5));
      return OnDeviceSupport.values.asNameMap()[name] ??
          OnDeviceSupport.unknown;
    } catch (_) {
      return OnDeviceSupport.unavailable;
    }
  }

  @override
  Future<bool> downloadModel(String locale) async {
    try {
      return await _channel.invokeMethod<bool>('download', {
            'locale': locale,
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> start({
    required String locale,
    required bool onDevice,
    required SpeechListener listener,
  }) async {
    _listener = listener;
    try {
      final ready = await _speech.initialize(
        onError: (error) =>
            _listener?.onProblem(speechProblemFor(error.errorMsg)),
        onStatus: (status) {
          if (status == SpeechToText.doneStatus) _listener?.onDone();
        },
        options: [SpeechToText.androidNoBluetooth],
      );
      if (!ready) {
        listener.onProblem(
          await _speech.hasPermission
              ? SpeechProblem.recognitionUnavailable
              : SpeechProblem.permissionDenied,
        );
        return;
      }
      if (onDevice) {
        final support = await onDeviceSupport(locale);
        if (support == OnDeviceSupport.unavailable) {
          listener.onProblem(SpeechProblem.recognitionUnavailable);
          return;
        }
        if (support != OnDeviceSupport.installed &&
            support != OnDeviceSupport.unknown) {
          listener.onProblem(SpeechProblem.languageUnavailable);
          return;
        }
      }
      await _speech.listen(
        onResult: (result) => _listener?.onText(result.recognizedWords),
        listenOptions: SpeechListenOptions(
          onDevice: onDevice,
          localeId: locale,
          listenMode: ListenMode.dictation,
          cancelOnError: true,
          pauseFor: const Duration(seconds: 4),
          listenFor: const Duration(minutes: 2),
        ),
      );
    } catch (_) {
      listener.onProblem(SpeechProblem.other);
    }
  }

  @override
  Future<void> stop() => _speech.stop();

  @override
  Future<void> cancel() {
    _listener = null;
    return _speech.cancel();
  }
}
