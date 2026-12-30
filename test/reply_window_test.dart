// Silence places a call, so this checks what may count as silence.
// Runs on the test clock: each pump moves time forward.

import 'package:flutter_test/flutter_test.dart';
import 'package:vani/services/audio_service.dart';
import 'package:vani/services/reply_window.dart';

class _Mic implements AudioService {
  final sessions = <void Function(MicEvent)>[];
  final locales = <String>[];
  bool starts = true;

  void send(MicEvent event) => sessions.last(event);

  @override
  Future<bool> listenForReply({
    required Duration listenFor,
    required String localeId,
    required void Function(MicEvent event) onEvent,
  }) async {
    sessions.add(onEvent);
    locales.add(localeId);
    return starts;
  }

  @override
  Future<void> stopListeningForReply() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Mic mic;
  late ReplyWindow window;
  late List<int> seconds;
  WindowResult? result;
  var noHeard = 0;

  Future<void> open(WidgetTester tester,
      {bool silenceMeansYes = true, bool inHindi = false}) async {
    AudioService.instanceForTest = mic = _Mic();
    addTearDown(() => AudioService.instanceForTest = null);
    seconds = [];
    result = null;
    noHeard = 0;
    window = ReplyWindow(
        seconds: 5,
        silenceMeansYes: silenceMeansYes,
        inHindi: inHindi,
        onSecondsLeft: seconds.add,
        onNo: () => noHeard++);
    window.open().then((r) => result = r);
    await tester.pump();
  }

