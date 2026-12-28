// The speech plugin doubles the rate on Android, so 0.5 is normal speed.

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
}
