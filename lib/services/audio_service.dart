// lib/services/audio_service.dart

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:record/record.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:path_provider/path_provider.dart';
import 'package:logger/logger.dart';

/// What the mic reported while VANI waits for an answer about a call.
sealed class MicEvent {
  const MicEvent();
}

/// Words so far. They can still change unless [isFinal].
class MicText extends MicEvent {
  const MicText(this.text, {required this.isFinal});
  final String text;
  final bool isFinal;
}

/// How loud it is right now, in dB. A muted mic never changes.
class MicLevel extends MicEvent {
  const MicLevel(this.level);
  final double level;
}

/// Speech recognition stopped with an Android error, such as
/// error_speech_timeout (nobody spoke) or error_network.
class MicError extends MicEvent {
  const MicError(this.code);
  final String code;
}

class AudioService {
  static AudioService? _instance;
  static AudioService get instance =>
    _instance ??= AudioService._();
  AudioService._();

  /// Tests replace the shared instance with a fake; null restores the real one.
  @visibleForTesting
  static set instanceForTest(AudioService? value) => _instance = value;

  final _recorder = AudioRecorder();
  final _stt      = SpeechToText();
  final _log      = Logger();

  bool   _isRecording      = false;
  bool   _sttReady         = false;
  String _lastWords        = '';
  bool   _gotFinalResult   = false;
  void Function()? _autoStopCallback;
  void Function(MicEvent)? _onMicEvent;

  bool   get isRecording => _isRecording;
  String get lastWords   => _lastWords;
  bool   get isListening => _stt.isListening;

  /// Start live Hindi STT.
  /// [onResult] fires once, with the final transcript.
  /// [onWords] fires with the words so far, to show them. They can still change.
  /// [onAutoStop] fires when STT detects end-of-speech (after 2s silence).
 Future<bool> startSttListening({
    required void Function(String text) onResult,
    void Function(String text)? onWords,
    void Function()? onAutoStop,
    Duration listenFor = const Duration(seconds: 15),
    Duration pauseFor  = const Duration(seconds: 4),
  }) async {
    // Always fully cancel any prior session
    if (_stt.isListening) {
      await _stt.cancel();
    }

    // Clear callback BEFORE init — prevents stale callback firing
    // during init's own 'done' status events from prior session
    _autoStopCallback = null;
    _onMicEvent = null;
    _lastWords = '';
    _gotFinalResult = false;

    if (!await _initialize()) return false;

    // NOW set the callback — after init is complete, so stray status
    // events during init don't trigger the new callback
    _autoStopCallback = onAutoStop;

    await _stt.listen(
      onResult: (result) {
        _lastWords = result.recognizedWords;
        _log.d('STT partial: "$_lastWords" final=${result.finalResult}');
        onWords?.call(_lastWords);
        if (result.finalResult) {
          _gotFinalResult = true;
          onResult(_lastWords);
        }
      },
      localeId: 'en_IN',
      listenFor: listenFor,
      pauseFor: pauseFor,
      listenOptions: SpeechListenOptions(
        cancelOnError: true,
        partialResults: true,
        listenMode: ListenMode.dictation,
      ),
    );

    _log.d('STT listening started (en_IN, pauseFor=4s)');
    return true;
  }

  /// The plugin keeps the callbacks from the first successful call and ignores
  /// later ones, so these must work for every kind of listening.
  Future<bool> _initialize() async {
    _sttReady = await _stt.initialize(
      onError: (error) {
        _log.e('STT error: ${error.errorMsg} permanent=${error.permanent}');
        _onMicEvent?.call(MicError(error.errorMsg));
      },
      onStatus: (status) {
        _log.d('STT status: $status');
        if ((status == 'done' || status == 'notListening')
            && _autoStopCallback != null) {
          _autoStopCallback?.call();
          _autoStopCallback = null;
        }
      },
    );
    if (!_sttReady) _log.w('Speech recognition not available');
    return _sttReady;
  }

