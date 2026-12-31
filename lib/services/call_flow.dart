// lib/services/call_flow.dart
//
// From "Mummy ko call karo" to a call, or to a clear reason why not.
//
// The contact is settled first, VANI says the saved name, and only that number
// can be dialled. A clear match gets a countdown, and silence places the call.
// Anything less certain needs a clear "haan". If the name fits several people,
// or one with several numbers, the user picks from a list. Cancel always wins.

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/words.dart';
import 'actions/call_action.dart';
import 'contacts_service.dart';
import 'reply_window.dart';
import 'reply_words.dart';
import 'tts_service.dart';

/// Why a waiting call was stopped from outside.
enum CallStop { cancelButton, leftApp, newCommand }

/// What VANI is doing while a call is waiting, so the user knows when to talk.
enum CallMic {
  /// Between steps. Nothing to tell the user.
  none,
  speaking,

  /// The mic is on.
  listening,

  /// The mic is off, but the buttons still work.
  tapOnly,
}

/// What the screen shows while a call is waiting.
@immutable
class PendingCall {
  const PendingCall(this.name,
      {required this.needsYes, required this.question, this.secondsLeft})
      : choices = const [],
        hasMore = false;

  /// A list to pick from. Nobody is called without a tap or a clear "haan".
  const PendingCall.choose(this.choices,
      {required this.question, required this.hasMore})
      : name = '',
        needsYes = false,
        secondsLeft = null;

  final String name;

  /// What the user must decide, in a few words.
  final String question;

  /// Empty unless the user must pick someone.
  final List<Contact> choices;

  /// There are more people behind "Koi aur".
  final bool hasMore;

  /// The user must say or tap "haan".
  final bool needsYes;

  /// Null until VANI has finished speaking, and while [needsYes].
  final int? secondsLeft;
}

class _Target {
  const _Target(this.name, this.number,
      {required this.isSure, required this.question});
  final String name;
  final String number;
  final bool isSure;
  final String question;

  /// The same person, but now only a clear yes will do.
  _Target askAgain() => _Target(name, number,
      isSure: false,
      question: tr('Theek se sunai nahi diya. $name ko call karun?',
          'I couldn\'t hear that well. Shall I call $name?'));
}

class CallFlow {
  CallFlow(this._call, {required this.say, required this.show});

  static const countdownSeconds = 5;
  static const _questionSeconds = 8;

  /// How long the buttons stay when the mic is of no use. In ticks.
  static const _tapTicks = 24;

  /// Reading a list takes longer. In ticks, after VANI stops listening.
  static const _pickTicks = 80;
  static const _choicesPerPage = 3;

  /// A name that fits more than this needs a better name, not more pages.
  static const _mostChoices = 9;

  final CallAction _call;

  /// Speaks a line and shows it. False if it couldn't be spoken.
  final Future<bool> Function(String line) say;

  /// Shows a line without speaking it.
  final void Function(String line) show;

  final pending = ValueNotifier<PendingCall?>(null);
  final mic = ValueNotifier<CallMic>(CallMic.none);

  /// The contacts permission question covers the app. That isn't leaving it.
  bool _findingContact = false;

  /// The phone app really opened for the last call.
  bool get wasPlaced => _wasPlaced;
  bool _wasPlaced = false;

  Completer<CallStop>? _stop;
  Completer<void>? _yes;
  Completer<Contact>? _pick;
  void Function()? _showMore;
  Completer<void>? _done;
  ReplyWindow? _window;

  /// Stops a waiting call. Completes when nothing is left running.
  Future<void> cancel(CallStop why) async {
    final stop = _stop;
    if (stop == null) return;
    if (!stop.isCompleted) stop.complete(why);
    _window?.close();
    pending.value = null;
    unawaited(TtsService.instance.stop());
    await _done?.future;
  }

  /// The user went to another app or locked the phone.
  void leftApp(AppLifecycleState state) {
    if (_findingContact && state == AppLifecycleState.inactive) return;
    unawaited(cancel(CallStop.leftApp));
  }

  /// The user tapped "Haan".
  void confirm() {
    final yes = _yes;
    if (yes == null || yes.isCompleted) return;
    yes.complete();
    _window?.close();
  }

  /// The user tapped a name in the list.
  void pick(Contact contact) {
    final pick = _pick;
    if (pick == null || pick.isCompleted) return;
    pick.complete(contact);
    _window?.close();
  }

  /// The user tapped "Koi aur".
  void showMore() => _showMore?.call();

  Future<void> run(String spoken) => _start((stop) => _run(spoken, stop));

