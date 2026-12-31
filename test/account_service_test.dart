import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vani/core/login_config.dart';
import 'package:vani/services/account_service.dart';
import 'package:vani/services/chat_store.dart';
import 'package:vani/services/contacts_service.dart';
import 'package:vani/services/miss_log.dart';
import 'package:vani/services/people.dart';

import 'support/fake_server.dart';

const _login = 'POST /token id_token';
const _refresh = 'POST /token refresh_token';
const _html = '<html>Bad gateway</html>';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeServer server;
  late FakeGoogle google;
  late FakeBox box;
  late AccountService app;
  late DateTime now;
  late Directory folder;
  var version = '1.1.0';

  /// Starts the app, with what is on the phone now.
  AccountService start() => app = AccountService(
      config: FakeServer.config,
      client: server.client,
      google: google,
      box: box,
      now: () => now);

  Future<void> logIn([String person = 'asha']) async {
    google.person = person;
    expect(await app.logIn(), Outcome.done);
    server.requests.clear();
  }

  void pass(Duration time) => now = now.add(time);
  const day = Duration(days: 1);

  /// The phone knows that its token has expired.
  void waitForExpiry() => pass(const Duration(hours: 2));

  void expectLoggedIn([String person = 'asha']) {
    expect(app.account.value?.email, FakeGoogle.emailOf(person));
    expect(box.text, contains(FakeGoogle.emailOf(person)));
  }

  void expectLoggedOut() {
    expect(app.account.value, isNull);
    expect(box.text, isNull);
  }

  Future<void> usePhone() async {
    await ChatStore.instance.load();
    ChatStore.instance.add('torch jalao', isUser: true);
    await MissLog.instance.record('chai banao');
    await People.instance.add(const Contact('Papa', '9000000001'));
  }

  Future<void> expectPhone({required bool isEmpty}) async {
    final left = isEmpty ? 0 : 1;
    expect(ChatStore.instance.chats, hasLength(left));
    expect(folder.listSync(), hasLength(left));
    expect(await MissLog.instance.count(), left);
    await People.instance.load();
    expect(People.instance.list.value, hasLength(left));
  }

  setUp(() {
    now = DateTime.utc(2027, 1, 1, 6);
    version = '1.1.0';
    server = FakeServer(now: () => now);
    google = FakeGoogle();
    box = FakeBox();
    SharedPreferences.setMockInitialValues({});
    folder = Directory.systemTemp.createTempSync('vani_account');
    ChatStore.instanceForTest = ChatStore(folder: folder);
    People.instanceForTest = People();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('com.vani/app_actions'),
            (call) async => call.method == 'appVersion' ? version : null);
    start();
  });
  tearDown(() async {
    await pumpEventQueue();
    ChatStore.instanceForTest = null;
    People.instanceForTest = null;
    folder.deleteSync(recursive: true);
    expect(server.mistakes, isEmpty);
  });

  group('config', () {
    LoginConfig config({
      String api = 'https://api.vani.example',
      String supabase = 'https://login.vani.example',
      String key = 'sb_publishable_test',
      String client = 'made-up.apps.googleusercontent.com',
    }) =>
        LoginConfig(
            apiUrl: api,
            supabaseUrl: supabase,
            supabaseKey: key,
            googleClientId: client);

    test('takes only encrypted servers and a key that is not secret', () {
      expect(FakeServer.config.isComplete, isTrue);
      expect(config(api: 'https://api.vani.example/').isComplete, isTrue);
      for (final address in [
        '',
        'api.vani.example',
        'http://api.vani.example',
        'https://',
        'https://me:pw@api.vani.example',
        'https://api.vani.example/app',
        'https://api.vani.example?a=b',
        'https://api.vani.example#a',
      ]) {
        expect(config(api: address).isComplete, isFalse, reason: address);
        expect(config(supabase: address).isComplete, isFalse, reason: address);
      }
      for (final key in ['', 'sb_secret_test', 'eyJhbGciOi.eyJyb2xl.x']) {
        expect(config(key: key).isComplete, isFalse, reason: key);
      }
      expect(config(client: '').isComplete, isFalse);
    });

    test('a build without it has no login', () async {
      for (final broken in [config(api: ''), config(key: 'sb_secret_test')]) {
        app = AccountService(
            config: broken, client: server.client, google: google, box: box);
        expect(app.isAvailable, isFalse);
        expect(await app.logIn(), Outcome.unavailable);
        expect(await app.refresh(), Outcome.loggedOut);
        await app.markActive();
        await app.logOut();
      }
      expect(google.hashes, isEmpty);
      expect(server.requests, isEmpty);
    });
  });

  group('log in', () {
    test('creates the account and keeps it on the phone', () async {
      server.hasAssistant = true;
      expect(await app.logIn(), Outcome.done);
      expect(server.requests, [_login, 'GET /me']);
      expect(server.accounts.keys, ['asha']);
      final account = app.account.value!;
      expect(account.name, 'Asha Kumar');
      expect(account.allowed, isEmpty);
      expect(account.hasAssistant, isTrue);
      expectLoggedIn();

      expect(await app.logIn(), Outcome.done); // Already logged in.
      expect(server.requests, hasLength(2));
    });

    test('the window is closed, or Google fails', () async {
      google.cancels = true;
      expect(await app.logIn(), Outcome.cancelled);
      google.breaks = true;
      expect(await app.logIn(), Outcome.cancelled);
      expect(server.requests, isEmpty);
      expectLoggedOut();
    });

    test('without internet, or with a broken server', () async {
      server.offline = true;
      expect(await app.logIn(), Outcome.offline);
      server
        ..offline = false
        ..failLoginWith = 500;
      expect(await app.logIn(), Outcome.unavailable);

      // Supabase works, but VANI's server does not.
      server.failLoginWith = null;
      for (final status in [401, 429, 500, 503, 302, 200]) {
        server
          ..failWith = status
          ..failText = _html;
        expect(await app.logIn(), Outcome.unavailable, reason: '$status');
        await pumpEventQueue();
        expect(server.loggedIn, isEmpty);
      }
      expectLoggedOut();
      server.failWith = null;
      await logIn();
    });

    test('an account that is being deleted', () async {
      server.deleting.add('asha');
      expect(await app.logIn(), Outcome.deleted);
      await pumpEventQueue();
      expect(server.loggedIn, isEmpty);
      expectLoggedOut();
    });

    test('Google gets the hash of a new nonce every time', () async {
      for (var i = 0; i < 3; i++) {
        await logIn();
        await app.logOut();
      }
      expect(server.nonces.toSet(), hasLength(3));
      expect(server.nonces.every((n) => n.length >= 43), isTrue);
      expect(google.hashes,
          [for (final n in server.nonces) '${sha256.convert(utf8.encode(n))}']);
    });

    for (final step in ['Google', _login, 'GET /me']) {
      test('is given up during $step', () async {
        final gate = step == 'Google'
            ? google.gate = Completer<void>()
            : server.hold(step);
        final login = app.logIn();
        await pumpEventQueue();
        app.giveUp();
        gate.complete();
        expect(await login, Outcome.cancelled);
        await pumpEventQueue();
        expectLoggedOut();
        expect(server.loggedIn, isEmpty);
        await logIn();
        expectLoggedIn();
      });
    }

    test('is given up while the app still reads the storage', () async {
      final login = app.logIn();
      app.giveUp();
      expect(await login, Outcome.cancelled);
      expect(google.hashes, isEmpty);
      expectLoggedOut();
    });

    test('Google forgets a login that did not finish', () async {
      final fails = <Future<Outcome> Function()>[
        () => (server..offline = true, app.logIn()).$2,
        () => (server..failLoginWith = 500, app.logIn()).$2,
        () => (server..failWith = 500, app.logIn()).$2,
        () async {
          google.gate = Completer<void>();
          final login = app.logIn();
          await pumpEventQueue();
          app.giveUp();
          google.gate!.complete();
          return login;
        },
      ];
      for (final (i, fail) in fails.indexed) {
        expect(await fail(), isNot(Outcome.done));
        expect(google.forgotten, i + 1);
        server
          ..offline = false
          ..failLoginWith = null
          ..failWith = null;
      }
    });

    test('lasts through a restart, also without internet', () async {
      await logIn();
      await app.allow(Consent.ai, isAllowed: true);
      server.offline = true;
      waitForExpiry();
      await start().load();
      expect(app.account.value!.name, 'Asha Kumar');
      expect(app.account.value!.allowed, {Consent.ai});
      expect(await app.refresh(), Outcome.offline);
      expectLoggedIn();
    });
  });

  group('tokens', () {
    Future<List<Outcome>> askAtOnce() => Future.wait([
          app.refresh(),
          app.allow(Consent.ai, isAllowed: true),
          app.refresh(),
        ]);
    final allDone = List.filled(3, Outcome.done);

    test('an expired one is replaced once', () async {
      await logIn();
      waitForExpiry();
      expect(await askAtOnce(), allDone);
      expect(server.count(_refresh), 1);

      // The new one was stored, as the old one works no more.
      waitForExpiry();
      start();
      expect(await app.refresh(), Outcome.done);
    });

    test('a refused one is replaced once', () async {
      await logIn();
      server.expireTokens();
      expect(await askAtOnce(), allDone);
      expect(server.count(_refresh), 1);
    });

    test('a new one that is refused too ends the login', () async {
      await logIn();
      await usePhone();
      server.refuseTokens = true;
      expect(await app.refresh(), Outcome.loggedOut);
      expect(server.requests, ['GET /me', _refresh, 'GET /me']);
      expectLoggedOut();
      await expectPhone(isEmpty: false);
    });

    test('a login that Supabase ended keeps the chats', () async {
      await logIn();
      await usePhone();
      server.endLogins();
      waitForExpiry();
      expect(await app.refresh(), Outcome.loggedOut);
      expectLoggedOut();
      await expectPhone(isEmpty: false);
    });

    test('a server with a problem never logs the user out', () async {
      await logIn();
      for (final isLogin in [false, true]) {
        for (final status in [429, 500, 503, 302, 200]) {
          for (final text in [null, _html]) {
            waitForExpiry();
            expect(await app.refresh(), Outcome.done);
            if (isLogin) waitForExpiry();
            server
              ..failWith = isLogin ? null : status
              ..failLoginWith = isLogin ? status : null
              ..failText = text;
            final reason = '$status $text, Supabase: $isLogin';
            expect(await app.refresh(), Outcome.unavailable, reason: reason);
            expect(await app.allow(Consent.ai, isAllowed: true),
                Outcome.unavailable,
                reason: reason);
            expectLoggedIn();
            server.failWith = server.failLoginWith = null;
          }
        }
      }
      expect(app.account.value!.allowed, isEmpty);
    });
  });

  group('log out', () {
    test('ends the login here and at Supabase', () async {
      await logIn();
      await usePhone();
      await app.logOut();
      expectLoggedOut();
      expect(google.forgotten, 1);
      await pumpEventQueue();
      expect(server.requests, ['POST /logout']);
      expect(server.loggedIn, isEmpty);
      await expectPhone(isEmpty: false);
      await start().load();
      expectLoggedOut();
    });

    test('works straight after a restart', () async {
      await logIn();
      await start().logOut();
      expectLoggedOut();
      await pumpEventQueue();
      expect(server.loggedIn, isEmpty);
    });

    test('works with an expired token, or when Google fails', () async {
      await logIn();
      waitForExpiry();
      google.breaks = true;
      await app.logOut();
      expectLoggedOut();
      await pumpEventQueue();
      expect(server.loggedIn, isEmpty);
    });

    test('lasts even if the storage could not delete the login', () async {
      await logIn();
      server.offline = box.breaks = true;
      await app.logOut();
      server.offline = box.breaks = false;
      expect(box.text, isNotNull);
      await start().load();
      expectLoggedOut();
      await logIn();
      await start().load();
      expectLoggedIn();
    });

    test('works without internet', () async {
      await logIn();
      server.offline = true;
      await app.logOut();
      await pumpEventQueue();
      expectLoggedOut();
    });

    test('a write that is still running does not bring it back', () async {
      await logIn();
      final gate = box.gate = Completer<void>();
      final late = app.allow(Consent.ai, isAllowed: true);
      final later = app.markActive();
      await pumpEventQueue();
      final out = app.logOut();
      gate.complete();
      await Future.wait([late, later, out]);
      await pumpEventQueue();
      expectLoggedOut();
    });
  });

  group('delete account', () {
    test('clears the phone once the server agrees', () async {
      await logIn();
      await usePhone();
      for (final fail in [
        () => server.offline = true,
        () => server.failWith = 500,
      ]) {
        fail();
        expect(await app.deleteAccount(), isNot(Outcome.done));
        expectLoggedIn();
        await expectPhone(isEmpty: false);
        server
          ..offline = false
          ..failWith = null;
      }
      expect(server.accounts, isNotEmpty);

      expect(await app.deleteAccount(), Outcome.done);
      expect(server.accounts, isEmpty);
      expectLoggedOut();
      await expectPhone(isEmpty: true);
    });

    test('works straight after a restart', () async {
      await logIn();
      await usePhone();
      expect(await start().deleteAccount(), Outcome.done);
      expectLoggedOut();
      await expectPhone(isEmpty: true);
    });

    test('takes only the right answer as a yes', () async {
      await logIn();
      await usePhone();
      for (final status in [200, 202]) {
        for (final text in [_html, '{}']) {
          server
            ..failWith = status
            ..failText = text;
          expect(await app.deleteAccount(), Outcome.unavailable);
          expectLoggedIn();
        }
      }
      await expectPhone(isEmpty: false);
    });

    test('on another phone clears this one too', () async {
      await logIn();
      await usePhone();
      server.deleting.add('asha');
      expect(await app.refresh(), Outcome.deleted);
      expectLoggedOut();
      await expectPhone(isEmpty: true);
    });
  });

  group('a second account', () {
    test('sees nothing of the first', () async {
      await logIn();
      await app.allow(Consent.ai, isAllowed: true);
      server.offline = true;
      await app.markActive();
      expect(box.text, contains('2027-01-01'));
      await app.logOut();
      server.offline = false;

      pass(day);
      await logIn('binod');
      expectLoggedIn('binod');
      expect(app.account.value!.name, 'Binod Kumar');
      expect(app.account.value!.allowed, isEmpty);
      for (final old in ['asha', 'Asha', '2027-01-01', '"ai"']) {
        expect(box.text, isNot(contains(old)));
      }
      await app.markActive();
      expect(server.accounts['binod']!.activeDays.keys, ['2027-01-02']);
      expect(server.accounts['asha']!.activeDays, isEmpty);
    });

    final requests = <String, Future<Object?> Function()>{
      'GET /me': () => app.refresh(),
      'PUT /me/consents': () => app.allow(Consent.ai, isAllowed: true),
      'POST /me/active': () => app.markActive(),
      _refresh: () => app.refresh(),
    };
    for (final MapEntry(key: name, value: ask) in requests.entries) {
      test('is not changed by a late answer to $name', () async {
        for (final status in [null, 401, 410, 500]) {
          await logIn();
          await usePhone();
          if (name == _refresh) {
            waitForExpiry();
            server.failLoginWith = status;
          } else {
            server.failWith = status;
          }
          final gate = server.hold(name);
          final late = ask();
          await pumpEventQueue();
          expect(server.requests.last, name);
          server.failWith = server.failLoginWith = null;
          await app.logOut();
          await logIn('binod');
          final before = box.text;
          gate.complete();
          await late;
          await pumpEventQueue();
          expectLoggedIn('binod');
          expect(box.text, before);
          expect(ChatStore.instance.chats, isNotEmpty);
          expect(await app.refresh(), Outcome.done);
          // Tokens that came too late were handed back.
          if (status == null) expect(server.loggedIn, ['binod']);
          await app.logOut();
          await pumpEventQueue();
          server.deleting.clear();
          server.endLogins();
        }
      });
    }
  });

  group('a review found that', () {
    test('a 410 or 401 from something else changes nothing', () async {
      await logIn();
      await usePhone();
      for (final status in [410, 401]) {
        server
          ..failWith = status
          ..failText = '<html>Hotel Wi-Fi</html>';
        expect(await app.refresh(), Outcome.unavailable);
        expect(await app.markActive(), isFalse);
        expect(await app.deleteAccount(), Outcome.unavailable);
      }
      expectLoggedIn();
      await expectPhone(isEmpty: false);
    });

    test('a log out waits for a running deletion', () async {
      await logIn();
      await usePhone();
      final gate = server.hold('DELETE /me');
      final deletion = app.deleteAccount();
      await pumpEventQueue();
      final leaving = app.logOut();
      await pumpEventQueue();
      expectLoggedIn();
      gate.complete();
      expect(await deletion, Outcome.done);
      await leaving;
      expectLoggedOut();
      await expectPhone(isEmpty: true);
    });

    test('a lost answer to a deletion still clears the phone later', () async {
      await logIn();
      await usePhone();
      server.offline = true;
      expect(await app.deleteAccount(), Outcome.offline);
      server.offline = false;
      await expectPhone(isEmpty: false);

      // The server had heard it. Supabase has forgotten the user since then.
      start();
      waitForExpiry();
      server.endLogins();
      expect(await app.deleteAccount(), Outcome.loggedOut);
      expectLoggedOut();
      await expectPhone(isEmpty: true);
    });

    test('a login that ended before a deletion keeps the chats', () async {
      await logIn();
      await usePhone();
      waitForExpiry();
      server.endLogins();
      expect(await app.deleteAccount(), Outcome.loggedOut);
      await expectPhone(isEmpty: false);
    });

    test('a login is not used for other servers', () async {
      await logIn();
      app = AccountService(
          config: const LoginConfig(
              apiUrl: 'https://other.vani.example',
              supabaseUrl: 'https://login.vani.example',
              supabaseKey: 'sb_publishable_test',
              googleClientId: 'made-up.apps.googleusercontent.com'),
          client: server.client,
          google: google,
          box: box,
          now: () => now);
      await app.load();
      expectLoggedOut();
      expect(server.requests, isEmpty);
    });
  });

  group('storage', () {
    test('that fails leaves the app working', () async {
      box.breaks = true;
      await app.load();
      expect(app.account.value, isNull);
      expect(await app.logIn(), Outcome.done);
      expect(await app.refresh(), Outcome.done);
      await app.markActive();
      await app.logOut();
      expect(app.account.value, isNull);
    });

    test('that can not be read once keeps the login', () async {
      await logIn();
      box.breaks = true;
      await start().load();
      expect(app.account.value, isNull);
      box.breaks = false;
      await start().load();
      expectLoggedIn();
    });

    test('that is damaged is emptied', () async {
      for (final text in [
        'Data has been reset',
        '',
        '{"access": "a"',
        '[]',
        '{"access": 1}',
      ]) {
        box.text = text;
        await start().load();
        expectLoggedOut();
        await logIn();
        await app.logOut();
      }
    });
  });

  group('active days', () {
    Map<String, String> days() => server.accounts['asha']!.activeDays;

    test('are sent once a day, also after a restart', () async {
      await app.markActive(); // Nobody is logged in.
      await logIn();
      await Future.wait([app.markActive(), app.markActive()]);
      await start().markActive();
      expect(server.requests, ['POST /me/active']);
      pass(day);
      await app.markActive();
      expect(days(), {'2027-01-01': '1.1.0', '2027-01-02': '1.1.0'});
    });

    test('are sent later if there was no internet', () async {
      await logIn();
      server.offline = true;
      for (var i = 0; i < 10; i++) {
        await start().markActive(); // From 1 to 10 January.
        pass(day);
      }
      server.offline = false;
      version = '1.2.0+3';
      await app.markActive();
      // The server takes the 7 days before 11 January.
      expect(days(), {
        for (var i = 4; i <= 11; i++)
          '2027-01-${'$i'.padLeft(2, '0')}': '1.2.0+3',
      });
      server.requests.clear();
      await app.markActive();
      expect(server.requests, isEmpty);
    });

    test('a clock a little ahead does not lose the day', () async {
      now = DateTime.utc(2027, 1, 1, 18, 31); // 00:01 on 2 January in India.
      server.now = () => now.subtract(const Duration(minutes: 5));
      await logIn();
      await app.markActive();
      expect(days(), isEmpty);
      pass(const Duration(hours: 6));
      await app.markActive();
      expect(days().keys, ['2027-01-02']);
    });

    test('with a wrong date are not sent again and again', () async {
      await logIn();
      final real = now;
      server.now = () => real;
      pass(day * 30);
      await app.markActive();
      await app.markActive();
      expect(server.count('POST /me/active'), 1);
      expect(days(), isEmpty);
      now = real;
      await app.markActive();
      await app.markActive();
      expect(days().keys, ['2027-01-01']);
      expect(server.count('POST /me/active'), 2);
    });

    test('are kept until the server really has them', () async {
      await logIn();
      server
        ..failWith = 200
        ..failText = _html;
      await app.markActive();
      server.failWith = null;
      await app.markActive();
      expect(days().keys, ['2027-01-01']);
    });

    test('of a second account do not wait for the first', () async {
      await logIn();
      final gate = server.hold('POST /me/active');
      final late = app.markActive();
      await pumpEventQueue();
      await app.logOut();
      await logIn('binod');
      await app.markActive();
      expect(server.accounts['binod']!.activeDays.keys, ['2027-01-01']);
      gate.complete();
      await late;
    });

    test('start at midnight in India', () async {
      now = DateTime.utc(2027, 1, 31, 18, 29, 59);
      expect(AccountService.indianDay(now), '2027-01-31');
      expect(AccountService.indianDay(now.toLocal()), '2027-01-31');
      await logIn();
      await app.markActive();
      pass(const Duration(seconds: 1));
      await app.markActive();
      expect(days().keys, ['2027-01-31', '2027-02-01']);
    });
  });

  test('a yes or no is saved only if the server took it', () async {
    await logIn();
    Object? saved(Consent c) => server.accounts['asha']!.consents[c.kind];
    for (final consent in Consent.values) {
      for (final isAllowed in [true, false]) {
        expect(await app.allow(consent, isAllowed: isAllowed), Outcome.done);
        expect(app.account.value!.allowed, isAllowed ? {consent} : isEmpty);
        expect(
            saved(consent),
            allOf(containsPair('granted', isAllowed),
                containsPair('wording_version', AccountService.wordingVersion)));
      }
    }
    final before = box.text;
    server.offline = true;
    expect(await app.allow(Consent.ai, isAllowed: true), Outcome.offline);
    expect(app.account.value!.allowed, isEmpty);
    expect(box.text, before);
  });

  test('an older answer does not undo a yes or no', () async {
    await logIn();
    for (final isAllowed in [true, false]) {
      final gate = server.hold('GET /me');
      final late = app.refresh();
      await pumpEventQueue();
      await app.allow(Consent.ai, isAllowed: isAllowed);
      gate.complete();
      expect(await late, Outcome.done);
      expect(app.account.value!.allowed, isAllowed ? {Consent.ai} : isEmpty);
    }
  });

  test('nothing private is printed', () async {
    final printed = StringBuffer();
    await runZoned(() async {
      start();
      await logIn();
      final stored = box.text!;
      waitForExpiry();
      await app.allow(Consent.ai, isAllowed: true);
      await app.markActive();
      for (final status in [500, 401]) {
        server.failWith = status;
        await app.refresh();
      }
      server.failWith = null;
      box
        ..text = stored.substring(0, stored.length - 9)
        ..breaks = true;
      google.breaks = true;
      await start().load(); // Can't be read.
      box.breaks = false;
      await start().load(); // Damaged.
      await app.logIn();
      google.breaks = false;
      server.failLoginWith = 500;
      await app.logIn();
      server.failLoginWith = null;
      await logIn();
      box.breaks = true;
      google.breaks = true;
      await app.logOut();
      await pumpEventQueue();
    },
        zoneSpecification: ZoneSpecification(
            print: (_, __, ___, line) => printed.writeln(line)));

    final text = '$printed';
    for (final line in [
      'could not be read',
      'could not be saved',
      'Google login failed',
      'Supabase refused',
      'Google log out failed',
    ]) {
      expect(text, contains(line));
    }
    expect(server.secrets.length, greaterThan(6));
    for (final secret in [...server.secrets, ...google.hashes, 'Kumar']) {
      expect(text, isNot(contains(secret)));
    }
  });
}
