// Fakes for tests. Nothing here dials, sends, opens or listens for real.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vani/services/actions/call_action.dart';
import 'package:vani/services/actions/maps_action.dart';
import 'package:vani/services/actions/whatsapp_action.dart';
import 'package:vani/services/app_registry.dart';
import 'package:vani/services/audio_service.dart';
import 'package:vani/services/confirmation_service.dart';
import 'package:vani/services/contacts_service.dart';
import 'package:vani/services/tts_service.dart';

/// Things the app did that no test planned for. The app catches errors, so
/// throwing here would go unnoticed; [FakePhone.install] checks this list
/// after each test instead.
final _unexpected = <String>[];

/// Remembers what VANI said instead of speaking it.
class FakeTts implements TtsService {
  final spoken = <String>[];

  @override
  bool get isSpeaking => false;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> speak(String text) async => spoken.add(text);
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

/// Answers each listen with the next line of [replies]. '' means the user
/// stayed silent. With [available] false, the mic never starts.
class FakeAudio implements AudioService {
  FakeAudio([List<String> replies = const []]) : replies = [...replies];

  final List<String> replies;
  bool available = true;
  int listens = 0;

  @override
  Future<bool> startSttListening({
    required void Function(String text) onResult,
    void Function()? onAutoStop,
    Duration listenFor = const Duration(seconds: 15),
    Duration pauseFor = const Duration(seconds: 4),
  }) async {
    listens++;
    if (!available) return false;
    if (replies.isEmpty) {
      _unexpected.add('listened more times than the test expected');
      return false;
    }
    final reply = replies.removeAt(0);
    scheduleMicrotask(() => reply.isEmpty ? onAutoStop?.call() : onResult(reply));
    return true;
  }

  @override
  Future<String> stopSttListening() async => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Records who would have been called.
class FakeCall extends CallAction {
  final dialled = <String>[];
  bool succeeds = true;

  @override
  Future<bool> dial(String contactOrNumber) async {
    dialled.add(contactOrNumber);
    return succeeds;
  }
}

class FakeMaps extends MapsAction {
  final opened = <String>[];
  bool succeeds = true;

  Future<bool> _record(String what) async {
    opened.add(what);
    return succeeds;
  }

  @override
  Future<bool> navigate(String destination) => _record('navigate:$destination');
  @override
  Future<bool> findNearby(String placeType) => _record('nearby:$placeType');
  @override
  Future<bool> search(String query) => _record('search:$query');
}

class FakeWhatsApp extends WhatsAppAction {
  final opened = <String>[];
  bool succeeds = true;

  @override
  Future<bool> open(String contactName) async {
    opened.add('open:$contactName');
    return succeeds;
  }

  @override
  Future<bool> sendMessage(String contact, String message) async {
    opened.add('draft:$contact:$message');
    return succeeds;
  }
}

/// Stands in for the Android side of the app: installed apps, contacts,
/// permissions, torch and launching. Uses made-up people and numbers.
class FakePhone {
  FakePhone({this.apps = const {}, this.contacts = const {}});

  /// Package name to display name.
  final Map<String, String> apps;

  /// Contact name to number.
  final Map<String, String> contacts;

  /// Every action the app asked Android to do.
  final actions = <String>[];

  static const _app = MethodChannel('com.vani/app_actions');
  static const _links = MethodChannel('plugins.flutter.io/url_launcher');
  static const _permissions =
      MethodChannel('flutter.baseflow.com/permissions/methods');

  Future<void> install() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_app, _handle);
    // 1 means granted.
    messenger.setMockMethodCallHandler(_permissions, (call) async {
      if (call.method == 'requestPermissions') {
        return {for (final p in call.arguments as List) p as int: 1};
      }
      return 1;
    });
    messenger.setMockMethodCallHandler(_links, (call) async {
      if (call.method == 'launch') actions.add('link:${call.arguments['url']}');
      return true;
    });
    AppRegistry.instanceForTest = null;
    ContactsService.instanceForTest = null;
    ConfirmationService.instanceForTest = null;
    await AppRegistry.instance.loadInstalledApps();

    _unexpected.clear();
    addTearDown(() {
      messenger.setMockMethodCallHandler(_app, null);
      messenger.setMockMethodCallHandler(_links, null);
      messenger.setMockMethodCallHandler(_permissions, null);
      AppRegistry.instanceForTest = null;
      ContactsService.instanceForTest = null;
      ConfirmationService.instanceForTest = null;
      TtsService.instanceForTest = null;
      AudioService.instanceForTest = null;
      expect(_unexpected, isEmpty);
    });
  }

  Future<Object?> _handle(MethodCall call) async {
    final args = call.arguments is Map ? call.arguments as Map : const {};
    switch (call.method) {
      case 'getInstalledApps':
        return [
          for (final a in apps.entries)
            {'packageName': a.key, 'displayName': a.value, 'hasLaunchIntent': true},
        ];
      case 'getContacts':
        return [
          for (final c in contacts.entries) {'name': c.key, 'number': c.value},
        ];
      case 'placeCall':
        actions.add('call:${args['number']}');
        return true;
      case 'launchApp':
        actions.add('launch:${args['packageName']}');
        return apps.containsKey(args['packageName']);
      case 'launchUrlInPackage':
        actions.add('url:${args['package']}:${args['url']}');
        return apps.containsKey(args['package']);
      case 'consumeAutoListen':
        return false;
      case 'setTorch':
        actions.add('torch:${args['on']}');
        return true;
      default:
        _unexpected.add('call to Android: ${call.method}');
        return null;
    }
  }
}