  /// The user tapped this person on the home screen. Same countdown and Cancel
  /// as a spoken call, because a tap can be an accident.
  Future<void> runFor(Contact contact) => _start((stop) => _ask(
      _Target(contact.name, contact.number,
          isSure: true, question: tr('${contact.name} ko call karun?',
              'Shall I call ${contact.name}?')),
      stop,
      mayChange: false));

  Future<void> _start(
      Future<void> Function(Completer<CallStop> stop) work) async {
    // Nothing may run between the last check and taking over.
    while (_stop != null) {
      await cancel(CallStop.newCommand);
    }
    final stop = _stop = Completer<CallStop>();
    final done = _done = Completer<void>();
    _wasPlaced = false;
    try {
      await work(stop);
    } finally {
      pending.value = null;
      mic.value = CallMic.none;
      _stop = null;
      _yes = null;
      _pick = null;
      _showMore = null;
      _window = null;
      done.complete();
    }
  }

  Future<void> _run(String spoken, Completer<CallStop> stop) async {
    _findingContact = true;
    final List<Contact> people;
    final _Target? target;
    try {
      people = await _candidates(spoken);
      target = people.length > 1 ? null : await _findTarget(spoken, people);
    } finally {
      _findingContact = false;
    }
    if (stop.isCompleted) return _sayStopped(await stop.future);
    if (people.length > 1) return _choose(spoken, people, stop);
    if (target == null) {
      await say(tr('$spoken naam contacts mein nahi mila.',
          'I couldn\'t find $spoken in your contacts.'));
      return;
    }

    final other = await _ask(target, stop, mayChange: true);
    if (other == null) return;

    // "Nahi, Mukesh ko". One change only, and only to a name we are sure of.
    final others = await _candidates(other);
    if (stop.isCompleted) return _sayStopped(await stop.future);
    if (others.length > 1) return _choose(other, others, stop);
    final match = await ContactsService.instance.find(other);
    if (stop.isCompleted) return _sayStopped(await stop.future);
    if (match == null || !match.isSure) {
      await say(tr('$other naam contacts mein nahi mila. Call cancel kar diya.',
          'I couldn\'t find $other in your contacts. I cancelled the call.'));
      return;
    }
    if (ContactsService.sameNumber(match.contact.number, target.number)) {
      await say(tr('Samajh nahi aaya, isliye call nahi kiya.',
          'I didn\'t understand, so I didn\'t call.'));
      return;
    }
    await _ask(_fromMatch(other, match), stop, mayChange: false);
  }

  static bool _isNumber(String spoken) =>
      RegExp(r'^[\d+\-\s()]+$').hasMatch(spoken);

  Future<List<Contact>> _candidates(String spoken) async => _isNumber(spoken)
      ? const <Contact>[]
      : await ContactsService.instance.candidates(spoken);

