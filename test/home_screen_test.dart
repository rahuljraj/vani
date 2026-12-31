// Home and the conversation, with the mic button and the call questions.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vani/core/words.dart';
import 'package:vani/screens/home_screen.dart';
import 'package:vani/screens/people_screen.dart';
import 'package:vani/screens/vani_widgets.dart';
import 'package:vani/services/app_registry.dart';
import 'package:vani/services/audio_service.dart';
import 'package:vani/services/chat_store.dart';
import 'package:vani/services/contacts_service.dart';
import 'package:vani/services/fast_intent_engine.dart';
import 'package:vani/services/people.dart';
import 'package:vani/services/tts_service.dart';

import 'support/fakes.dart';

/// A mic the test controls. Like the real one, stopping it reports silence.
class _Mic implements AudioService {
  int starts = 0;
  int stops = 0;
  void Function(String)? onWords;
  bool replyWorks = true;
  Completer<void>? replyGate;
  String heard = '';
  Completer<void>? startGate;
  void Function()? _onSilence;

  void goQuiet() => _onSilence?.call();

  /// Set while VANI waits for an answer about a call.
  void Function(MicEvent)? onReply;

  @override
  Future<bool> listenForReply({
    required Duration listenFor,
    required String localeId,
    required void Function(MicEvent event) onEvent,
  }) async {
    onReply = onEvent;
    await replyGate?.future;
    return replyWorks;
  }

  @override
  Future<void> stopListeningForReply() async => onReply = null;

