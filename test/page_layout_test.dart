// The setup and the list of missed commands on a small phone with Android's
// largest text. Anything that does not fit fails the test.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vani/screens/miss_log_screen.dart';
import 'package:vani/screens/onboarding_screen.dart';
import 'package:vani/services/miss_log.dart';
import 'package:vani/services/tts_service.dart';

import 'support/fakes.dart';

void main() {
  Future<void> open(WidgetTester tester, Widget page,
      {FakePhone? phone}) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await (phone ?? FakePhone()).install();
    TtsService.instanceForTest = FakeTts();
    await tester.pumpWidget(MaterialApp(
      home: page,
      routes: {'/home': (_) => const Scaffold(body: Text('home'))},
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('the setup leads to the home screen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await open(tester, const OnboardingScreen());
    expect(find.textContaining('aam taur par Google'), findsOneWidget);
    // The mic is already allowed here, so its step is skipped.
    for (final title in ['Call ki permission', 'Sab ready hai!', 'home']) {
      await tester.tap(find.byKey(const Key('next')));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
    }
  });

  testWidgets('the setup goes on without the mic', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final phone = FakePhone();
    await open(tester, const OnboardingScreen(), phone: phone..allows = false);
    for (final text in [
      'Mic ki permission',
      'Permission nahi mili',
      'Call ki permission',
      'Sab ready hai!',
    ]) {
      await tester.tap(find.byKey(const Key('next')));
      await tester.pumpAndSettle();
      expect(find.textContaining(text), findsOneWidget);
    }
  });

  testWidgets('missed commands are listed, and deleted after a yes',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await MissLog.instance.record('mere liye gaana gao');
    await open(tester, const MissLogScreen());
    expect(find.text('mere liye gaana gao'), findsOneWidget);
    for (final answer in ['Rehne dijiye', 'Hatayein']) {
      await tester.scrollUntilVisible(find.text('Hatayein'), 100);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hatayein'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(answer).last);
      await tester.tap(find.text(answer).last);
      await tester.pumpAndSettle();
      expect(await MissLog.instance.entries(),
          answer == 'Hatayein' ? isEmpty : hasLength(1));
    }
    expect(find.textContaining('Abhi tak koi command'), findsOneWidget);
  });
}
