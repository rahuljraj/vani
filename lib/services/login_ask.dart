// lib/services/login_ask.dart
//
// When VANI may ask the user to log in: after a command that worked, never
// before one. Then once a day at most, and once more after VANI has opened a
// ride app for the first time.

import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';
import 'account_service.dart';

class LoginAsk {
  LoginAsk({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static LoginAsk? _instance;
  static LoginAsk get instance => _instance ??= LoginAsk();

  @visibleForTesting
  static set instanceForTest(LoginAsk? value) => _instance = value;

  static const _workedKey = 'vani_login_worked';
  static const _openedKey = 'vani_login_opened_ride';
  static const _dayKey = 'vani_login_asked';
  static const _rideKey = 'vani_login_asked_ride';

  final DateTime Function() _now;

  /// [package] is the app the command opened, if any. This is saved, because
  /// Android may close VANI while the user is in that app.
  Future<void> commandWorked({String? package}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_workedKey, true);
      if (VaniPackages.rides.contains(package)) {
        await prefs.setBool(_openedKey, true);
      }
    } catch (e) {
      Logger().w('A command could not be noted: ${e.runtimeType}');
    }
  }

  /// Whether to ask now.
  Future<bool> isDue() async {
    final accounts = AccountService.instance;
    if (!accounts.isAvailable) return false;
    await accounts.load();
    if (accounts.account.value != null) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_workedKey) != true) return false;
      if (prefs.getBool(_openedKey) == true &&
          prefs.getBool(_rideKey) != true) {
        return true;
      }
      return prefs.getString(_dayKey) != AccountService.indianDay(_now());
    } catch (e) {
      Logger().w('The login question could not be checked: ${e.runtimeType}');
      return false;
    }
  }

  /// Asked, or the user has just logged out: not again today.
  Future<void> rest() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_dayKey, AccountService.indianDay(_now()));
      if (prefs.getBool(_openedKey) == true)
        await prefs.setBool(_rideKey, true);
      await prefs.remove(_workedKey);
      await prefs.remove(_openedKey);
    } catch (e) {
      Logger().w('The login question could not be saved: ${e.runtimeType}');
    }
  }
}
