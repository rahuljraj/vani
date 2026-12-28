// The speech plugin doubles the rate on Android, so 0.5 is normal speed.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vani/services/tts_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('VANI speaks slightly slower than normal', () async {
    const plugin = MethodChannel('flutter_tts');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    double? rate;
    messenger.setMockMethodCallHandler(plugin, (call) async {
      if (call.method == 'setSpeechRate') {
        rate = double.parse(call.arguments.toString());
      }
      return 1;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(plugin, null));

    await TtsService.instance.initialize();

    expect(rate, isNotNull);
    expect(rate! * 2, inInclusiveRange(0.8, 1.0));
  });

  testWidgets('a line that never finishes is given up, and stop reaches Android',
      (tester) async {
    const plugin = MethodChannel('flutter_tts');
    final messenger = tester.binding.defaultBinaryMessenger;
    var stops = 0;
    messenger.setMockMethodCallHandler(plugin, (call) {
      if (call.method == 'stop') stops++;
      return call.method == 'speak'
          ? Completer<Object?>().future
          : Future.value(1);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(plugin, null));

    bool? spoken;
    TtsService.instance.speak('Raju ko call kar rahi hoon.').then((ok) => spoken = ok);
    await tester.pump(const Duration(seconds: 3));
    expect(spoken, isNull);
    await tester.pump(const Duration(seconds: 10));
    expect(spoken, isFalse);
    expect(stops, 1);
  });
}
