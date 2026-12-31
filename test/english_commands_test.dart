// Whole commands in English, and Hinglish ones that look a little like them.

import 'package:flutter_test/flutter_test.dart';
import 'package:vani/services/fast_intent_engine.dart';

import 'support/fakes.dart';

void main() {
  testWidgets('English commands', (tester) async {
    await FakePhone(apps: const {'com.whatsapp': 'WhatsApp'}).install();
    const expected = {
      'call mummy': ('phone_dial', 'contact', 'mummy'),
      'turn off the torch': ('torch_toggle', 'on', 'false'),
      'take me to the airport': ('maps_navigate', 'destination', 'airport'),
      'directions to surat station': (
        'maps_navigate', 'destination', 'surat station'),
      'play kishore kumar': ('youtube_search', 'query', 'kishore kumar'),
      'play lata songs on youtube': ('youtube_search', 'query', 'lata songs'),
      'message mummy': ('whatsapp_open', 'contact', 'mummy'),
      'send a message to papa saying i am late': (
        'whatsapp_open', 'message', 'i am late'),
      'order milk from blinkit': ('blinkit_search', 'item', 'milk'),
      'open whatsapp': ('app_launch', 'name', 'WhatsApp'),
      // Hinglish stays as it was.
      'mummy ko message karo': ('whatsapp_open', 'contact', 'mummy'),
      'play karo': null,
      'message padho': null,
    };
    expected.forEach((said, want) {
      final intent = FastIntentEngine.tryMatch(said);
      if (want == null) {
        expect(intent?.actionCode, isNot(anyOf('phone_dial', 'youtube_search')),
            reason: said);
        return;
      }
      expect(intent?.actionCode, want.$1, reason: said);
      expect(intent!.parameters[want.$2], want.$3, reason: said);
    });
  });
}
