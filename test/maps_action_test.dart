// Directions must open in Google Maps, not in a list of apps to choose from.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vani/services/actions/maps_action.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const app = MethodChannel('com.vani/app_actions');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  void mapsAnswers(Object? Function() answer) {
    messenger.setMockMethodCallHandler(app, (call) async {
      calls.add(call);
      return answer();
    });
  }

  setUp(calls.clear);
  tearDown(() => messenger.setMockMethodCallHandler(app, null));

  final requests = <String, (Future<bool> Function(MapsAction), String)>{
    'directions': (
      (m) => m.navigate('surat station'),
      'google.navigation:q=surat%20station&mode=d',
    ),
    'nearby places': (
      (m) => m.findNearby('atm'),
      'geo:0,0?q=atm%20near%20me',
    ),
    'search': (
      (m) => m.search('dumas beach'),
      'https://www.google.com/maps/search/?api=1&query=dumas%20beach',
    ),
  };

  requests.forEach((name, request) {
    test('$name open in Google Maps', () async {
      mapsAnswers(() => true);

      expect(await request.$1(MapsAction()), isTrue);

      expect(calls, hasLength(1));
      expect(calls.single.method, 'launchUrlInPackage');
      expect(calls.single.arguments, {
        'url': request.$2,
        'package': 'com.google.android.apps.maps',
      });
    });
  });

  test('without Google Maps, every link is tried and nothing crashes',
      () async {
    mapsAnswers(() => false);
    // No other app can open the links here either, so VANI must say it failed.
    expect(await MapsAction().navigate('surat station'), isFalse);
    expect(calls, hasLength(3));
  });

  test('an error from Android is not a crash', () async {
    mapsAnswers(() => throw PlatformException(code: 'boom'));
    expect(await MapsAction().navigate('surat station'), isFalse);
  });
}
