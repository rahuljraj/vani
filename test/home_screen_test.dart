// The mic button: one tap to talk, no press and hold.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vani/screens/home_screen.dart';
import 'package:vani/services/audio_service.dart';
import 'package:vani/services/tts_service.dart';

import 'support/fakes.dart';

/// A mic the test controls. Like the real one, stopping it reports silence.
class _Mic implements AudioService {
  int starts = 0;
  int stops = 0;
  String heard = '';
  Completer<void>? startGate;
  void Function()? _onSilence;

  void goQuiet() => _onSilence?.call();

  @override
  Future<bool> startSttListening({
    required void Function(String text) onResult,
    void Function()? onAutoStop,
    Duration listenFor = const Duration(seconds: 15),
    Duration pauseFor = const Duration(seconds: 4),
  }) async {
    starts++;
    await startGate?.future;
    _onSilence = onAutoStop;
    return true;
  }

  @override
  Future<String> stopSttListening() async {
    stops++;
    final onSilence = _onSilence;
    _onSilence = null;
    onSilence?.call();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final text = heard;
    heard = '';
    return text;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakePhone phone;
  late FakeTts tts;
  late _Mic mic;

  Future<void> open(WidgetTester tester) async {
    phone = FakePhone(contacts: const {'Raju': '9000000001'});
    await phone.install();
    TtsService.instanceForTest = tts = FakeTts();
    AudioService.instanceForTest = mic = _Mic();
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pump();
  }

  // The screen animates all the time, so pumpAndSettle would never return.
  Future<void> wait(WidgetTester tester, [int ms = 100]) async {
    for (var i = 0; i < ms; i += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  final talk = find.byIcon(Icons.mic_rounded);
  final stop = find.byIcon(Icons.stop_rounded);

  testWidgets('one tap keeps listening after the finger lifts', (tester) async {
    await open(tester);
    expect(find.text('Mic dabaiye aur boliye'), findsOneWidget);
    await tester.tap(talk);
    await wait(tester, 1000);
    expect(stop, findsOneWidget);
    expect(mic.starts, 1);
    expect(mic.stops, 0);
  });

  testWidgets('going quiet runs the command', (tester) async {
    await open(tester);
    await tester.tap(talk);
    await wait(tester);
    mic.heard = 'torch chalu karo';
    mic.goQuiet();
    await wait(tester, 2000);
    expect(phone.actions, ['torch:true']);
    expect(talk, findsOneWidget);
  });

  testWidgets('a second tap runs the command once', (tester) async {
    await open(tester);
    await tester.tap(talk);
    await wait(tester);
    mic.heard = 'torch chalu karo';
    await tester.tap(stop);
    await wait(tester, 2000);
    expect(phone.actions, ['torch:true']);
    expect(mic.stops, 1);
  });

  testWidgets('a quick double tap starts the mic once', (tester) async {
    await open(tester);
    mic.startGate = Completer();
    await tester.tap(talk);
    await tester.tap(talk);
    await wait(tester);
    mic.startGate!.complete();
    await wait(tester);
    expect(mic.starts, 1);
    expect(stop, findsOneWidget);
  });

  testWidgets('saying nothing goes back to the start', (tester) async {
    await open(tester);
    await tester.tap(talk);
    await wait(tester);
    mic.goQuiet();
    await wait(tester);
    expect(phone.actions, isEmpty);
    expect(talk, findsOneWidget);
  });

  testWidgets('a tap does not take the mic away while a call is pending',
      (tester) async {
    await open(tester);
    await tester.tap(talk);
    await wait(tester);
    mic.heard = 'raju ko call karo';
    await tester.tap(stop);
    await wait(tester, 1000);
    expect(tts.spoken, ['raju ko call kar raha hoon.']);
    expect(mic.starts, 2, reason: 'VANI is listening for "nahi"');

    await tester.tap(talk);
    await wait(tester);
    expect(mic.starts, 2);

    // VANI still hears the answer.
    mic.heard = 'haan';
    mic.goQuiet();
    await wait(tester, 2000);
    expect(phone.actions, ['call:9000000001']);
  });
}
