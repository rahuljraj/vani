// The real mic service, with Android's side of the speech plugin faked.

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vani/services/audio_service.dart';

const _plugin = MethodChannel('plugin.csdcorp.com/speech_to_text');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// Something Android tells the app.
  Future<void> android(String method, Object args) =>
      messenger.handlePlatformMessage(_plugin.name,
          _plugin.codec.encodeMethodCall(MethodCall(method, args)), (_) {});

  Future<void> hear(String words, {required bool isFinal}) =>
      android('textRecognition', jsonEncode({
        'alternates': [{'recognizedWords': words, 'confidence': 0.9}],
        'finalResult': isFinal,
        'resultType': isFinal ? 2 : 0,
      }));

  var starts = true;
  String? locale;
  setUp(() {
    starts = true;
    messenger.setMockMethodCallHandler(_plugin, (call) async {
      if (call.method == 'listen') {
        locale = (call.arguments as Map)['localeId'] as String?;
        if (starts) await android('notifyStatus', 'listening');
        return starts;
      }
      return true;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(_plugin, null));

  Future<(bool, List<String>)> listen() async {
    final events = <String>[];
    final ok = await AudioService.instance.listenForReply(
      listenFor: const Duration(seconds: 5),
      localeId: 'hi_IN',
      onEvent: (e) => events.add(switch (e) {
        MicText(:final text, :final isFinal) => '$text ${isFinal ? 'final' : 'partial'}',
        MicLevel(:final level) => 'level $level',
        MicError(:final code) => code,
      }),
    );
    return (ok, events);
  }

  test('passes on sound level, partial and final words', () async {
    final (ok, events) = await listen();
    expect(ok, isTrue);
    expect(locale, 'hi_IN');
    await android('soundLevelChange', 2.5);
    await hear('na', isFinal: false);
    await hear('nahi', isFinal: true);
    expect(events, ['level 2.5', 'na partial', 'nahi final']);
    await AudioService.instance.stopListeningForReply();
  });

  test('passes on an error, which Android sends after "done"', () async {
    final (_, events) = await listen();
    await android('notifyStatus', 'notListening');
    await android('notifyStatus', 'doneNoResult');
    expect(events, isEmpty);
    await android('notifyError',
        jsonEncode({'errorMsg': 'error_network', 'permanent': true}));
    expect(events, ['error_network']);
  });

  test('errors also arrive when an ordinary command came first', () async {
    await AudioService.instance.startSttListening(onResult: (_) {});
    final (_, events) = await listen();
    await android('notifyError',
        jsonEncode({'errorMsg': 'error_speech_timeout', 'permanent': true}));
    expect(events, ['error_speech_timeout']);
  });

  test('says so when Android does not start listening', () async {
    starts = false;
    final (ok, _) = await listen();
    expect(ok, isFalse);
  });
}
