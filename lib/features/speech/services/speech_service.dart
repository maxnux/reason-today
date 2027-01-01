/// Whether this phone can transcribe a language without sending audio away.
enum OnDeviceSupport {
  installed,
  downloadable,
  downloading,
  unsupported,
  unavailable,
  unknown,
}

enum SpeechProblem {
  permissionDenied,
  microphoneUnavailable,
  recognitionUnavailable,
  noSpeech,
  timeout,
  languageUnavailable,
  network,
  busy,
  other;

  String get message => switch (this) {
    permissionDenied =>
      'Microphone access is off. Allow it in the phone settings for Reason '
          'Today, or type your statement.',
    microphoneUnavailable =>
      'The microphone is not available. Another app may be using it.',
    recognitionUnavailable =>
      'This phone has no speech recognition service. You can type instead.',
    noSpeech => 'No speech was heard. Try again a little closer to the phone.',
    timeout => 'Listening ended because nothing was said.',
    languageUnavailable =>
      'This language is not available for speech on this phone.',
    network =>
      'Speech recognition needs an internet connection right now. You can '
          'type instead.',
    busy => 'Speech recognition is busy. Wait a moment and try again.',
    other => 'Speech recognition stopped unexpectedly. Try again.',
  };
}

typedef SpeechListener = ({
  void Function(String text) onText,
  void Function(SpeechProblem problem) onProblem,
  void Function() onDone,
});

/// Speech to text. Audio is never stored by the app.
abstract interface class SpeechService {
  Future<OnDeviceSupport> onDeviceSupport(String locale);

  /// Asks Android to fetch the offline model. Returns false if it cannot.
  Future<bool> downloadModel(String locale);

  Future<void> start({
    required String locale,
    required bool onDevice,
    required SpeechListener listener,
  });

  /// Ends listening and keeps what was heard.
  Future<void> stop();

  /// Ends listening and drops it.
  Future<void> cancel();
}

SpeechProblem speechProblemFor(String code) => switch (code) {
  'error_permission' => SpeechProblem.permissionDenied,
  'error_audio_error' => SpeechProblem.microphoneUnavailable,
  'error_no_match' => SpeechProblem.noSpeech,
  'error_speech_timeout' => SpeechProblem.timeout,
  'error_language_not_supported' ||
  'error_language_unavailable' => SpeechProblem.languageUnavailable,
  'error_network' ||
  'error_network_timeout' ||
  'error_server' ||
  'error_server_disconnected' => SpeechProblem.network,
  'error_busy' || 'error_too_many_requests' => SpeechProblem.busy,
  _ => SpeechProblem.other,
};
