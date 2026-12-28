// What VANI does after it understands a command, with nothing done for real.

import 'package:flutter_test/flutter_test.dart';
import 'package:vani/services/actions/action_router.dart';
import 'package:vani/services/actions/call_action.dart';
import 'package:vani/services/actions/maps_action.dart';
import 'package:vani/services/actions/whatsapp_action.dart';
import 'package:vani/services/audio_service.dart';
import 'package:vani/services/fast_intent_engine.dart';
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
};

const _knownProblem = 'Known problem in today\'s app. The call confirmation '
    'rewrite must fix it.';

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

  group('calls today', () {
    test('silence places the call', () async {
      await say('mummy ko call karo', replies: ['']);
      expect(call.dialled, ['mummy']);
      expect(tts.spoken, ['mummy ko call kar raha hoon.']);
    });

    test('"haan" places the call', () async {
      await say('mummy ko call karo', replies: ['haan']);
      expect(call.dialled, ['mummy']);
    });

    test('"nahi mukesh ko" calls Mukesh instead', () async {
      await say('mummy ko call karo', replies: ['nahi mukesh ko', '']);
      expect(call.dialled, ['mukesh']);
    });

    test('a second "nahi" cancels', () async {
      await say('mummy ko call karo', replies: ['nahi mukesh ko', 'nahi']);
      expect(call.dialled, isEmpty);
      expect(tts.spoken.last, 'Theek hai, call cancel kar diya.');
    });

    test('"mukesh ko" calls Mukesh instead', () async {
      await say('mummy ko call karo', replies: ['mukesh ko', '']);
      expect(call.dialled, ['mukesh']);
    });

    test('"mukesh ko", then "nahi", cancels', () async {
      await say('mummy ko call karo', replies: ['mukesh ko', 'nahi']);
      expect(call.dialled, isEmpty);
    });

    test('other talk does not change who is called', () async {
      await say('mummy ko call karo', replies: ['tv dekho', '']);
      expect(call.dialled, ['mummy']);
    });

    test('two "nahi": the last name wins', () async {
      await say('mummy ko call karo', replies: ['nahi doctor nahi mukesh ko', '']);
      expect(call.dialled, ['mukesh']);
    });

    test('"cancel" cancels the second announcement', () async {
      await say('mummy ko call karo', replies: ['nahi mukesh ko', 'cancel']);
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

  // What the app should do. These fail today, so they are skipped.
  group('calls that must not go through', () {
    for (final no in ['nahi', 'nahi rehne do', 'mat karo']) {
      test('"$no" cancels, and nobody is called', () async {
        await say('mummy ko call karo', replies: [no, '']);
        expect(call.dialled, isEmpty);
        expect(tts.spoken.last, 'Theek hai, call cancel kar diya.');
      });
    }

    test('a mic that fails to start does not place the call', () async {
      audio.available = false;
      await say('mummy ko call karo');
      expect(call.dialled, isEmpty);
    });

    test('"mukesh ko call karo" does not call Mummy', () async {
      await say('mummy ko call karo', replies: ['mukesh ko call karo', '']);
      expect(call.dialled, isNot(contains('mummy')));
    });
  }, skip: _knownProblem);

  // The real actions, on a pretend phone.
  group('who is really reached', () {
    Future<void> really(String command, Map<String, String> contacts,
        {Map<String, String> apps = const {'com.whatsapp': 'WhatsApp'}}) async {
      phone = FakePhone(apps: apps, contacts: contacts);
      await phone.install();
      usedCall = CallAction();
      usedMaps = MapsAction();
      usedWhatsapp = WhatsAppAction();
      await say(command, replies: ['']);
    }

    test('calls the saved number', () async {
      await really('raju ko call karo', {'Raju Sharma': '9000000001'});
      expect(phone.actions, ['call:9000000001']);
    });

    for (final (why, name, contacts) in [
      ('two people share the name', 'raju',
          {'Raju Sharma': '9000000001', 'Raju Verma': '9000000002'}),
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
