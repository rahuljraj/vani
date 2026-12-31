// The login page, the Account page, and when VANI asks for a login.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vani/core/words.dart';
import 'package:vani/screens/account_screen.dart';
import 'package:vani/screens/home_screen.dart';
import 'package:vani/screens/login_screen.dart';
import 'package:vani/screens/menu_screen.dart';
import 'package:vani/services/account_service.dart';
import 'package:vani/services/audio_service.dart';
import 'package:vani/services/chat_store.dart';
import 'package:vani/services/contacts_service.dart';
import 'package:vani/services/login_ask.dart';
import 'package:vani/services/people.dart';
import 'package:vani/services/tts_service.dart';

import 'support/fake_server.dart';
import 'support/fakes.dart';

class _Mic extends FakeAudio {
  @override
  Future<bool> startSttListening({
    required void Function(String text) onResult,
    void Function(String text)? onWords,
    void Function()? onAutoStop,
    Duration listenFor = const Duration(seconds: 15),
    Duration pauseFor = const Duration(seconds: 4),
  }) async =>
      true;

  @override
  Future<String> stopSttListening() async => '';
}

void main() {
  late FakeServer server;
  late FakeGoogle google;
  late FakeTts tts;
  late FakePhone phone;
  late AccountService accounts;
  late Directory chatFolder;

  setUp(() => chatFolder = Directory.systemTemp.createTempSync('vani_login'));
  tearDown(() {
    AccountService.instanceForTest = null;
    LoginAsk.instanceForTest = null;
    ChatStore.instanceForTest = null;
    chatFolder.deleteSync(recursive: true);
  });

  Future<void> wait(WidgetTester tester, [int ms = 600]) async {
    for (var i = 0; i < ms; i += 50) {
      // Reading an answer needs a moment of real time.
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Time stands still in these tests unless it is pumped.
  Future<void> run(WidgetTester tester, Future<Outcome> Function() work) async {
    Outcome? outcome;
    unawaited(work().then((o) => outcome = o));
    await wait(tester);
    expect(outcome, Outcome.done);
  }

  Future<void> open(WidgetTester tester, Widget page,
      {bool isLoggedIn = false}) async {
    phone = FakePhone(apps: const {'com.ubercab': 'Uber'});
    await phone.install();
    SharedPreferences.setMockInitialValues({});
    People.instanceForTest = null;
    ChatStore.instanceForTest = ChatStore(folder: chatFolder);
    LoginAsk.instanceForTest = null;
    TtsService.instanceForTest = tts = FakeTts();
    AudioService.instanceForTest = _Mic();
    server = FakeServer();
    google = FakeGoogle();
    AccountService.instanceForTest = accounts = AccountService(
        config: FakeServer.config,
        client: server.client,
        google: google,
        box: FakeBox());
    if (isLoggedIn) await run(tester, accounts.logIn);
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pump();
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    if (what.evaluate().isEmpty) {
      await tester.scrollUntilVisible(what, 100,
          scrollable: find.byType(Scrollable).last);
    }
    await tester.ensureVisible(what);
    await wait(tester, 100);
    await tester.tap(what);
    await wait(tester);
  }

  final googleButton = find.byKey(const Key('google'));
  final login = find.byType(LoginScreen);

  Future<void> command(WidgetTester tester, String text) async {
    if (find.byType(TextField).evaluate().isEmpty) {
      await tap(tester, find.text('Likhiye'));
    }
    await tester.enterText(find.byType(TextField), text);
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await wait(tester, 1500);
    // The box stays open after a command, as on a phone.
  }

  group('VANI asks for a login', () {
    testWidgets('after the first command that worked', (tester) async {
      await open(tester, const HomeScreen());
      expect(login, findsNothing);
      await command(tester, 'mere liye gaana gao'); // Not understood.
      await wait(tester, 2000);
      expect(login, findsNothing);

      await command(tester, 'torch jalao');
      expect(phone.actions, contains('torch:true'));
      await wait(tester, 2000);
      expect(login, findsOneWidget);
      expect(tts.spoken.last, contains('Login kar lein'));
      // What it means for the user stands above the button.
      expect(tester.getTopLeft(find.textContaining('Supabase')).dy,
          lessThan(tester.getTopLeft(googleButton).dy));

      await tap(tester, find.text('Baad mein'));
      expect(login, findsNothing);
      await command(tester, 'torch band karo');
      await wait(tester, 2000);
      expect(login, findsNothing); // Not twice on one day.
      expect(server.requests, isEmpty);
    });

    testWidgets('only when the user is back from another app', (tester) async {
      await open(tester, const HomeScreen());
      await command(tester, 'uber kholo');
      expect(phone.actions, contains('launch:com.ubercab'));
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await wait(tester, 3000);
      expect(login, findsNothing);
      for (final s in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await wait(tester, 2500);
      expect(login, findsOneWidget);
    });

    testWidgets('but not while something else is going on', (tester) async {
      await open(tester, const HomeScreen());
      Future<void> comeBack() async {
        for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
          tester.binding.handleAppLifecycleStateChanged(s);
        }
        await wait(tester, 2500);
      }

      await LoginAsk.instance.commandWorked();
      phone.isInCall = true;
      await comeBack();
      expect(login, findsNothing);
      phone.isInCall = false;

      await tap(tester, find.text('Boliye'));
      await comeBack();
      expect(login, findsNothing); // The mic is on.
      await tap(tester, find.text('Roko'));

      final home = tester.element(find.byType(HomeScreen));
      unawaited(Navigator.push(home,
          MaterialPageRoute<void>(builder: (_) => const Placeholder())));
      await wait(tester);
      await comeBack();
      expect(find.byType(LoginScreen, skipOffstage: false), findsNothing);
      Navigator.pop(home);
      await wait(tester);

      await tap(tester, find.text('Likhiye'));
      await tester.enterText(find.byType(TextField), 'papa ko');
      await comeBack();
      expect(login, findsNothing);
      await tester.enterText(find.byType(TextField), '');

      await comeBack();
      expect(login, findsOneWidget);
    });

    testWidgets('also if Android closed VANI after the command',
        (tester) async {
      await open(tester, const SizedBox());
      await LoginAsk.instance.commandWorked();
      LoginAsk.instanceForTest = null;
      await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
      await wait(tester, 2500);
      expect(login, findsOneWidget);
    });

    testWidgets('and then counts the day', (tester) async {
      await open(tester, const HomeScreen());
      await command(tester, 'torch jalao');
      await wait(tester, 2000);
      await tap(tester, googleButton);
      await wait(tester);
      expect(login, findsNothing);
      expect(server.accounts['asha']!.activeDays, hasLength(1));
    });

    testWidgets('never if the build has no login', (tester) async {
      await open(tester, const HomeScreen());
      AccountService.instanceForTest = AccountService();
      await command(tester, 'torch jalao');
      await wait(tester, 2000);
      expect(login, findsNothing);
    });
  });

  testWidgets('a command counts as a day of use', (tester) async {
    await open(tester, const HomeScreen(), isLoggedIn: true);
    await command(tester, 'torch jalao');
    await wait(tester, 2000);
    expect(login, findsNothing);
    expect(server.accounts['asha']!.activeDays, hasLength(1));
  });

  testWidgets('an account that was deleted elsewhere is explained once',
      (tester) async {
    await open(tester, const HomeScreen(), isLoggedIn: true);
    server.deleting.add('asha');
    await command(tester, 'torch jalao');
    await wait(tester, 3000);
    expect(find.textContaining('hataya ja chuka'), findsOneWidget);
    expect(accounts.account.value, isNull);
    expect(login, findsNothing);
  });

  group('the login page', () {
    testWidgets('an answer that comes while it closes changes nothing',
        (tester) async {
      await open(tester, const AccountScreen());
      await tap(tester, find.text('Login karein'));
      final gate = google.gate = Completer<void>();
      await tap(tester, googleButton);
      await tester.tap(find.text('Baad mein'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(login, findsOneWidget); // Still sliding away.
      gate.complete();
      await wait(tester);
      expect(accounts.account.value, isNull);
      expect(find.byType(AccountScreen), findsOneWidget);
    });

    testWidgets('logs in with one tap, and closes', (tester) async {
      await open(tester, const AccountScreen());
      await tap(tester, find.text('Login karein'));
      expect(tts.spoken, isEmpty); // The user opened it, so nothing to explain.
      await tap(tester, googleButton);
      expect(login, findsNothing);
      expect(find.text('asha@mail.example'), findsOneWidget);
    });

    testWidgets('says what went wrong, and can try again', (tester) async {
      await open(tester, const LoginScreen());
      google.cancels = true;
      await tap(tester, googleButton);
      expect(find.textContaining('Login nahi hua'), findsOneWidget);
      google.cancels = false;
      server.offline = true;
      await tap(tester, googleButton);
      expect(find.textContaining('Internet nahi'), findsOneWidget);
      server.offline = false;
      server.failWith = 500;
      await tap(tester, googleButton);
      expect(find.textContaining('Server mein dikkat'), findsOneWidget);
      expect(accounts.account.value, isNull);
    });

    testWidgets('a second tap does nothing, and "Baad mein" gives up',
        (tester) async {
      await open(tester, const AccountScreen());
      await tap(tester, find.text('Login karein'));
      final gate = google.gate = Completer<void>();
      await tap(tester, googleButton);
      await tap(tester, googleButton);
      expect(google.hashes, hasLength(1));
      await tap(tester, find.text('Baad mein'));
      gate.complete();
      await wait(tester);
      expect(accounts.account.value, isNull);
      expect(server.requests, isEmpty);
    });
  });

  group('the Account page', () {
    testWidgets('is in the menu only if the build has a login', (tester) async {
      await open(tester, MenuScreen(onOpenChat: (_) {}), isLoggedIn: true);
      expect(find.text('asha@mail.example'), findsOneWidget);
      AccountService.instanceForTest = AccountService();
      await tester.pumpWidget(
          MaterialApp(home: MenuScreen(key: UniqueKey(), onOpenChat: (_) {})));
      expect(find.text('Account'), findsNothing);
    });

    testWidgets('nothing is allowed until the user switches it on',
        (tester) async {
      await open(tester, const AccountScreen(), isLoggedIn: true);
      final consent = find.byKey(const Key('failed_text'));
      bool isOn() => tester.widget<SwitchListTile>(consent).value;
      expect(isOn(), isFalse);
      expect(find.byKey(const Key('ai')), findsNothing); // The server has none.
      await tap(tester, consent);
      expect(isOn(), isTrue);
      expect(server.accounts['asha']!.consents['failed_text']!['granted'],
          isTrue);
      server.offline = true;
      await tap(tester, consent);
      expect(isOn(), isTrue); // It shows what the server knows.
      expect(find.textContaining('Internet nahi'), findsOneWidget);
    });

    testWidgets('log out can keep or delete the chats', (tester) async {
      await open(tester, const AccountScreen(), isLoggedIn: true);
      for (final keeps in [true, false]) {
        await ChatStore.instance.load();
        ChatStore.instance.add('torch jalao', isUser: true);
        await People.instance.add(const Contact('Papa', '9000000001'));
        await tap(tester, find.text('Log out'));
        await tap(
            tester,
            find.text(
                keeps ? 'Log out' : 'Sab hatakar log out').last);
        expect(accounts.account.value, isNull);
        expect(find.text('Log out ho gaya.'), findsOneWidget);
        expect(ChatStore.instance.chats, keeps ? isNotEmpty : isEmpty);
        expect(People.instance.list.value, keeps ? isNotEmpty : isEmpty);
        await run(tester, accounts.logIn);
      }
    });

    testWidgets('the account is deleted only after a yes and an answer',
        (tester) async {
      await open(tester, const AccountScreen(), isLoggedIn: true);
      await tap(tester, find.text('Account hatayein'));
      await tap(tester, find.text('Rehne dijiye'));
      expect(server.count('DELETE /me'), 0);

      server.offline = true;
      await tap(tester, find.text('Account hatayein'));
      await tap(tester, find.text('Hatayein'));
      expect(find.textContaining('pakka nahi'), findsOneWidget);
      expect(accounts.account.value, isNotNull);

      server.offline = false;
      await tap(tester, find.text('Account hatayein'));
      await tap(tester, find.text('Hatayein'));
      expect(find.textContaining('hatana shuru'), findsOneWidget);
      expect(server.deleting, {'asha'});
      expect(accounts.account.value, isNull);
    });
  });

  testWidgets('a small phone shows the whole answer to a deletion',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, const AccountScreen(), isLoggedIn: true);
    await tap(tester, find.text('Account hatayein'));
    await tap(tester, find.text('Hatayein'));
    expect(tester.getTopLeft(find.textContaining('hatana shuru')).dy,
        greaterThanOrEqualTo(tester.getTopLeft(find.byType(ListView)).dy));
  });

  for (final language in VaniLanguage.values) {
    testWidgets('fits a small phone with the largest text: ${language.label}',
        (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, const AccountScreen(), isLoggedIn: true);
      server.hasAssistant = true;
      Words.language.value = language;
      await run(tester, accounts.refresh);
      await tester.pumpWidget(MaterialApp(home: AccountScreen(key: UniqueKey())));
      await wait(tester);
      await tester.scrollUntilVisible(find.text('Log out'), 100);
      await tap(tester, find.text('Log out'));
      await tap(tester, find.text(tr('Rehne dijiye', 'Cancel')));
      await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
      await wait(tester);
      google.cancels = true;
      await tap(tester, googleButton);
    });
  }
}