  /// Listens for an answer about a call and passes on everything the mic
  /// reports, errors included. Returns false if listening didn't start.
  ///
  /// Each session ends with a final [MicText] or a [MicError]. The plugin also
  /// reports "done", but that comes before the error, so "done" alone never
  /// means the user was silent. It is not passed on.
  Future<bool> listenForReply({
    required Duration listenFor,
    required String localeId,
    required void Function(MicEvent event) onEvent,
  }) async {
    try {
      if (_stt.isListening) await _stt.cancel();
      _autoStopCallback = null;
      _onMicEvent = null;
      if (!await _initialize()) return false;

      _onMicEvent = onEvent;
      await _stt.listen(
        onResult: (result) => onEvent(
            MicText(result.recognizedWords, isFinal: result.finalResult)),
        onSoundLevelChange: (level) => onEvent(MicLevel(level)),
        localeId: localeId,
        // The plugin must end the session itself. After stop() it hides errors.
        listenFor: listenFor,
        listenOptions: SpeechListenOptions(
          cancelOnError: true,
          partialResults: true,
          listenMode: ListenMode.dictation,
        ),
      );
      // listen() doesn't say when Android refused to start.
      return _stt.isListening;
    } catch (e) {
      _log.e('Reply listening failed: $e');
      return false;
    }
  }

  /// Ends [listenForReply] and ignores whatever it still reports.
  Future<void> stopListeningForReply() async {
    _onMicEvent = null;
    try {
      await _stt.cancel();
    } catch (e) {
      _log.e('Reply cancel failed: $e');
    }
  }

  /// Stop STT and return the final transcript.
  /// Waits up to 1200ms for the final result to arrive after stop().
  /// Returns empty string if no final result was received this session
  /// (prevents stale text from triggering a duplicate command).
  Future<String> stopSttListening() async {
    await _stt.stop();

    // Wait briefly for STT to deliver the final result.
    // Google STT typically delivers final ~200-500ms after stop().
    final deadline = DateTime.now().add(const Duration(milliseconds: 1200));
    while (!_gotFinalResult && DateTime.now().isBefore(deadline)) {
      await Future.delayed(const Duration(milliseconds: 50));
    }

    // Critical: clear callback so any 'done' status from cancel() in
    // the next startSttListening doesn't fire stale processing
    _autoStopCallback = null;

    // If we never got a final result, the text we have is stale
    // (probably from a previous session). Return empty to prevent
    // double-fire.
    if (!_gotFinalResult) {
      _log.d('STT stopped. No final result this session — returning empty (was: "$_lastWords")');
      _lastWords = '';
      return '';
    }

    final result = _lastWords;
    _log.d('STT stopped. Result: "$result" final=true');

    // Clear for next session
    _lastWords = '';
    _gotFinalResult = false;
    return result;
  }

  // ── Raw recording (kept for future audio→Gemma) ──
  Future<bool> startRecording() async {
    try {
      if (!await _recorder.hasPermission()) return false;
      final dir  = await getTemporaryDirectory();
      final path =
        '${dir.path}/vani_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        RecordConfig(
          encoder:     AudioEncoder.aacLc,
          bitRate:     128000,
          sampleRate:  16000,
          numChannels: 1,
        ),
        path: path,
      );
      _isRecording = true;
      return true;
    } catch (e) {
      _log.e('Start recording error: $e');
      return false;
    }
  }

  Future<String?> stopRecording() async {
    try {
      if (!_isRecording) return null;
      final path   = await _recorder.stop();
      _isRecording = false;
      return path;
    } catch (e) {
      _log.e('Stop recording error: $e');
      _isRecording = false;
      return null;
    }
  }

  Future<void> cancelRecording() async {
    try { await _recorder.cancel(); _isRecording = false; }
    catch (e) { _log.e('Cancel error: $e'); }
  }

  Future<void> dispose() async {
    if (_stt.isListening) await _stt.cancel();
    await _recorder.dispose();
  }
}