  /// Lets the user pick from [people]. A tap calls at once. A spoken name is
  /// asked about first, because it can be misheard.
  Future<void> _choose(
      String spoken, List<Contact> people, Completer<CallStop> stop) async {
    final pick = _pick = Completer<Contact>();
    final shown = people.take(_mostChoices).toList();
    var page = 0;
    var isOff = false;
    Timer? timer;
    final timeUp = Completer<void>();
    final isOnePerson =
        people.every((c) => ContactsService.sameName(c, people.first));
    void update() {
      if (stop.isCompleted || pick.isCompleted || isOff) return;
      final first = page * _choicesPerPage;
      pending.value = PendingCall.choose(
        shown.skip(first).take(_choicesPerPage).toList(),
        question: isOnePerson ? tr('Kis number par?',
            'Which number?') : tr('Kisko call karun?', 'Who should I call?'),
        hasMore: first + _choicesPerPage < shown.length,
      );
    }

    void startTimer() {
      timer?.cancel();
      timer = Timer(ReplyWindow.tick * _pickTicks, () {
        if (!timeUp.isCompleted) timeUp.complete();
      });
    }

    _showMore = () {
      if ((page + 1) * _choicesPerPage >= shown.length) return;
      page++;
      update();
      if (timer != null) startTimer(); // Time to read the new names.
    };

    mic.value = CallMic.speaking;
    update();
    await Future.any([
      () async {
        // If it can't be spoken, the list is still there to tap.
        await say(isOnePerson
            ? tr(
                '${people.first.name} ke ${people.length} number hain. '
                    'Kis par call karun?',
                '${people.first.name} has ${people.length} numbers. '
                    'Which one should I call?')
            : tr('$spoken naam ke kai contacts hain. Kisko call karun?',
                'Several contacts match $spoken. Who should I call?'));
        await Future<void>.delayed(ReplyWindow.tick);
      }(),
      stop.future,
      pick.future,
    ]);

    var result = const WindowResult(Heard.closed);
    if (!stop.isCompleted && !pick.isCompleted) {
      final window = _window = ReplyWindow(
        seconds: _questionSeconds,
        silenceMeansYes: false,
        onListening: () => mic.value = CallMic.listening,
        onNo: () {
          isOff = true;
          pending.value = null;
        },
      );
      result = await window.open();
      mic.value = CallMic.none;
      _window = null;
    } else {
      unawaited(TtsService.instance.stop());
    }

    Contact? named;
    if (!stop.isCompleted && !pick.isCompleted && !result.saidNo) {
      if (result.heard == Heard.speech && result.isComplete) {
        final fits = ContactsService.narrow(
            people, ReplyWords.nameIn(result.text));
        if (fits.length == 1) named = fits.first;
        // "Doosra" means the second name on the screen.
        final position = ReplyWords.positionIn(result.text);
        final onScreen = shown.skip(page * _choicesPerPage).take(_choicesPerPage);
        if (fits.isEmpty && position != null) {
          named = onScreen.elementAtOrNull(position - 1);
        }
      }
      if (named == null) {
        mic.value = CallMic.tapOnly;
        startTimer();
        await Future.any([stop.future, pick.future, timeUp.future]);
        timer?.cancel();
      }
    }
    _showMore = null;

    if (stop.isCompleted) return _sayStopped(await stop.future);
    if (pick.isCompleted) {
      return _place(_targetFor(await pick.future), stop);
    }
    if (result.saidNo) {
      return _sayNoCall(tr('Theek hai, call cancel kar diya.',
          'Okay, I cancelled the call.'));
    }
    if (named == null) {
      return _sayNoCall(tr('Jawab nahi mila, isliye call nahi kiya.',
          'I got no answer, so I didn\'t call.'));
    }
    await _ask(_targetFor(named), stop, mayChange: false);
  }

  _Target _targetFor(Contact contact) => _Target(contact.name, contact.number,
      isSure: false, question: tr('${contact.name} ko call karun?',
          'Shall I call ${contact.name}?'));

  Future<_Target?> _findTarget(String spoken, List<Contact> people) async {
    if (_isNumber(spoken)) {
      // Digits are easy to mishear, and there is no saved name to check.
      final digits = spoken.replaceAll(RegExp(r'[^\d+]'), '');
      return _Target(spoken, digits,
          isSure: false,
          question: tr('${digits.split('').join(' ')} par call karun?',
              'Shall I call ${digits.split('').join(' ')}?'));
    }
    final match = await ContactsService.instance.find(spoken);
    if (match != null) return _fromMatch(spoken, match);
    // One number saved under several names that all fit.
    return people.isEmpty ? null : _targetFor(people.first);
  }

  _Target _fromMatch(String spoken, ContactMatch match) => _Target(
        match.contact.name,
        match.contact.number,
        isSure: match.isSure,
        question: tr('${match.contact.name} ko call karun?',
            'Shall I call ${match.contact.name}?'),
      );