  /// Moves time on, with sound level [levels] once every quarter second.
  Future<void> pass(WidgetTester tester, int ms,
      {List<double> levels = const [-2, 1]}) async {
    for (var i = 0; i < ms ~/ 250; i++) {
      if (levels.isNotEmpty) mic.send(MicLevel(levels[i % levels.length]));
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  const timeout = MicError('error_speech_timeout');
  const noMatch = MicError('error_no_match');

  for (final end in [timeout, const MicText('', isFinal: true)]) {
    testWidgets('silence for the full time, ended by $end', (tester) async {
      await open(tester);
      await pass(tester, 5000);
      expect(result, isNull);
      mic.send(end);
      await tester.pump();
      expect(result!.heard, Heard.silence);
      expect(seconds, [5, 4, 3, 2, 1, 0]);
    });
  }

  testWidgets('listens again when recognition ends early', (tester) async {
    await open(tester);
    await pass(tester, 2000);
    mic.send(timeout);
    await pass(tester, 1000);
    expect(result, isNull);
    expect(mic.sessions, hasLength(2));
    mic.send(const MicText('nahi', isFinal: true));
    await tester.pump();
    expect(result!.heard, Heard.speech);
    expect(result!.text, 'nahi');
  });

  testWidgets('fails when it cannot listen again', (tester) async {
    await open(tester);
    await pass(tester, 2000);
    mic.starts = false;
    mic.send(timeout);
    await tester.pump(const Duration(milliseconds: 250));
    expect(result!.heard, Heard.failed);
  });

  for (final (what, levels) in [
    ('missing', <double>[]),
    ('flat', <double>[-2]),
  ]) {
    testWidgets('a $what sound level is not silence', (tester) async {
      await open(tester);
      await pass(tester, 5000, levels: levels);
      mic.send(timeout);
      await tester.pump();
      expect(result!.heard, Heard.failed);
    });
  }

  testWidgets('a mic that goes flat partway is not silence', (tester) async {
    await open(tester);
    await pass(tester, 2500);
    await pass(tester, 2500, levels: [-2]);
    mic.send(timeout);
    await tester.pump();
    expect(result!.heard, Heard.failed);
  });

  testWidgets('a mic that another app takes near the end is not silence',
      (tester) async {
    await open(tester);
    await pass(tester, 3500);
    await pass(tester, 1500, levels: []);
    mic.send(timeout);
    await tester.pump();
    expect(result!.heard, Heard.failed);
  });

  testWidgets('a jump as the mic starts does not hide a muted mic',
      (tester) async {
    await open(tester);
    await pass(tester, 4500, levels: [-2]);
    mic.send(timeout);
    await tester.pump(const Duration(milliseconds: 125));
    mic.send(const MicLevel(6));
    await pass(tester, 1500, levels: [-2]);
    mic.send(timeout);
    await tester.pump();
    expect(result!.heard, Heard.failed);
  });

  testWidgets('a loud sound Android could not understand is not silence',
      (tester) async {
    await open(tester);
    await pass(tester, 2000);
    mic.send(noMatch);
    await tester.pump();
    expect(result!.heard, Heard.unclear);
  });

  testWidgets('when only a yes counts, it listens on through noise',
      (tester) async {
    await open(tester, silenceMeansYes: false);
    await pass(tester, 2000);
    mic.send(noMatch);
    await pass(tester, 1000);
    expect(result, isNull);
    mic.send(const MicText('haan', isFinal: true));
    await tester.pump();
    expect(result!.text, 'haan');
  });

  testWidgets('ending just before the time is up still listens to the end',
      (tester) async {
    await open(tester);
    await pass(tester, 4750);
    mic.send(timeout);
    await pass(tester, 750);
    expect(result, isNull);
    mic.send(const MicText('nahi', isFinal: true));
    await tester.pump();
    expect(result!.text, 'nahi');
  });

  for (final code in [
    'error_network', 'error_network_timeout', 'error_audio_error',
    'error_busy', 'error_client', 'error_permission', 'error_server',
    'error_unknown (99)',
  ]) {
    testWidgets('$code is not silence, even at the end', (tester) async {
      await open(tester);
      await pass(tester, 5000);
      mic.send(MicError(code));
      await tester.pump();
      expect(result!.heard, Heard.failed);
    });
  }

  testWidgets('no word from Android at the end is not silence', (tester) async {
    await open(tester);
    await pass(tester, 6750);
    expect(result, isNull);
    await pass(tester, 500);
    expect(result!.heard, Heard.failed);
  });

  testWidgets('without Hindi on the phone, it listens in Indian English',
      (tester) async {
    await open(tester, silenceMeansYes: false, inHindi: true);
    mic.send(const MicError('error_language_unavailable'));
    await pass(tester, 500);
    expect(mic.locales, ['hi_IN', 'en_IN']);
    // Only once: a second language error is a real failure.
    mic.send(const MicError('error_language_unavailable'));
    await tester.pump();
    expect(result!.heard, Heard.failed);
  });

  testWidgets('partial words, then an error, are incomplete speech',
      (tester) async {
    await open(tester);
    mic.send(const MicText('haan', isFinal: false));
    mic.send(noMatch);
    await tester.pump();
    expect(result!.heard, Heard.speech);
    expect(result!.isComplete, isFalse);
  });

  testWidgets('a partial no is reported at once and remembered',
      (tester) async {
    await open(tester);
    mic.send(const MicText('nahi', isFinal: false));
    expect(noHeard, 1);
    mic.send(const MicText('haan', isFinal: true));
    await tester.pump();
    expect(noHeard, 1);
    expect(result!.saidNo, isTrue);
  });

  testWidgets('closing wins over everything after it', (tester) async {
    await open(tester);
    window.close();
    mic.send(const MicText('haan', isFinal: true));
    await tester.pump();
    expect(result!.heard, Heard.closed);
  });

  testWidgets('an old session cannot answer for a new one', (tester) async {
    await open(tester);
    await pass(tester, 2000);
    final old = mic.sessions.first;
    mic.send(timeout);
    await pass(tester, 500);
    old(const MicText('haan', isFinal: true));
    await tester.pump();
    expect(result, isNull);
    window.close();
    await tester.pump();
  });
}
