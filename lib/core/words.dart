// lib/core/words.dart
//
// VANI's language: what she says and shows. The user can speak Hinglish or
// English whichever is chosen.

import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum VaniLanguage {
  hinglish('Hinglish'),
  english('English');

  const VaniLanguage(this.label);
  final String label;
}

class Words {
  static const _key = 'vani_language';

  static final language = ValueNotifier(VaniLanguage.hinglish);

  static bool get isEnglish => language.value == VaniLanguage.english;

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      language.value = VaniLanguage.values.firstWhere(
          (l) => l.name == prefs.getString(_key),
          orElse: () => VaniLanguage.hinglish);
    } catch (e) {
      Logger().w('The language could not be read: ${e.runtimeType}');
    }
  }

  static Future<void> choose(VaniLanguage choice) async {
    language.value = choice;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, choice.name);
    } catch (e) {
      Logger().w('The language could not be saved: ${e.runtimeType}');
    }
  }
}

/// The same line in the language the user chose.
String tr(String hinglish, String english) =>
    Words.isEnglish ? english : hinglish;
