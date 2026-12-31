import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vani/core/login_config.dart';
import 'package:vani/services/account_service.dart';
import 'package:vani/services/login_ask.dart';

import 'support/fake_server.dart';

const _ride = 'com.rapido.passenger';

void main() {
  late DateTime now;
  late LoginAsk ask;

  AccountService useAccounts([LoginConfig config = FakeServer.config]) =>
      AccountService.instanceForTest = AccountService(
          config: config,
          client: FakeServer().client,
          google: FakeGoogle(),
          box: FakeBox());

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = DateTime.utc(2027, 1, 1, 6);
    ask = LoginAsk(now: () => now);
    useAccounts();
  });
  tearDown(() => AccountService.instanceForTest = null);

  test('asks only after a command that worked', () async {
    expect(await ask.isDue(), isFalse);
    await ask.commandWorked();
    expect(await ask.isDue(), isTrue);
  });

  test('asks once a day, by the date in India', () async {
    await ask.commandWorked();
    await ask.rest();
    await ask.commandWorked(package: 'com.whatsapp');
    expect(await ask.isDue(), isFalse);

    // The app was restarted.
    ask = LoginAsk(now: () => now);
    await ask.commandWorked();
    expect(await ask.isDue(), isFalse);

    now = DateTime.utc(2027, 1, 1, 18, 29);
    expect(await ask.isDue(), isFalse);
    now = DateTime.utc(2027, 1, 1, 18, 30);
    expect(await ask.isDue(), isTrue);
    await ask.rest();
    expect(await ask.isDue(), isFalse);
  });

  test('asks once more after the first ride app', () async {
    await ask.commandWorked();
    await ask.rest();
    await ask.commandWorked(package: _ride);
    await ask.commandWorked(); // Another command before VANI could ask.
    expect(await ask.isDue(), isTrue);
    await ask.rest();

    await ask.commandWorked(package: _ride);
    expect(await ask.isDue(), isFalse);
    ask = LoginAsk(now: () => now);
    await ask.commandWorked(package: 'com.ubercab');
    expect(await ask.isDue(), isFalse);
    now = now.add(const Duration(days: 1));
    expect(await ask.isDue(), isTrue);
  });

  test('remembers a command when Android closes VANI', () async {
    await ask.commandWorked();
    await ask.rest();
    await ask.commandWorked(package: _ride);
    ask = LoginAsk(now: () => now);
    expect(await ask.isDue(), isTrue);
    await ask.rest();
    expect(await LoginAsk(now: () => now).isDue(), isFalse);
  });

  test('does not ask on the day of a log out', () async {
    await AccountService.instance.logIn();
    await ask.commandWorked();
    await AccountService.instance.logOut();
    await ask.rest();
    await ask.commandWorked();
    expect(await ask.isDue(), isFalse);
  });

  test('does not ask a user who is logged in', () async {
    await ask.commandWorked(package: _ride);
    expect(await AccountService.instance.logIn(), Outcome.done);
    expect(await ask.isDue(), isFalse);
  });

  test('does not ask in a build without a login', () async {
    useAccounts(const LoginConfig(
        apiUrl: '', supabaseUrl: '', supabaseKey: '', googleClientId: ''));
    await ask.commandWorked(package: _ride);
    expect(await ask.isDue(), isFalse);
  });
}
