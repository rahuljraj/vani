// lib/services/people.dart
//
// The people the user put on the home screen. Kept on this phone only.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'contacts_service.dart';

class People {
  static People? _instance;
  static People get instance => _instance ??= People();

  @visibleForTesting
  static set instanceForTest(People? value) => _instance = value;

  static const _key = 'vani_people';

  /// Two rows on the home screen, with room for the add button.
  static const most = 7;

  final list = ValueNotifier<List<Contact>>(const []);

  bool get isFull => list.value.length >= most;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = jsonDecode(prefs.getString(_key) ?? '[]') as List;
      list.value = [
        for (final p in saved.take(most))
          Contact((p as List)[0] as String, p[1] as String),
      ];
    } catch (e) {
      Logger().w('People could not be read: ${e.runtimeType}');
    }
  }

  bool has(Contact contact) => list.value
      .any((c) => ContactsService.sameNumber(c.number, contact.number));

  Future<void> add(Contact contact) async {
    if (isFull || has(contact)) return;
    await _save([...list.value, contact]);
  }

  Future<void> remove(Contact contact) => _save([
        for (final c in list.value)
          if (!ContactsService.sameNumber(c.number, contact.number)) c,
      ]);

  Future<void> clear() => _save(const []);

  Future<void> _save(List<Contact> people) async {
    list.value = people;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _key, jsonEncode([for (final c in people) [c.name, c.number]]));
    } catch (e) {
      Logger().w('People could not be saved: ${e.runtimeType}');
    }
  }
}
