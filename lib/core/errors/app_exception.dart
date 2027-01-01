/// An error whose [message] is written for the person using the app.
class AppException implements Exception {
  const AppException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A text shown to the user for any error, without leaking internals.
String userMessage(Object error) => error is AppException
    ? error.message
    : 'Something went wrong. Please try again.';
