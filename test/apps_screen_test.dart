import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vani/core/constants.dart';
import 'package:vani/core/words.dart';
import 'package:vani/screens/apps_screen.dart';
import 'package:vani/services/fast_intent_engine.dart';

import 'support/fakes.dart';

void main() {
  testWidgets('separates the apps on this phone from the others',
      (tester) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await FakePhone(apps: const {VaniPackages.whatsapp: 'WhatsApp'}).install();
    await tester.pumpWidget(const MaterialApp(home: AppsScreen()));
    await tester.pumpAndSettle();
    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(y('WhatsApp'), lessThan(y('Phone mein nahi hain')));
    expect(y('Blinkit'), greaterThan(y('Phone mein nahi hain')));
  });

  for (final language in VaniLanguage.values) {
    testWidgets('VANI knows every example in ${language.label}',
        (tester) async {
      await FakePhone(apps: {for (final a in vaniApps) a.package: a.name})
          .install();
      Words.language.value = language;
      for (final app in vaniApps) {
        final intent = FastIntentEngine.tryMatch(app.say);
        expect(intent, isNotNull, reason: app.say);
        expect(intent!.actionCode, isNot(anyOf('none', 'disambiguate')),
            reason: app.say);
        for (final word in ['doodh', 'milk', 'biryani', 'charger', 'bhajan']) {
          if (!app.say.toLowerCase().contains(word)) continue;
          expect(
              intent.parameters['item'] ?? intent.parameters['query'], word);
        }
      }
    });
  }
}