  @override
  Future<bool> startSttListening({
    required void Function(String text) onResult,
    void Function(String text)? onWords,
    void Function()? onAutoStop,
    Duration listenFor = const Duration(seconds: 15),
    Duration pauseFor = const Duration(seconds: 4),
  }) async {
    starts++;
    await startGate?.future;
    _onSilence = onAutoStop;
    this.onWords = onWords;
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

  late Directory chatFolder;
  setUp(() => chatFolder = Directory.systemTemp.createTempSync('vani_chats'));
  tearDown(() => chatFolder.deleteSync(recursive: true));

  Future<void> open(WidgetTester tester,
      {Map<String, String> contacts = const {'Raju': '9000000001'},
      List<Contact> people = const []}) async {
    phone = FakePhone(contacts: contacts);
    await phone.install();
    SharedPreferences.setMockInitialValues({});
    People.instanceForTest = null;
    ChatStore.instanceForTest = ChatStore(folder: chatFolder);
    for (final person in people) {
      await People.instance.add(person);
    }
    TtsService.instanceForTest = tts = FakeTts();
    AudioService.instanceForTest = mic = _Mic();
    await tester.pumpWidget(MaterialApp(
      home: const HomeScreen(),
      routes: {
        '/apps': (_) => const Scaffold(body: Text('all apps')),
        '/people': (_) => const PeopleScreen(),
      },
    ));
    await tester.pump();
  }

  // The screen animates all the time, so pumpAndSettle would never return.
  Future<void> wait(WidgetTester tester, [int ms = 100]) async {
    for (var i = 0; i < ms; i += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// A small phone with Android's largest text.
  void useSmallPhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  final talk = find.byKey(const Key('talk'));
  final stop = find.byKey(const Key('done'));
  final home = find.textContaining('Kya karun');

  testWidgets('one tap keeps listening after the finger lifts', (tester) async {
    await open(tester);
    expect(home, findsOneWidget);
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

  testWidgets('shows the words as they are heard, then the conversation',
      (tester) async {
    await open(tester);
    await tester.ensureVisible(find.text('Torch'));
    await tester.tap(find.text('Torch'));
    await wait(tester);
    expect(find.text('Sun rahi hoon'), findsOneWidget);
    expect(find.text('Jaise: "Torch jalao"'), findsOneWidget);
    mic.onWords!('torch chalu');
    await wait(tester);
    expect(find.text('torch chalu'), findsOneWidget);
    mic.heard = 'torch chalu karo';
    mic.goQuiet();
    await wait(tester, 2000);
    expect(find.text('torch chalu karo'), findsOneWidget);
    expect(find.text(tts.spoken.last), findsOneWidget);
    await tester.binding.handlePopRoute();
    await wait(tester);
    expect(find.text('torch chalu karo'), findsNothing);
    expect(home, findsOneWidget);
  });

  testWidgets('going back while listening runs nothing', (tester) async {
    await open(tester);
    await tester.tap(talk);
    await wait(tester);
    mic.heard = 'torch chalu karo';
    await tester.binding.handlePopRoute();
    await wait(tester, 2000);
    expect(phone.actions, isEmpty);
    expect(home, findsOneWidget);
  });

  testWidgets('"Roko" drops what was heard and goes back', (tester) async {
    await open(tester);
    await tester.tap(talk);
    await wait(tester);
    mic.heard = 'torch chalu karo';
    await tester.tap(find.text('Roko'));
    await wait(tester, 2000);
    expect(phone.actions, isEmpty);
    expect(home, findsOneWidget);
    expect(talk, findsOneWidget);
  });

  testWidgets('"Likhiye" while listening opens the keyboard and runs nothing',
      (tester) async {
    await open(tester);
    await tester.tap(talk);
    await wait(tester);
    mic.heard = 'torch chalu karo';
    await tester.tap(find.text('Likhiye'));
    await wait(tester, 2000);
    expect(phone.actions, isEmpty);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('listening keeps the conversation in view, "Nayi baat" ends it',
      (tester) async {
    await open(tester);
    Future<void> say(String words) async {
      await tester.tap(talk);
      await wait(tester);
      mic.heard = words;
      mic.goQuiet();
      await wait(tester, 2000);
    }

    await say('torch chalu karo');
    await tester.tap(talk);
    await wait(tester);
    expect(stop, findsOneWidget);
    expect(find.text('torch chalu karo'), findsOneWidget);
    mic.goQuiet();
    await wait(tester);
    expect(find.text('torch chalu karo'), findsOneWidget,
        reason: 'silence in a conversation stays there');

    await tester.binding.handlePopRoute();
    await wait(tester);
    expect(home, findsOneWidget);
    await say('torch band karo');
    expect(find.text('torch chalu karo'), findsOneWidget,
        reason: 'the same conversation goes on');

    await tester.tap(find.text('Nayi baat'));
    await wait(tester);
    expect(home, findsOneWidget);
    await say('torch band karo');
    expect(find.text('torch chalu karo'), findsNothing);
  });

  Future<void> say(WidgetTester tester, String words) async {
    await tester.tap(talk);
    await wait(tester);
    mic.heard = words;
    mic.goQuiet();
    await wait(tester, 2000);
  }

  testWidgets('chats survive a restart, and the newest one goes on',
      (tester) async {
    await open(tester);
    await say(tester, 'torch chalu karo');
    await tester.pumpWidget(const SizedBox());
    await open(tester);
    expect(home, findsOneWidget);
    await say(tester, 'torch band karo');
    expect(find.text('torch chalu karo'), findsOneWidget);
    expect(ChatStore.instance.chats, hasLength(1));
  });

  testWidgets('an old chat can be found, opened, continued and deleted',
      (tester) async {
    await open(tester);
    await say(tester, 'torch chalu karo');
    await tester.tap(find.text('Nayi baat'));
    await wait(tester);
    await say(tester, 'mere liye gaana gao');

    Future<void> openChats() async {
      await tester.tap(find.byTooltip('Menu'));
      await wait(tester, 1000);
      await tester.tap(find.text('Baatein'));
      await wait(tester, 1000);
    }

    await openChats();
    await tester.enterText(find.byType(TextField), 'Torch');
    await wait(tester);
    expect(find.text('mere liye gaana gao'), findsNothing);
    await tester.tap(find.text('torch chalu karo'));
    await wait(tester, 1000);
    await say(tester, 'torch band karo');
    expect(find.text('torch chalu karo'), findsOneWidget);
    expect(find.text('mere liye gaana gao'), findsNothing);
    expect(ChatStore.instance.chats, hasLength(2));

    await openChats();
    await tester.tap(find.byTooltip('Hatayein').first);
    await wait(tester, 500);
    await tester.tap(find.text('Rehne dijiye'));
    await wait(tester, 500);
    expect(ChatStore.instance.chats, hasLength(2));
    await tester.tap(find.byTooltip('Hatayein').first);
    await wait(tester, 500);
    await tester.tap(find.text('Hatayein'));
    await wait(tester, 500);
    expect(find.text('torch chalu karo'), findsNothing);
    expect(find.text('mere liye gaana gao'), findsOneWidget);
    expect(chatFolder.listSync(), hasLength(1));

    // The deleted chat was the open one.
    await tester.binding.handlePopRoute();
    await wait(tester, 500);
    await tester.binding.handlePopRoute();
    await wait(tester, 500);
    expect(home, findsOneWidget);
  });

  testWidgets('English changes every page, what VANI says, and stays',
      (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Menu'));
    await wait(tester, 1000);
    await tester.tap(find.text('Bhasha'));
    await wait(tester, 1000);
    await tester.tap(find.text('English'));
    await wait(tester);
    expect(find.text('Which language should VANI use?'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await wait(tester, 1000);
    expect(find.text('Chats'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await wait(tester, 1000);
    expect(find.text('Speak'), findsOneWidget);
    expect(find.text('Boliye'), findsNothing);

    await say(tester, 'turn on the torch');
    expect(tts.spoken.last, 'Turning on the torch');
    await say(tester, 'call raju');
    expect(tts.spoken.last, 'Calling Raju.');
    expect(find.text('Say "no" to stop'), findsOneWidget);
    mic.onReply!(const MicText('no', isFinal: true));
    await wait(tester, 1000);
    expect(tts.spoken.last, 'Okay, I cancelled the call.');
    expect(phone.actions, ['torch:true']);

    // Hinglish is still understood.
    await say(tester, 'torch band karo');
    expect(phone.actions, ['torch:true', 'torch:false']);

    Words.language.value = VaniLanguage.hinglish;
    await Words.load();
    expect(Words.isEnglish, isTrue);
  });

  testWidgets('opening the menu turns the mic off and runs nothing',
      (tester) async {
    await open(tester);
    await tester.tap(talk);
    await wait(tester);
    mic.heard = 'torch chalu karo';
    await tester.tap(find.byTooltip('Menu'));
    await wait(tester, 2000);
    expect(mic.stops, 1);
    expect(find.text('Baatein'), findsOneWidget);
    expect(phone.actions, isEmpty);
  });

  testWidgets('Boliye and Likhiye are only on the home screen', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Menu'));
    await wait(tester, 1000);
    for (final page in [null, 'Baatein', 'Bhasha']) {
      if (page != null) {
        await tester.tap(find.text(page));
        await wait(tester, 1000);
      }
      expect(find.text('Boliye'), findsNothing);
      expect(find.text('Likhiye'), findsNothing);
      if (page != null) {
        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      }
      await wait(tester, 1000);
    }
  });

  testWidgets('the tile closes an open page before VANI listens',
      (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Menu'));
    await wait(tester, 1000);
    await tester.tap(find.text('Baatein'));
    await wait(tester, 1000);
    phone.autoListen = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await wait(tester, 1000);
    expect(mic.starts, 1);
    expect(stop, findsOneWidget);
    expect(find.text('Baat dhundhiye'), findsNothing);
  });

  testWidgets('"Sab hatayein" deletes every chat, only after a yes',
      (tester) async {
    await open(tester);
    ChatStore.instance.add('torch jalao', isUser: true);
    ChatStore.instance.startNew();
    ChatStore.instance.add('gaana gao', isUser: true);
    await tester.tap(find.byTooltip('Menu'));
    await wait(tester, 1000);
    await tester.tap(find.text('Baatein'));
    await wait(tester, 1000);
    for (final (answer, left) in [('Rehne dijiye', 2), ('Hatayein', 0)]) {
      await tester.tap(find.text('Sab hatayein'));
      await wait(tester, 500);
      await tester.tap(find.text(answer));
      await wait(tester, 500);
      expect(ChatStore.instance.chats, hasLength(left));
    }
    expect(find.text('Sab hatayein'), findsNothing);
  });

  group('people on the home screen', () {
    const raju = Contact('Raju', '9000000001');

    testWidgets('are added from the contacts, stay, and can be removed',
        (tester) async {
      await open(tester, contacts: const {
        'Raju': '9000000001',
        'Sharma Ji': '9000000002',
      });
      await tester.tap(find.text('Jodein'));
      await wait(tester, 1000);
      await tester.enterText(find.byType(TextField), 'raj');
      await wait(tester);
      expect(find.text('Sharma Ji'), findsNothing);
      await tester.tap(find.text('Raju'));
      await wait(tester);
      expect(People.instance.list.value.single.number, '9000000001');

      final again = People();
      await again.load();
      expect(again.list.value.single.name, 'Raju');

      await tester.enterText(find.byType(TextField), '');
      await wait(tester);
      await tester.tap(find.text('Hatayein'));
      await wait(tester);
      expect(People.instance.list.value, isEmpty);
      expect(phone.actions, isEmpty);
    });

    testWidgets('a tap counts down like a spoken call, and Cancel stops it',
        (tester) async {
      await open(tester, people: const [raju]);
      await tester.tap(find.text('Raju'));
      await wait(tester, 1000);
      expect(find.text('Rokna ho to "nahi" boliye'), findsOneWidget);
      expect(phone.actions, isEmpty);
      await tester.tap(find.text('Cancel'));
      await wait(tester, 8000);
      expect(phone.actions, isEmpty);

      await tester.binding.handlePopRoute();
      await wait(tester);
      await tester.tap(find.text('Raju'));
      await wait(tester, 1000);
      await tester.tap(find.text('Abhi call karo'));
      await wait(tester, 500);
      expect(phone.actions, ['call:9000000001']);
    });

    testWidgets('an old number is never called', (tester) async {
      await open(tester,
          contacts: const {'Raju': '9000000009'}, people: const [raju]);
      await tester.tap(find.text('Raju'));
      await wait(tester, 1000);
      await tester.tap(find.text('Abhi call karo'));
      await wait(tester, 500);
      expect(phone.actions, ['call:9000000009']);
    });
  });

  testWidgets('the keyboard icon is in the middle of its button',
      (tester) async {
    await open(tester);
    final icon = find.byIcon(Icons.keyboard_rounded);
    final button = find.ancestor(of: icon, matching: find.byType(VaniButton));
    expect(tester.getCenter(icon).dx,
        moreOrLessEquals(tester.getCenter(button).dx, epsilon: 0.5));
  });

  test('every tile suggests a command that VANI knows', () {
    addTearDown(() => Words.language.value = VaniLanguage.hinglish);
    const actions = {
      'Bhajan': 'youtube_search',
      'Rasta': 'maps_navigate',
      'Directions': 'maps_navigate',
      'Torch': 'torch_toggle',
    };
    for (final language in VaniLanguage.values) {
      Words.language.value = language;
      for (final tile in homeTiles) {
        expect(FastIntentEngine.tryMatch(tile.say)?.actionCode,
            actions[tile.name], reason: tile.say);
      }
      final call = FastIntentEngine.tryMatch(homeExample)!;
      expect(call.actionCode, 'phone_dial');
      expect(call.parameters['contact'], 'mummy');
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('every screen fits a small phone, ${brightness.name}',
        (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      useSmallPhone(tester);
      await open(tester, people: const [
        Contact('Raju', '9000000001'),
        Contact('Rajeshwari Venkataraman', '9000000002'),
      ]);
      expect(talk.hitTestable(), findsOneWidget);
      await tester.tap(talk);
      await wait(tester);
      expect(stop.hitTestable(), findsOneWidget);
      mic.heard = 'torch chalu karo';
      mic.goQuiet();
      await wait(tester, 2000);
      await tester.tap(find.byIcon(Icons.keyboard_rounded));
      await wait(tester);
      expect(talk.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  group('several people fit the name', () {
    const rahuls = {
      'Sri Rahulan': '9000000006',
      'Rahul Verma': '9000000004',
      'Rahul Das': '9000000001',
      'Rahul Sharma': '9000000003',
      'Rahul Office': '9000000002',
    };
    final cancel = find.text('Cancel');
    final more = find.text('Koi aur');

    Future<void> ask(WidgetTester tester) async {
      await open(tester, contacts: rahuls);
      await tester.tap(talk);
      await wait(tester);
      mic.heard = 'rahul ko call karo';
      await tester.tap(stop);
      await wait(tester, 1000);
    }

    testWidgets('shows three, and a tap calls that number', (tester) async {
      await ask(tester);
      expect(find.text('Rahul Das'), findsOneWidget);
      expect(find.text('Rahul Sharma'), findsOneWidget);
      expect(find.text('Rahul Verma'), findsNothing);
      expect(find.text('Number ka end: 0003'), findsOneWidget);
      await tester.tap(find.text('Rahul Sharma'));
      await wait(tester, 1000);
      expect(phone.actions, ['call:9000000003']);
      expect(cancel, findsNothing);
      expect(talk, findsOneWidget);
    });

    testWidgets('"Koi aur" shows the rest, best fit first', (tester) async {
      await ask(tester);
      await tester.tap(more);
      await wait(tester);
      expect(find.text('Rahul Das'), findsNothing);
      expect(tester.getTopLeft(find.text('Rahul Verma')).dy,
          lessThan(tester.getTopLeft(find.text('Sri Rahulan')).dy));
      expect(more, findsNothing);
      await tester.tap(find.text('Rahul Verma'));
      await wait(tester, 1000);
      expect(phone.actions, ['call:9000000004']);
    });

    testWidgets('stays long enough to read, then goes without calling',
        (tester) async {
      await ask(tester);
      mic.onReply!(const MicError('error_network'));
      await wait(tester, 15000);
      await tester.tap(more);
      await wait(tester, 15000);
      expect(cancel, findsOneWidget, reason: 'new names, new time');
      await wait(tester, 10000);
      expect(cancel, findsNothing);
      expect(phone.actions, isEmpty);
    });

    testWidgets('Cancel, also right after a tap on a name, calls nobody',
        (tester) async {
      await ask(tester);
      await tester.tap(cancel);
      await wait(tester, 1000);
      expect(cancel, findsNothing);
      expect(tts.spoken.last, 'Theek hai, call cancel kar diya.');

      await ask(tester);
      phone.permissionGate = Completer();
      await tester.tap(find.text('Rahul Das'));
      await wait(tester);
      await tester.tap(cancel);
      phone.permissionGate!.complete();
      await wait(tester, 1000);
      expect(phone.actions, isEmpty);
    });

    testWidgets('says when it is listening, and when it is not',
        (tester) async {
      await open(tester, contacts: rahuls);
      final speech = tts.gate = Completer();
      final micStart = mic.replyGate = Completer();
      await tester.tap(talk);
      await wait(tester);
      mic.heard = 'rahul ko call karo';
      await tester.tap(stop);
      await wait(tester, 500);
      expect(find.text('VANI bol rahi hai'), findsOneWidget);
      speech.complete();
      await wait(tester, 500);
      expect(find.textContaining('Sun rahi hoon'), findsNothing,
          reason: 'the mic is not on yet');
      micStart.complete();
      await wait(tester);
      expect(find.text('Naam boliye'), findsOneWidget);
      mic.onReply!(const MicError('error_network'));
      await wait(tester);
      expect(find.textContaining('Sun rahi hoon'), findsNothing);
      expect(find.text('Naam par tap kijiye'), findsOneWidget);
      await tester.tap(cancel);
      await wait(tester, 1000);
    });

    testWidgets('never says it is listening if the mic did not start',
        (tester) async {
      await open(tester, contacts: rahuls);
      mic.replyWorks = false;
      await tester.tap(talk);
      await wait(tester);
      mic.heard = 'rahul ko call karo';
      await tester.tap(stop);
      for (var i = 0; i < 20; i++) {
        await wait(tester, 50);
        expect(find.textContaining('Sun rahi hoon'), findsNothing);
      }
      expect(find.text('Naam par tap kijiye'), findsOneWidget);
      await tester.tap(cancel);
      await wait(tester, 1000);
    });

    testWidgets('"doosra" means the second name on the screen',
        (tester) async {
      await ask(tester);
      mic.onReply!(const MicText('doosra wala', isFinal: true));
      await wait(tester, 500);
      expect(find.text('Call karun?'), findsOneWidget);
      expect(find.text('Rahul Office'), findsOneWidget);
      expect(phone.actions, isEmpty);
      mic.onReply!(const MicText('haan', isFinal: true));
      await wait(tester, 500);
      expect(phone.actions, ['call:9000000002']);
    });

    testWidgets('after "Koi aur", "pehla" means the first new name',
        (tester) async {
      await ask(tester);
      await tester.tap(more);
      await wait(tester);
      mic.onReply!(const MicText('pehla', isFinal: true));
      await wait(tester, 500);
      expect(find.text('Rahul Verma'), findsOneWidget);
      mic.onReply!(const MicText('nahi', isFinal: true));
      await wait(tester, 500);
      expect(phone.actions, isEmpty);
    });

    testWidgets('"teesra" with only two names left calls nobody',
        (tester) async {
      await ask(tester);
      await tester.tap(more);
      await wait(tester);
      mic.onReply!(const MicText('teesra', isFinal: true));
      await wait(tester, 500);
      expect(find.text('Naam par tap kijiye'), findsOneWidget);
      await wait(tester, 21000);
      expect(phone.actions, isEmpty);
    });

    testWidgets('"nahi" closes the list at once', (tester) async {
      await ask(tester);
      mic.onReply!(const MicText('nahi', isFinal: true));
      await wait(tester, 500);
      expect(cancel, findsNothing);
      expect(tts.spoken.last, 'Theek hai, call cancel kar diya.');
      expect(phone.actions, isEmpty);
    });

    testWidgets('leaving the app closes the list', (tester) async {
      await ask(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await wait(tester, 1000);
      expect(cancel, findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await wait(tester, 1000);
      expect(phone.actions, isEmpty);
    });

    testWidgets('a tap works while VANI is still speaking', (tester) async {
      await open(tester, contacts: rahuls);
      tts.gate = Completer();
      await tester.tap(talk);
      await wait(tester);
      mic.heard = 'rahul ko call karo';
      await tester.tap(stop);
      await wait(tester, 500);
      await tester.tap(find.text('Rahul Office'));
      await wait(tester, 500);
      expect(phone.actions, ['call:9000000002']);
      tts.gate!.complete();
      await wait(tester, 500);
    });

    testWidgets('fits a small phone with the largest text', (tester) async {
      useSmallPhone(tester);
      await ask(tester);
      expect(tester.takeException(), isNull);
      expect(cancel.hitTestable(), findsOneWidget);
      await tester.tap(cancel);
      await wait(tester, 1000);
      expect(phone.actions, isEmpty);
    });
  });

  group('a waiting call', () {
    final cancel = find.text('Cancel');

    Future<void> startCall(WidgetTester tester, [String name = 'raju']) async {
      await open(tester);
      await tester.tap(talk);
      await wait(tester);
      mic.heard = '$name ko call karo';
      await tester.tap(stop);
      await wait(tester, 1000);
      expect(mic.onReply, isNotNull, reason: 'VANI is listening for "nahi"');
    }

    /// Longer than the countdown, with the user silent on a working mic.
    Future<void> staySilent(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        mic.onReply?.call(MicLevel(i.isEven ? -2 : 1));
        await wait(tester, 1000);
        if (i >= 4) mic.onReply?.call(const MicError('error_speech_timeout'));
      }
    }

    testWidgets('shows the saved name, a countdown and Cancel, then calls',
        (tester) async {
      await startCall(tester);
      expect(find.text('Raju'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('Rokna ho to "nahi" boliye'),
          findsOneWidget);
      await wait(tester, 1000);
      expect(find.text('4'), findsOneWidget);
      expect(cancel, findsOneWidget);
      expect(phone.actions, isEmpty);
      await staySilent(tester);
      expect(phone.actions, ['call:9000000001']);
      expect(cancel, findsNothing);
      expect(talk, findsOneWidget);
    });

    for (final name in ['raju', 'raji']) {
      testWidgets('"$name": Cancel can be tapped on a small phone',
          (tester) async {
        useSmallPhone(tester);
        await startCall(tester, name);
        expect(tester.takeException(), isNull);
        expect(cancel.hitTestable(), findsOneWidget);
        await tester.tap(cancel);
        await staySilent(tester);
        expect(phone.actions, isEmpty);
      });
    }

    testWidgets('after noise, the Haan button calls even if the mic then fails',
        (tester) async {
      await startCall(tester);
      mic.onReply!(const MicError('error_no_match'));
      await wait(tester, 500);
      expect(phone.actions, isEmpty);
      expect(find.text('"Haan" ya "nahi" boliye'),
          findsOneWidget);
      mic.onReply!(const MicError('error_network'));
      await wait(tester, 4000);
      expect(cancel, findsOneWidget);
      expect(find.text('Button dabaiye'), findsOneWidget);
      await tester.tap(find.text('Haan, call karo'));
      await wait(tester, 500);
      expect(phone.actions, ['call:9000000001']);
    });

    testWidgets('after noise, doing nothing never calls', (tester) async {
      await startCall(tester);
      mic.onReply!(const MicError('error_no_match'));
      await wait(tester, 500);
      await staySilent(tester);
      await staySilent(tester);
      expect(phone.actions, isEmpty);
      expect(cancel, findsNothing);
    });

    testWidgets('Cancel stops it', (tester) async {
      await startCall(tester);
      await tester.tap(cancel);
      await staySilent(tester);
      expect(phone.actions, isEmpty);
      expect(tts.spoken.last, 'Theek hai, call cancel kar diya.');
      expect(talk, findsOneWidget);
    });

    testWidgets('Cancel wins after "haan", until Android has the call',
        (tester) async {
      await startCall(tester);
      final gate = phone.permissionGate = Completer<void>();
      mic.onReply!(const MicText('haan', isFinal: true));
      await wait(tester);
      await tester.tap(cancel);
      await wait(tester);
      gate.complete();
      await staySilent(tester);
      expect(phone.actions, isEmpty);
    });

    testWidgets('leaving the app stops it', (tester) async {
      await startCall(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await staySilent(tester);
      expect(phone.actions, isEmpty);
      expect(cancel, findsNothing);
    });

    testWidgets('the Quick Settings tile stops it and listens again',
        (tester) async {
      await startCall(tester);
      phone.autoListen = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await wait(tester);
      expect(stop, findsOneWidget);
      expect(mic.starts, 2);
      await staySilent(tester);
      expect(mic.onReply, isNull, reason: 'no longer waiting about the call');
      expect(phone.actions, isEmpty);
    });

    testWidgets('opening the menu stops it', (tester) async {
      await startCall(tester);
      await tester.tap(find.byTooltip('Menu'));
      await wait(tester, 1000);
      await tester.tap(find.text('Apps'));
      await wait(tester, 1000);
      expect(find.text('all apps'), findsOneWidget);
      await staySilent(tester);
      expect(phone.actions, isEmpty);
    });

    Future<void> type(WidgetTester tester, String command) async {
      final keyboard = find.byIcon(Icons.keyboard_rounded);
      if (keyboard.evaluate().isNotEmpty) {
        await tester.tap(keyboard);
        await tester.pump();
      }
      await tester.enterText(find.byType(TextField), command);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await wait(tester);
    }

    testWidgets('Cancel works while VANI is still speaking', (tester) async {
      await open(tester);
      final gate = tts.gate = Completer<void>();
      await type(tester, 'raju ko call karo');
      await tester.tap(cancel);
      tts.gate = null;
      gate.complete();
      await staySilent(tester);
      expect(phone.actions, isEmpty);
      expect(mic.onReply, isNull);
    });

    for (final (what, stopIt) in <(String, Future<void> Function(WidgetTester))>[
      ('the mic button', (tester) => tester.tap(talk)),
      ('leaving the app', (tester) async {
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
      }),
    ]) {
      testWidgets('$what stops it while the contact is looked up',
          (tester) async {
        await open(tester);
        final gate = phone.contactsGate = Completer<void>();
        await type(tester, 'raju ko call karo');
        await stopIt(tester);
        await wait(tester);
        gate.complete();
        await wait(tester, 1000);
        await staySilent(tester);
        expect(phone.actions, isEmpty);
      });
    }

    testWidgets('a command still being worked out is dropped for a newer one',
        (tester) async {
      await open(tester);
      final gate = phone.appsGate = Completer<void>();
      AppRegistry.instanceForTest = null;
      await type(tester, 'raju ko call karo');
      await type(tester, 'torch chalu karo');
      gate.complete();
      await wait(tester, 1000);
      await staySilent(tester);
      expect(phone.actions, ['torch:true']);
      expect(tts.spoken, isNot(contains('Raju ko call kar rahi hoon.')));
    });

    testWidgets('"Abhi call karo" calls without waiting', (tester) async {
      await startCall(tester);
      await tester.tap(find.text('Abhi call karo'));
      await wait(tester, 500);
      expect(phone.actions, ['call:9000000001']);
    });

    testWidgets('Android back stops it and returns to the tiles',
        (tester) async {
      await startCall(tester);
      await tester.binding.handlePopRoute();
      await staySilent(tester);
      expect(phone.actions, isEmpty);
      expect(home, findsOneWidget);
    });

    testWidgets('an unsure name waits for a tap on Haan', (tester) async {
      await startCall(tester, 'raji');
      expect(find.text('5'), findsNothing);
      await tester.tap(find.text('Haan, call karo'));
      await wait(tester, 1000);
      expect(phone.actions, ['call:9000000001']);
    });
  });
}
