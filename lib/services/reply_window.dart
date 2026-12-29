// lib/services/reply_window.dart
//
// The few seconds in which the user can answer before a call goes out.
//
// Silence places a call, so silence has to be proven: the mic worked until the
// end, and nobody spoke. Everything else is a reason not to call.

import 'dart:async';

import '../core/debug_log.dart';
import 'audio_service.dart';
import 'reply_words.dart';

enum Heard {
  /// The mic worked until the end and nobody spoke.
  silence,

  /// Someone spoke. See [WindowResult.text].
  speech,

  /// There was a loud sound, but Android couldn't make out any words.
  unclear,

  /// The mic or speech recognition didn't work, or we can't be sure it did.
  failed,

  /// [ReplyWindow.close] was called.
  closed,
}

class WindowResult {
  const WindowResult(this.heard,
      {this.text = '', this.isComplete = false, this.saidNo = false});
  final Heard heard;
  final String text;

  /// False if recognition stopped before it was sure of [text].
  final bool isComplete;

  /// A no-word was heard at any point, even if [text] no longer has it.
  final bool saidNo;
}

class ReplyWindow {
  ReplyWindow({
    required int seconds,
    required this.silenceMeansYes,
    this.inHindi = false,
    this.onListening,
    this.onSecondsLeft,
    this.onNo,
  })
      : _length = seconds * _ticksPerSecond;

  /// If not, unclear sounds are harmless, so it listens on through them.
  final bool silenceMeansYes;

  /// Hears a short "haan" better, but writes names in Hindi letters, which
  /// don't match the contacts. Falls back to Indian English if the phone can't
  /// do Hindi, which is common without internet.
  final bool inHindi;

  /// The mic is really on now. Can be called more than once.
  final void Function()? onListening;

  final void Function(int seconds)? onSecondsLeft;

  /// A no-word was heard. The call is off, whatever is said next.
  final void Function()? onNo;

  /// All waiting is counted in ticks. Only tests change this.
  static Duration tick = const Duration(milliseconds: 250);
  static const _ticksPerSecond = 4;

  /// After the time is up, how long to wait for the last words or error.
  static const _grace = 8;

  /// Silence needs a sound level that arrived in the last second and changed in
  /// the last two. A muted mic stays flat. One taken by another app goes quiet.
  static const _levelTicks = 8;
  static const _lastLevelTicks = 4;
  static const _minLevelChange = 0.5;

  /// Recognition needs a moment to start, so never listen for less than this.
  static const _shortestListen = 6;

  /// How Android reports that nobody spoke. Not error_no_match: this plugin
  /// sends that only after a loud sound it couldn't understand, which may have
  /// been a "nahi". Quiet ones already arrive as a timeout.
  static const _silentError = 'error_speech_timeout';
  static const _unclearError = 'error_no_match';

  final int _length;

  /// When the last session ends. Later than [_length] if it started late.
  late int _end = _length;
  int _startedAt = 0;
  late bool _useHindi = inHindi;
  final _result = Completer<WindowResult>();
  final _levels = <(int, double)>[];
  Timer? _timer;
  int _now = 0;
  int _session = 0;
  bool _sessionOpen = false;
  String _text = '';
  bool _saidNo = false;

  Future<WindowResult> open() async {
    onSecondsLeft?.call(_length ~/ _ticksPerSecond);
    _timer = Timer.periodic(tick, (_) => _onTick());
    unawaited(_listen());
    final result = await _result.future;
    _timer?.cancel();
    _session++;
    await AudioService.instance.stopListeningForReply();
    return result;
  }

  void close() => _finish(const WindowResult(Heard.closed));

  void _finish(WindowResult result) {
    if (!_result.isCompleted) _result.complete(result);
  }

  void _onTick() {
    if (_result.isCompleted) return;
    _now++;
    if (_now <= _length && _now % _ticksPerSecond == 0) {
      onSecondsLeft?.call((_length - _now) ~/ _ticksPerSecond);
    }
    // Android never said how the last session ended.
    if (_now >= _end + _grace) {
      _finish(_text.isEmpty
          ? const WindowResult(Heard.failed)
          : WindowResult(Heard.speech, text: _text, saidNo: _saidNo));
    }
  }

  Future<void> _listen() async {
    final session = ++_session;
    _sessionOpen = true;
    _startedAt = _now;
    if (_end - _now < _shortestListen) _end = _now + _shortestListen;
    final started = await AudioService.instance.listenForReply(
      listenFor: tick * (_end - _now),
      localeId: _useHindi ? 'hi_IN' : 'en_IN',
      onEvent: (event) {
        if (session == _session && _sessionOpen) _onEvent(event);
      },
    );
    if (session != _session || _result.isCompleted) return;
    started ? onListening?.call() : _finish(const WindowResult(Heard.failed));
  }

  void _onEvent(MicEvent event) {
    if (_result.isCompleted) return;
    switch (event) {
      case MicLevel(:final level):
        // The first moment of a session can jump even on a muted mic.
        if (_now > _startedAt) _levels.add((_now, level));
      case MicText(:final text, :final isFinal):
        if (text.trim().isNotEmpty) {
          _text = text;
          // Once said, a no stands, even if the words change later.
          if (!_saidNo && ReplyWords.hasNo(text)) {
            _saidNo = true;
            onNo?.call();
          }
        }
        if (isFinal) _onSessionEnd(isComplete: text.trim().isNotEmpty);
      case MicError(:final code):
        if (_useHindi && code.startsWith('error_language')) {
          _useHindi = false;
          _onSessionEnd(isComplete: false);
        } else if (_text.isEmpty && code == _unclearError) {
          if (silenceMeansYes || _now >= _length) {
            _finish(const WindowResult(Heard.unclear));
          } else {
            _onSessionEnd(isComplete: false);
          }
        } else if (_text.isEmpty && code != _silentError) {
          _finish(const WindowResult(Heard.failed));
        } else {
          _onSessionEnd(isComplete: false);
        }
    }
  }

  void _onSessionEnd({required bool isComplete}) {
    _sessionOpen = false;
    if (_text.isNotEmpty) {
      _finish(WindowResult(Heard.speech,
          text: _text, isComplete: isComplete, saidNo: _saidNo));
    } else if (_now < _length) {
      // Android gave up early. Keep listening for the rest of the time.
      final session = _session;
      Timer(tick * 0.5, () {
        if (!_result.isCompleted && session == _session) _listen();
      });
    } else {
      _endInSilence();
    }
  }

  void _endInSilence() {
    // Levels stop when listening does, which can be before the result arrives.
    final until = _now < _end ? _now : _end;
    final recent = _levels.where((l) => l.$1 >= until - _levelTicks);
    var low = double.infinity;
    var high = double.negativeInfinity;
    var isLive = false;
    for (final (at, level) in recent) {
      if (level < low) low = level;
      if (level > high) high = level;
      if (at >= until - _lastLevelTicks) isLive = true;
    }
    // For tuning the limits on real phones.
    debugLog('Mic at the end: $low to $high dB, live: $isLive');
    _finish(WindowResult(isLive && high - low >= _minLevelChange
        ? Heard.silence
        : Heard.failed));
  }
}