  /// Announces [target] and acts on the answer. Returns another name if the
  /// user gave one and [mayChange] allows it, otherwise null.
  Future<String?> _ask(_Target target, Completer<CallStop> stop,
      {required bool mayChange, bool isRepeat = false}) async {
    final yes = _yes = Completer<void>();
    var isOff = false;
    void update([int? seconds]) {
      if (stop.isCompleted || isOff) return;
      pending.value = PendingCall(target.name,
          question: target.isSure
              ? tr('Call kar rahi hoon', 'Calling')
              : isRepeat
                  ? tr('Theek se sunai nahi diya. Call karun?',
                      'I couldn\'t hear that well. Shall I call?')
                  : tr('Call karun?', 'Shall I call?'),
          needsYes: !target.isSure, secondsLeft: target.isSure ? seconds : null);
    }

    mic.value = CallMic.speaking;
    update();
    var wasSaid = true;
    await Future.any([
      () async {
        wasSaid = await say(target.isSure
            ? tr('${target.name} ko call kar rahi hoon.', 'Calling ${target.name}.')
            : target.question);
        // So the mic doesn't catch the end of VANI's own voice.
        await Future<void>.delayed(ReplyWindow.tick);
      }(),
      stop.future,
      yes.future,
    ]);

    var result = const WindowResult(Heard.closed);
    if (!stop.isCompleted && !yes.isCompleted && !wasSaid) {
      await _sayNoCall(tr('Awaaz nahi chali, isliye call nahi kiya.',
          'My voice didn\'t work, so I didn\'t call.'));
      return null;
    }
    if (!stop.isCompleted && !yes.isCompleted) {
      final window = _window = ReplyWindow(
        seconds: target.isSure ? countdownSeconds : _questionSeconds,
        silenceMeansYes: target.isSure,
        inHindi: isRepeat,
        onListening: () => mic.value = CallMic.listening,
        onSecondsLeft: update,
        // The call is off. Take the countdown away while the user finishes.
        onNo: () {
          isOff = true;
          pending.value = null;
        },
      );
      result = await window.open();
      mic.value = CallMic.none;
      _window = null;

      // Noise, chatter or a mic problem: the buttons still work for a while.
      if (!target.isSure && _isUnclear(result)) {
        mic.value = CallMic.tapOnly;
        final timeUp = Completer<void>();
        final timer = Timer(ReplyWindow.tick * _tapTicks, timeUp.complete);
        await Future.any([stop.future, yes.future, timeUp.future]);
        timer.cancel();
      }
    } else {
      unawaited(TtsService.instance.stop());
    }

    if (stop.isCompleted) {
      await _sayStopped(await stop.future);
      return null;
    }
    if (yes.isCompleted) {
      await _place(target, stop);
      return null;
    }

    // In a noisy place even "haan" can get lost. Ask once more, with buttons.
    // A mic that doesn't work at all is different: say so and stop.
    if (target.isSure && result.heard != Heard.failed && _isUnclear(result)) {
      return _ask(target.askAgain(), stop, mayChange: false, isRepeat: true);
    }

    switch (result.heard) {
      case Heard.silence when target.isSure:
        await _place(target, stop);
      case Heard.silence:
        await _sayNoCall(tr('Jawab nahi mila, isliye call nahi kiya.',
            'I got no answer, so I didn\'t call.'));
      case Heard.unclear:
        await _sayNoCall(tr('Samajh nahi aaya, isliye call nahi kiya.',
            'I didn\'t understand, so I didn\'t call.'));
      case Heard.failed || Heard.closed:
        await _sayNoCall(tr('Mic theek se nahi chala, isliye call nahi kiya.',
            'The mic didn\'t work well, so I didn\'t call.'));
      case Heard.speech:
        final reply = ReplyWords.read(result.text);
        switch (reply.kind) {
          case ReplyKind.yes when result.isComplete && !result.saidNo:
            await _place(target, stop);
          case ReplyKind.no:
            await _sayNoCall(tr('Theek hai, call cancel kar diya.',
                'Okay, I cancelled the call.'));
          // If a no was heard and then vanished, the "name" may be that no.
          case ReplyKind.otherName
              when result.isComplete &&
                  mayChange &&
                  result.saidNo == ReplyWords.hasNo(result.text):
            pending.value = null;
            return reply.name;
          default:
            await _sayNoCall(result.saidNo
                ? tr('Theek hai, call cancel kar diya.',
                    'Okay, I cancelled the call.')
                : tr('Samajh nahi aaya, isliye call nahi kiya.',
                    'I didn\'t understand, so I didn\'t call.'));
        }
    }
    return null;
  }

  /// Neither a yes, a no, silence nor another name.
  static bool _isUnclear(WindowResult result) => switch (result.heard) {
        Heard.unclear || Heard.failed => true,
        Heard.silence || Heard.closed => false,
        Heard.speech => !result.saidNo &&
            (!result.isComplete ||
                ReplyWords.read(result.text).kind == ReplyKind.unclear),
      };

  Future<void> _sayNoCall(String why) async {
    pending.value = null;
    await say(why);
  }

  Future<void> _sayStopped(CallStop why) async {
    final line = tr('Theek hai, call cancel kar diya.',
        'Okay, I cancelled the call.');
    // If the user left or started something else, don't talk over it.
    why == CallStop.cancelButton ? await say(line) : show(line);
  }

  Future<void> _place(_Target target, Completer<CallStop> stop) async {
    final ok = await _call.dialNumber(target.number,
        stillWanted: () => !stop.isCompleted);
    _wasPlaced = ok;
    if (stop.isCompleted && !ok) return _sayStopped(await stop.future);
    pending.value = null;
    if (!ok) await say(tr('Phone app nahi khul paya.',
        'I couldn\'t open the phone app.'));
  }
}
