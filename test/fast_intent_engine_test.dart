// Locks in the commands that work today, so later changes can't break them
// silently. Each row: what the user says → the action, and its details.

import 'package:flutter_test/flutter_test.dart';
import 'package:vani/services/fast_intent_engine.dart';

import 'support/fakes.dart';

const _apps = {
  'com.google.android.youtube': 'YouTube',
  'com.whatsapp': 'WhatsApp',
  'in.swiggy.android': 'Swiggy',
  'com.grofers.customerapp': 'Blinkit',
  'com.openai.chatgpt': 'ChatGPT',
  'com.android.camera': 'Camera',
  'com.phonepe.app': 'PhonePe',
  'com.spotify.music': 'Spotify',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FakePhone(apps: _apps).install());

  void expectCommand(String said, String action, Map<String, String> details) {
    test('"$said"', () {
      final intent = FastIntentEngine.tryMatch(said);
      expect(intent, isNotNull, reason: 'VANI did not understand it');
      expect(intent!.actionCode, action);
      for (final d in details.entries) {
        expect(intent.parameters[d.key], d.value, reason: d.key);
      }
    });
  }

  group('call', () {
    expectCommand('Mummy ko call karo', 'phone_dial', {'contact': 'mummy'});
    expectCommand('call mukesh', 'phone_dial', {'contact': 'mukesh'});
    expectCommand('raju bhai ko call kar do', 'phone_dial', {'contact': 'raju bhai'});
    expectCommand('abhi mummy ko call karo', 'phone_dial', {'contact': 'mummy'});
    expectCommand('dial mukesh', 'phone_dial', {'contact': 'mukesh'});
    expectCommand('call karo', 'phone_dial', {'contact': ''});
  });

  group('WhatsApp', () {
    expectCommand('papa ko whatsapp karo ki main aa raha hoon', 'whatsapp_open',
        {'contact': 'papa', 'message': 'ki main aa raha hoon'});
    expectCommand('raju ko whatsapp karo doodh lao', 'whatsapp_open',
        {'contact': 'raju', 'message': 'doodh lao'});
    expectCommand('mummy ko whatsapp karo', 'whatsapp_open', {'contact': 'mummy'});
    expectCommand('raju ko whats app bhejo kal milte hain', 'whatsapp_open',
        {'contact': 'raju', 'message': 'kal milte hain'});
  });

  group('directions', () {
    expectCommand('station jaana hai', 'maps_navigate', {'destination': 'station'});
    expectCommand('navigate to airport', 'maps_navigate', {'destination': 'airport'});
    expectCommand('paas mein petrol pump', 'maps_nearby', {'place_type': 'petrol pump'});
    expectCommand('petrol pump near me', 'maps_nearby', {'place_type': 'petrol pump'});
  });

  group('open an app', () {
    expectCommand('youtube kholo', 'app_launch', {'package': 'com.google.android.youtube'});
    expectCommand('chat gpt kholo', 'app_launch', {'package': 'com.openai.chatgpt'});
    expectCommand('camera chalu karo', 'app_launch', {'package': 'com.android.camera'});
    expectCommand('phonepe open karo', 'app_launch', {'package': 'com.phonepe.app'});
    expectCommand('spotify khol do', 'app_launch', {'package': 'com.spotify.music'});
    expectCommand('open spotify', 'app_launch', {'package': 'com.spotify.music'});
    expectCommand('whatsapp application kholo', 'app_launch', {'package': 'com.whatsapp'});
  });

  test('"youtube kholo" opens YouTube, not YouTube Music', () async {
    await FakePhone(apps: const {
      'com.google.android.apps.youtube.music': 'YouTube Music',
      'com.google.android.youtube': 'YouTube',
    }).install();
    expect(FastIntentEngine.tryMatch('youtube kholo')!.parameters['package'],
        'com.google.android.youtube');
  });

  group('food and grocery search', () {
    expectCommand('blinkit pe doodh dhundho', 'blinkit_search', {'item': 'doodh'});
    expectCommand('blink it pe 2 kg atta mangao', 'blinkit_search',
        {'item': 'atta', 'quantity': '2 kg'});
    expectCommand('swiggy pe biryani order karo', 'swiggy_search', {'item': 'biryani'});
    expectCommand('doodh mangao', 'blinkit_search', {'item': 'doodh'});
    expectCommand('biryani mangwa do', 'swiggy_search', {'item': 'biryani'});
  });

  group('torch', () {
    expectCommand('torch chalu karo', 'torch_toggle', {'on': 'true'});
    expectCommand('light off karo', 'torch_toggle', {'on': 'false'});
    expectCommand('batti jalao', 'torch_toggle', {'on': 'true'});
    expectCommand('torch band karo', 'torch_toggle', {'on': 'false'});
  });

  test('"light music chalu karo" leaves the torch alone', () {
    expect(FastIntentEngine.tryMatch('light music chalu karo')?.actionCode,
        isNot('torch_toggle'));
  });

  group('search inside an app', () {
    expectCommand('youtube pe bhajan chalao', 'youtube_search',
        {'query': 'bhajan chalao'});
    expectCommand('spotify pe gana dhundho', 'app_search_deeplink',
        {'package': 'com.spotify.music', 'query': 'gana'});
    expectCommand('spotify pe arijit singh dhundho', 'app_search_deeplink',
        {'package': 'com.spotify.music', 'query': 'arijit singh'});
  });

  // Words like "phone", "message" and "rasta" hint at one app (Amazon,
  // WhatsApp, Maps). That app's name must not end up in what the user asked
  // for: "papa ko phone lagao" once looked for a contact called "amazon papa".
  group('app name is not added to the contact or place', () {
    expectCommand('mummy ji ko phone', 'phone_dial', {'contact': 'mummy ji'});
    expectCommand('papa ko phone lagao', 'phone_dial', {'contact': 'papa'});
    expectCommand('mummy ko message karo', 'whatsapp_open', {'contact': 'mummy'});
    expectCommand('surat station ka rasta dikhao', 'maps_navigate',
        {'destination': 'surat station'});
    expectCommand('surat railway station navigate karo', 'maps_navigate',
        {'destination': 'surat railway station'});
    expectCommand('papa ko message kar do main aa raha hoon', 'whatsapp_open',
        {'contact': 'papa', 'message': 'main aa raha hoon'});
    expectCommand('phone karo', 'phone_dial', {'contact': ''});
    expectCommand('gana sunao', 'youtube_search', {'query': 'gana'});
  });

  group('not understood', () {
    for (final said in ['', '   ', 'mausam kaisa hai', 'bhook lagi hai', 'photos kholo']) {
      test('"$said"', () => expect(FastIntentEngine.tryMatch(said), isNull));
    }
  });
}
