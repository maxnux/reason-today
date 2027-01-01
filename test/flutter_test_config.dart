import 'dart:async';

import 'package:drift/drift.dart';

/// Tests open one database per simulated phone, each with its own executor.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  await testMain();
}
