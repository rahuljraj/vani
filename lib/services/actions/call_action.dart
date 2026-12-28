// lib/services/actions/call_action.dart

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:logger/logger.dart';

class CallAction {
  final _log = Logger();

  static const _channel = MethodChannel('com.vani/app_actions');

  /// Calls [number], which is already settled. [stillWanted] is asked again at
  /// the last moment, so a late Cancel wins.
  Future<bool> dialNumber(String number,
      {required bool Function() stillWanted}) async {
    final clean = number.replaceAll(RegExp(r'\s'), '');
    if (clean.isEmpty) return false;
    return _place(clean, stillWanted);
  }

  /// Try native ACTION_CALL; fall back to dialer pre-fill on any failure. A
  /// denied CALL_PHONE permission must never produce a dead command.
  Future<bool> _place(String number, bool Function() stillWanted) async {
    try {
      if (await Permission.phone.isGranted) {
        if (!stillWanted()) return false;
        final ok = await _channel.invokeMethod<bool>(
          'placeCall',
          {'number': number},
        );
        if (ok == true) {
          _log.d('Call: placed directly');
          return true;
        }
        _log.w('Call: native placeCall failed → dialer fallback');
      } else {
        _log.d('Call: CALL_PHONE not granted → dialer fallback');
      }
    } catch (e) {
      _log.w('Call: placeCall threw ($e) → dialer fallback');
    }
    return _openDialer(number, stillWanted);
  }

  Future<bool> _openDialer(String number, bool Function() stillWanted) async {
    final uri = Uri.parse('tel:$number');
    if (await canLaunchUrl(uri) && stillWanted()) {
      await launchUrl(uri);
      return true;
    }
    return false;
  }
}