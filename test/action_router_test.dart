// What VANI does after it understands a command, with nothing done for real.

import 'package:flutter_test/flutter_test.dart';
import 'package:vani/services/actions/action_router.dart';
import 'package:vani/services/actions/call_action.dart';
import 'package:vani/services/actions/maps_action.dart';
import 'package:vani/services/actions/whatsapp_action.dart';
import 'package:vani/services/audio_service.dart';
import 'package:vani/services/fast_intent_engine.dart';
import 'package:vani/services/reply_window.dart';
import 'package:vani/services/tts_service.dart';

import 'support/fakes.dart';

const _apps = {
  'com.google.android.youtube': 'YouTube',
  'com.grofers.customerapp': 'Blinkit',
  'in.swiggy.android': 'Swiggy',
};

// Made-up people and numbers.
const _contacts = {
  'Mummy': '9000000001',
  'Mukesh': '9000000002',
  'Mahi': '9000000003',
  'Doctor': '9000000004',
  'Mathur': '9000000005',
  'Amit Bhai': '9000000006',
  'Papa Ji': '9000000007',
};

const _mummy = '9000000001';
const _mukesh = '9000000002';
const _askAgain = 'Theek se sunai nahi diya. Mummy ko call karun?';
const _cancelled = 'Theek hai, call cancel kar diya.';
const _unclear = 'Samajh nahi aaya, isliye call nahi kiya.';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakePhone phone;
  late FakeTts tts;
  late FakeAudio audio;
  late FakeCall call;
  late FakeMaps maps;
  late FakeWhatsApp whatsapp;
  late CallAction usedCall;
  late MapsAction usedMaps;
  late WhatsAppAction usedWhatsapp;

  setUp(() async {
    final tick = ReplyWindow.tick;
    ReplyWindow.tick = const Duration(milliseconds: 1);
    addTearDown(() => ReplyWindow.tick = tick);
    phone = FakePhone(apps: _apps, contacts: _contacts);
    await phone.install();
    usedCall = call = FakeCall();
    usedMaps = maps = FakeMaps();
    usedWhatsapp = whatsapp = FakeWhatsApp();
    TtsService.instanceForTest = tts = FakeTts();
    AudioService.instanceForTest = audio = FakeAudio();
  });

  /// Says [command], then answers VANI with each of [replies] in turn.
  Future<void> say(String command,
      {List<String> replies = const []}) async {
    audio.replies.addAll(replies);
    final intent = FastIntentEngine.tryMatch(command);
    expect(intent, isNotNull);
    await ActionRouter(call: usedCall, maps: usedMaps, whatsapp: usedWhatsapp)
        .execute(intent!);
    expect(tts.spoken, isNot(contains('Kuch gadbad ho gayi. Dobara try karein?')),
        reason: 'the app hit an error');
  }

  group('calls', () {
    test('silence places the call', () async {
      await say('mummy ko call karo', replies: ['']);
      expect(call.dialled, [_mummy]);
      expect(tts.spoken, ['Mummy ko call kar rahi hoon.']);
    });

    for (final yes in ['haan', 'haan ji', 'theek hai', 'haan call karo']) {
      test('"$yes" places the call', () async {
        await say('mummy ko call karo', replies: [yes]);
        expect(call.dialled, [_mummy]);
      });
    }

    for (final no in [
      'nahi', 'nahi rehne do', 'mat karo', 'mat', 'cancel', 'haan nahi',
      'nahi nahi mat karna', 'nahi ji', 'nahi bhai', 'nahi mukesh', 'ruko', 'नहीं', 'रहने दो',
    ]) {
      test('"$no" cancels, and nobody is called', () async {
        await say('mummy ko call karo', replies: [no]);
        expect(call.dialled, isEmpty);
        expect(tts.spoken, ['Mummy ko call kar rahi hoon.', _cancelled]);
      });
    }

    for (final other in ['tv dekho', 'mahi', 'haan mukesh', 'ko']) {
      test('unclear: "$other" twice calls nobody', () async {
        await say('mummy ko call karo', replies: [other, other]);
        expect(call.dialled, isEmpty);
        expect(tts.spoken,
            ['Mummy ko call kar rahi hoon.', _askAgain, _unclear]);
      });
    }

    for (final (answer, dialled) in [
      ('haan', [_mummy]),
      ('हाँ', [_mummy]),
      ('nahi', <String>[]),
      ('नहीं', <String>[]),
      ('', <String>[]),
      (noise, <String>[]),
      ('nahi mukesh ko', <String>[]),
    ]) {
      test('noise, then "$answer": calls ${dialled.length}', () async {
        await say('mummy ko call karo', replies: [noise, answer]);
        expect(tts.spoken[1], _askAgain);
        expect(call.dialled, dialled);
      });
    }

    for (final other in [
      'nahi mukesh ko', 'mukesh ko', 'mukesh ko call karo',
      'nahi doctor nahi mukesh ko', 'nahi mukesh ko call karo',
    ]) {
      test('"$other" announces Mukesh and calls Mukesh', () async {
        await say('mummy ko call karo', replies: [other, '']);
        expect(call.dialled, [_mukesh]);
        expect(tts.spoken, [
          'Mummy ko call kar rahi hoon.',
          'Mukesh ko call kar rahi hoon.',
        ]);
      });
    }

    for (final second in ['nahi', 'cancel', 'nahi doctor ko']) {
      test('after changing the name once, "$second" cancels', () async {
        await say('mummy ko call karo', replies: ['nahi mukesh ko', second]);
        expect(call.dialled, isEmpty);
        expect(tts.spoken.last, _cancelled);
      });
    }

    test('a new name that only sounds like a contact cancels', () async {
      await say('mummy ko call karo', replies: ['nahi mukeshh ko']);
      expect(call.dialled, isEmpty);
      expect(tts.spoken.last, contains('Call cancel kar diya.'));
    });

    test('a mic that fails to start does not place the call', () async {
      audio.available = false;
      await say('mummy ko call karo');
      expect(call.dialled, isEmpty);
      expect(tts.spoken.last, 'Mic theek se nahi chala, isliye call nahi kiya.');
    });

    test('no call when VANI could not say the name', () async {
      tts.works = false;
      await say('mummy ko call karo');
      expect(call.dialled, isEmpty);
    });

    test('an incomplete number is not called', () async {
      await say('98765 ko call karo');
      expect(call.dialled, isEmpty);
    });

    test('no name: asks who to call', () async {
      await say('call karo');
      expect(call.dialled, isEmpty);
      expect(tts.spoken, ['Kis ko call karna hai, dobara bolein?']);
    });
  });

  test('says whether a command worked', () async {
    final router =
        ActionRouter(call: usedCall, maps: usedMaps, whatsapp: usedWhatsapp);
    Future<bool> run(String command, [String reply = '']) {
      audio.replies.add(reply);
      return router.execute(FastIntentEngine.tryMatch(command)!);
    }

    expect(await run('mummy ko call karo', 'haan'), isTrue);
    expect(await run('call karo'), isFalse); // Not the call before it.
    audio.replies.clear();
    expect(await run('mummy ko call karo', 'nahi'), isFalse);
    expect(await run('torch jalao'), isTrue);

    // The next command starts while VANI is still saying what went wrong.
    final failed = run('call karo');
    final next = run('torch jalao');
    expect(await failed, isFalse);
    expect(await next, isTrue);
  });

  // The real actions, on a pretend phone.
  group('who is really reached', () {
    Future<void> really(String command, Map<String, String> contacts,
        {Map<String, String> apps = const {'com.whatsapp': 'WhatsApp'},
        List<String> replies = const []}) async {
      phone = FakePhone(apps: apps, contacts: contacts);
      await phone.install();
      usedCall = CallAction();
      usedMaps = MapsAction();
      usedWhatsapp = WhatsAppAction();
      await say(command, replies: replies);
    }

    test('calls the saved number', () async {
      await really('raju ko call karo', {'Raju Sharma': '9000000001'},
          replies: ['']);
      expect(phone.actions, ['call:9000000001']);
      expect(tts.spoken, ['Raju Sharma ko call kar rahi hoon.']);
    });

    for (final (why, said, name, contacts) in [
      ('only Rohan is saved, not Mohan', 'mohan', 'Rohan',
          {'Rohan': '9000000001'}),
      ('the word is only part of a name', 'ram', 'Ramesh',
          {'Ramesh': '9000000001'}),
    ]) {
      test('asks first when $why', () async {
        await really('$said ko call karo', contacts, replies: ['']);
        expect(tts.spoken.first, '$name ko call karun?');
        expect(phone.actions, isEmpty, reason: 'silence is not a yes here');

        await really('$said ko call karo', contacts, replies: ['haan']);
        expect(phone.actions, ['call:9000000001']);
      });
    }

    const rajus = {'Raju Sharma': '9000000001', 'Raju Verma': '9000000002'};
    const whichRaju = 'raju naam ke kai contacts hain. Kisko call karun?';

    for (final answer in ['', noise, 'haan', 'raju ko', 'tv dekho', 'mukesh ko']) {
      test('two people share the name: "$answer" calls nobody', () async {
        await really('raju ko call karo', rajus, replies: [answer]);
        expect(tts.spoken,
            [whichRaju, 'Jawab nahi mila, isliye call nahi kiya.']);
        expect(phone.actions, isEmpty);
      });
    }

    for (final answer in ['nahi', 'cancel', 'nahi raju verma ko']) {
      test('two people share the name: "$answer" cancels', () async {
        await really('raju ko call karo', rajus, replies: [answer]);
        expect(tts.spoken, [whichRaju, _cancelled]);
        expect(phone.actions, isEmpty);
      });
    }

    for (final answer in ['verma', 'raju verma ko call karo', 'Verma ko']) {
      test('"$answer" picks Raju Verma, but still needs a haan', () async {
        await really('raju ko call karo', rajus, replies: [answer, '']);
        expect(tts.spoken[1], 'Raju Verma ko call karun?');
        expect(phone.actions, isEmpty);

        await really('raju ko call karo', rajus, replies: [answer, 'haan']);
        expect(phone.actions, ['call:9000000002']);
      });
    }

    test('the full name wins over a longer one', () async {
      await really('raju ko call karo',
          {'Raju Verma': '9000000001', 'Raju Verma Office': '9000000002'},
          replies: ['raju verma', 'haan']);
      expect(phone.actions, ['call:9000000001']);
    });

    test('one name with two numbers: asks which, never guesses', () async {
      for (final answer in ['', 'haan', 'raju']) {
        await really('raju ko call karo',
            {'Raju': '9000000001', 'raju': '9000000002'}, replies: [answer]);
        expect(phone.actions, isEmpty);
      }
      expect(tts.spoken.first,
          'Raju ke 2 number hain. Kis par call karun?');
    });

    test('a corrected name can fit several people too', () async {
      await really('mummy ko call karo', {'Mummy': '9000000009', ...rajus},
          replies: ['nahi raju ko', '']);
      expect(tts.spoken[1], whichRaju);
      expect(phone.actions, isEmpty);
    });

    test('one number under two names is one choice', () async {
      const same = {'Raju Sharma': '9000000001', 'Raju Shop': '+91 90000 00001'};
      await really('raju ko call karo', same, replies: ['']);
      expect(tts.spoken.first, endsWith(' ko call karun?'));
      expect(phone.actions, isEmpty);
    });

    test('WhatsApp still opens no chat when the name fits two people', () async {
      await really('raju ko whatsapp karo ki main aa raha hoon', rajus);
      expect(phone.actions.where((a) => a.contains('90000')), isEmpty);
    });

    test('the same number saved twice needs no question', () async {
      await really('raju ko call karo',
          {'Raju': '9000000001', 'raju': '+91 90000 00001'}, replies: ['']);
      expect(phone.actions, ['call:9000000001']);
    });

    for (final (why, name, contacts) in [
      ('two names sound alike', 'mohan',
          {'Rohan': '9000000001', 'Sohan': '9000000002'}),
      ('the only contact is someone else', 'sunil', {'Sushil': '9000000001'}),
    ]) {
      test('calls nobody when $why', () async {
        await really('$name ko call karo', contacts);
        expect(phone.actions, isEmpty);
        expect(tts.spoken, contains('$name naam contacts mein nahi mila.'));
      });
    }

    test('WhatsApp opens the right chat with the message', () async {
      await really('raju ko whatsapp karo kal aana', {'Raju': '9000000001'});
      expect(phone.actions,
          ['link:https://wa.me/919000000001?text=kal%20aana']);
    });

    test('WhatsApp opens the right chat with no message', () async {
      await really('raju ko whatsapp karo', {'Raju': '9000000001'});
      expect(phone.actions, ['link:https://wa.me/919000000001']);
    });

    test('directions open in Google Maps when it is installed', () async {
      await really('station jaana hai', {},
          apps: {'com.google.android.apps.maps': 'Maps'});
      expect(phone.actions, [
        'url:com.google.android.apps.maps:'
            'google.navigation:q=station&mode=d',
      ]);
    });

    test('without Google Maps, directions and nearby open the right link',
        () async {
      await really('station jaana hai', {});
      expect(phone.actions.last, 'link:google.navigation:q=station&mode=d');
      await really('petrol pump near me', {});
      expect(phone.actions.last, 'link:geo:0,0?q=petrol%20pump%20near%20me');
    });
  });

  group('other actions', () {
    test('WhatsApp drafts the message', () async {
      await say('papa ko whatsapp karo main aa raha hoon');
      expect(whatsapp.opened, ['draft:papa:main aa raha hoon']);
    });

    test('directions open Maps', () async {
      await say('station jaana hai');
      expect(maps.opened, ['navigate:station']);
    });

    test('says so when Maps does not open', () async {
      maps.succeeds = false;
      await say('station jaana hai');
      expect(tts.spoken.last, 'Maps nahi khul paya.');
    });

    test('nearby opens Maps', () async {
      await say('petrol pump near me');
      expect(maps.opened, ['nearby:petrol pump']);
    });

    test('says so when WhatsApp does not open', () async {
      whatsapp.succeeds = false;
      await say('papa ko whatsapp karo');
      expect(tts.spoken.last, 'WhatsApp nahi khul paya. Install hai kya?');
    });

    for (final (said, link) in [
      ('spotify pe arijit singh dhundho',
          'com.spotify.music:spotify://search/arijit%20singh'),
      ('zepto pe chips dhundho',
          'com.zeptoconsumerapp:https://www.zeptonow.com/search?query=chips'),
    ]) {
      test('"$said" opens the search', () async {
        phone = FakePhone(apps: const {
          'com.spotify.music': 'Spotify',
          'com.zeptoconsumerapp': 'Zepto',
        });
        await phone.install();
        await say(said);
        expect(phone.actions, ['url:$link']);
      });
    }

    test('opens an app', () async {
      await say('youtube kholo');
      expect(phone.actions, ['launch:com.google.android.youtube']);
    });

    test('searches Blinkit over https', () async {
      await say('blinkit pe doodh dhundho');
      expect(phone.actions,
          ['url:com.grofers.customerapp:https://blinkit.com/s/?q=doodh']);
    });

    test('turns the torch on', () async {
      await say('torch chalu karo');
      expect(phone.actions, ['torch:true']);
    });
  });
}
