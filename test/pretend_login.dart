// VANI with a pretend Google, Supabase and server, to try login on a phone:
//   flutter run -t test/pretend_login.dart
// Everything else is the real app. The pretend server forgets everything when
// the app closes, so the next request after a restart ends the login. That is
// also what an expired login looks like.

import 'package:flutter/foundation.dart';
import 'package:vani/main.dart' as app;
import 'package:vani/services/account_service.dart';

import 'support/fake_server.dart';

void main() {
  if (!kDebugMode) throw StateError('Only for debug builds');
  final server = FakeServer()
    ..delay = const Duration(milliseconds: 700)
    ..hasAssistant = true;
  AccountService.instanceForTest = AccountService(
    config: FakeServer.config,
    client: server.client,
    google: FakeGoogle(),
  );
  app.main();
}
