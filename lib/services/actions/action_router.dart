// lib/services/actions/action_router.dart

import 'package:url_launcher/url_launcher.dart';
import 'package:logger/logger.dart';
import '../../core/words.dart';
import '../tts_service.dart';
import 'maps_action.dart';
import 'blinkit_action.dart';
import 'swiggy_action.dart';
import 'whatsapp_action.dart';
import 'call_action.dart';
import '../../models/vani_intent.dart';
import '../../core/constants.dart';
import '../app_registry.dart';
import '../app_deep_links.dart';
import '../call_flow.dart';
import 'torch_action.dart';

/// One command that is being carried out.
class _Run {
  bool failed = false;
}

class ActionRouter {
  final _log      = Logger();
  final MapsAction _maps;
  final _blinkit  = BlinkitAction();
  final _swiggy   = SwiggyAction();
  final WhatsAppAction _whatsapp;

  /// The waiting call, if there is one. The screen shows it and can stop it.
  late final CallFlow calls;

  /// The app uses the defaults. Tests pass fakes, so nothing is really
  /// dialled, sent or opened.
  ActionRouter({CallAction? call, MapsAction? maps, WhatsAppAction? whatsapp})
      : _maps = maps ?? MapsAction(),
        _whatsapp = whatsapp ?? WhatsAppAction() {
    calls = CallFlow(
      call ?? CallAction(),
      say: _say,
      show: (line) => onStatus?.call(line),
    );
  }

   
   /// Set by the UI so changes during an action reach the screen. Without it,
  /// the display stays on the text set before execute().
  void Function(String)? onStatus;

  /// Speak [message] and push the same text to the screen, so voice and
  /// display never disagree. False if it couldn't be spoken.
  _Run _run = _Run();

  Future<bool> _say(String message) async {
    onStatus?.call(message);
    return TtsService.instance.speak(message);
  }



 /// Rejects placeholder/junk contacts (e.g. Gemma's "your_phone_number",
  /// "contact_name") so we never dial or message a non-real target.
  /// Returns a usable contact, or '' if it isn't real.
  String _sanitizeContact(String raw) {
    final c = raw.trim();
    if (c.isEmpty) return '';
    final lower = c.toLowerCase();

    // Schema placeholders almost always contain underscores or filler tokens.
    if (lower.contains('_')) return '';
    const placeholders = {
      'your phone number', 'phone number', 'phone', 'number', 'your number',
      'mobile number', 'contact', 'contact name', 'recipient',
      'recipient name', 'name', 'xxx', 'xxxx', 'xxxxx', 'unknown', 'null',
    };
    if (placeholders.contains(lower)) return '';

    // Looks numeric → must be a real phone (≥10 digits for an Indian mobile).
    final isNumeric = RegExp(r'^[0-9+\-\s()]+$').hasMatch(c);
    if (isNumeric) {
      final digits = c.replaceAll(RegExp(r'[^0-9]'), '');
      return digits.length >= 10 ? c : '';
    }

    // Otherwise treat as a real contact name.
    return c;
  }

  /// v1.1 reliability bar: every route ends in the right action OR a spoken
  /// graceful failure. Nothing fails silently, nothing crashes the flow.
  ///
  /// True if the action worked.
  Future<bool> execute(VaniIntent intent) async {
    // A newer command may start while this one still speaks.
    final run = _run = _Run();
    try {
      await _execute(intent);
      return !run.failed &&
          (intent.actionCode != 'phone_dial' || calls.wasPlaced);
    } catch (e, st) {
      _log.e('❌ Action failed: ${intent.actionCode}: $e\n$st');
      await _say(tr('Kuch gadbad ho gayi. Dobara try karein?',
          'Something went wrong. Please try again.'));
      return false;
    }
  }

  Future<void> _execute(VaniIntent intent) async {
    _log.d('Routing: ${intent.type} → ${intent.app} action=${intent.actionCode}');

    // A call is announced by CallFlow, once it knows who the contact really is.
    if (intent.actionCode != 'phone_dial') {
      await TtsService.instance.speak(intent.speakText);
      await Future.delayed(VaniDurations.speechStartDelay);
    }

    // Action-code-first routing (handles phone_dial which has no app)
    if (intent.actionCode == 'phone_dial') {
      final contact = _sanitizeContact(intent.parameters['contact'] ?? '');
      if (contact.isEmpty) {
        await _speakFail(tr('Kis ko call karna hai, dobara bolein?',
            'Who do you want to call? Please say it again.'));
        return;
      }
      await calls.run(contact);
      return;
    }
    if (intent.actionCode == 'app_launch') {
      final pkg  = intent.parameters['package'] ?? '';
      final name = intent.parameters['name'] ?? 'App';
      if (pkg.isEmpty) {
        await _speakFail(tr('Kaunsa app kholna hai, samajh nahi aaya.',
            'I didn\'t understand which app to open.'));
        return;
      }
      final ok = await AppRegistry.instance.launchApp(pkg);
      if (!ok) await _speakFail(tr('$name nahi khul paya.',
          'I couldn\'t open $name.'));
      return;
    }


    if (intent.actionCode == 'torch_toggle') {
      final on = (intent.parameters['on'] ?? 'true') == 'true';
      final ok = await TorchAction.setTorch(on);
      if (!ok) await _speakFail(tr('Torch control nahi ho paya.',
          'I couldn\'t control the torch.'));
      return;
    }

    // Generic in-app search — https app-link PINNED into the package
    // (same mechanism as the ADB-verified Blinkit/Swiggy paths).
    if (intent.actionCode == 'app_search_deeplink') {
      await _searchDeepLink(intent);
      return;
    }

    switch (intent.app) {
      case AppTarget.googleMaps: await _handleMaps(intent);
      case AppTarget.blinkit:    await _handleBlinkit(intent);
      case AppTarget.swiggy:     await _handleSwiggy(intent);
      case AppTarget.zomato:     await _handleZomato(intent);
      case AppTarget.whatsapp:   await _handleWhatsApp(intent);
      case AppTarget.youtube:    await _handleYouTube(intent);
      case AppTarget.amazon:     await _handleAmazon(intent);
      case AppTarget.none:       _run.failed = true; // Nothing was done.
      default:
        _log.w('App not yet integrated: ${intent.app}');
        await _speakFail(tr('Yeh app abhi connect nahi hai. Jaldi aayega!',
            'This app isn\'t connected yet. Coming soon!'));
    }
  }
  Future<void> _speakFail(String message) {
    _run.failed = true;
    return _say(message);
  }
 

  /// Deep-link search chain:
  ///   1. Missing URI but query known → look up template (fixes the
  ///      single-grocery-app path, which sets only package + query).
  ///   2. Launch pinned into the package via the native bridge.
  ///   3. Pin failed but app installed → open the app plain, tell the user
  ///      honestly that they'll have to search inside.
  ///   4. App missing and the link is https → browser as last resort.
  Future<void> _searchDeepLink(VaniIntent intent) async {
    final pkg   = intent.parameters['package'] ?? '';
    final name  = intent.parameters['name'] ?? 'App';
    final query = intent.parameters['query'] ?? '';
    var uriStr  = intent.parameters['uri'] ?? '';

    if (uriStr.isEmpty && pkg.isNotEmpty && query.isNotEmpty) {
      uriStr = AppDeepLinks.searchUri(pkg, query)?.toString() ?? '';
      if (uriStr.isNotEmpty) {
        _log.i('🔎 Deep-link URI resolved at dispatch: $name → $uriStr');
      }
    }

    if (uriStr.isNotEmpty && pkg.isNotEmpty) {
      final ok = await AppRegistry.instance.launchUrlInPackage(uriStr, pkg);
      if (ok) {
        _log.i('🔎 Deep-link launch (pinned): $name → $uriStr');
        return;
      }
      _log.w('🔎 Pinned deep-link failed for $name, falling back');
    }

    // Fallback: open the app plain — honest copy, no fake "dhundh rahi hoon".
    if (pkg.isNotEmpty) {
      final ok = await AppRegistry.instance.launchApp(pkg);
      if (ok) {
        _log.i('🔎 Deep-link fallback: opened $name plain');
        if (query.isNotEmpty) {
          await _say(tr('$name khul gaya — $query wahan khud dhundhna.',
              '$name is open. Please search for $query there yourself.'));
        }
        return;
      }
    }

    // App not installed / unlaunchable → browser for https links.
    if (uriStr.startsWith('https://')) {
      final uri = Uri.parse(uriStr);
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        _log.i('🔎 Deep-link browser fallback: $uri');
        return;
      } catch (e) {
        _log.w('Browser fallback failed: $e');
      }
    }

    await _speakFail(tr('$name nahi khul paya.', 'I couldn\'t open $name.'));
  }

  Future<void> _handleMaps(VaniIntent intent) async {
    final p = intent.parameters;
    bool ok;
    switch (intent.actionCode) {
      case 'maps_navigate':
        final dest = p['destination'] ?? '';
        if (dest.isEmpty) { await _speakFail(tr('Kahaan jaana hai, dobara bolein?',
            'Where do you want to go? Please say it again.')); return; }
        ok = await _maps.navigate(dest);
      case 'maps_nearby':
        final type = p['place_type'] ?? '';
        if (type.isEmpty) { await _speakFail(tr('Kya dhundhna hai, dobara bolein?',
            'What should I look for? Please say it again.')); return; }
        ok = await _maps.findNearby(type);
      case 'maps_search':
        final q = p['query'] ?? p['destination'] ?? '';
        if (q.isEmpty) { await _speakFail(tr('Kya dhundhna hai, dobara bolein?',
            'What should I look for? Please say it again.')); return; }
        ok = await _maps.search(q);
      default:
        final dest = p['destination'] ?? '';
        if (dest.isEmpty) { await _speakFail(tr('Kahaan jaana hai, dobara bolein?',
            'Where do you want to go? Please say it again.')); return; }
        ok = await _maps.navigate(dest);
    }
    if (!ok) await _speakFail(tr('Maps nahi khul paya.', 'I couldn\'t open Maps.'));
  }

  Future<void> _handleBlinkit(VaniIntent intent) async {
    final item = intent.parameters['item']     ?? '';
    final qty  = intent.parameters['quantity'] ?? '';
    if (item.isEmpty) { await _speakFail(tr('Kya order karna hai, dobara bolein?',
        'What do you want to order? Please say it again.')); return; }
    final ok = await _blinkit.search(item, qty);
    if (!ok) await _speakFail(tr('Blinkit nahi khul paya.',
        'I couldn\'t open Blinkit.'));
  }

  Future<void> _handleSwiggy(VaniIntent intent) async {
    final item = intent.parameters['item'] ?? intent.parameters['query'] ?? '';
    if (item.isEmpty) { await _speakFail(tr('Kya order karna hai, dobara bolein?',
        'What do you want to order? Please say it again.')); return; }
    final ok = await _swiggy.search(item);
    if (!ok) await _speakFail(tr('Swiggy nahi khul paya.',
        'I couldn\'t open Swiggy.'));
  }

  /// Zomato v1.1 — DEGRADED ON PURPOSE, honestly. The zomato:// search scheme
  /// opens the app but ignores the query (verified Jun 2026), and no working
  /// https app-link is known yet. So: open the app, no fake search promise
  /// (speak copy says "khol rahi hoon"). Web search only if app is missing.
  /// Probe for a real link before re-enabling in-app search — see
  /// docs/v1.1-device-checklist.md.
  Future<void> _handleZomato(VaniIntent intent) async {
    final opened = await AppRegistry.instance.launchApp(VaniPackages.zomato);
    if (opened) return;

    // App not installed → zomato.com search DOES work in the browser.
    final item = intent.parameters['item'] ?? intent.parameters['query'] ?? '';
    final uri = Uri.parse(item.isEmpty
        ? 'https://www.zomato.com/'
        : 'https://www.zomato.com/search?q=${Uri.encodeComponent(item)}');
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      _log.w('Zomato web fallback failed: $e');
      await _speakFail(tr('Zomato nahi khul paya.', 'I couldn\'t open Zomato.'));
    }
  }

 Future<void> _handleWhatsApp(VaniIntent intent) async {
    final contact = _sanitizeContact(intent.parameters['contact'] ?? '');
    final message = intent.parameters['message'] ?? '';
    final bool ok;
    if (message.isNotEmpty && contact.isNotEmpty) {
      // Draft ONLY — message is pre-filled, the user taps send. Never auto-send.
      ok = await _whatsapp.sendMessage(contact, message);
    } else {
      ok = await _whatsapp.open(contact);
    }
    if (!ok) await _speakFail(tr('WhatsApp nahi khul paya. Install hai kya?',
        'I couldn\'t open WhatsApp. Is it installed?'));
  }

  Future<void> _handleYouTube(VaniIntent intent) async {
    final query = intent.parameters['query'] ?? '';
    if (query.isEmpty) { await _speakFail(tr('Kya chalana hai, dobara bolein?',
        'What should I play? Please say it again.')); return; }
    final enc = Uri.encodeComponent(query);
    final appUri = Uri.parse('vnd.youtube://results?search_query=$enc');
    if (await canLaunchUrl(appUri)) {
      await launchUrl(appUri);
    } else {
      await launchUrl(
        Uri.parse('https://www.youtube.com/results?search_query=$enc'),
        mode: LaunchMode.externalApplication,
      );
    }
  }

   Future<void> _handleAmazon(VaniIntent intent) async {
  final item = intent.parameters['item'] ?? intent.parameters['query'] ?? '';
  if (item.isEmpty) {
    // Just open the Amazon app
    final appUri = Uri.parse('com.amazon.mShop.android.shopping://');
    if (await canLaunchUrl(appUri)) {
      await launchUrl(appUri, mode: LaunchMode.externalApplication);
      return;
    }
    await launchUrl(Uri.parse('https://www.amazon.in/'), mode: LaunchMode.externalApplication);
    return;
  }
  final enc = Uri.encodeComponent(item);

  // Amazon India app deep link
  final appUri = Uri.parse('amzn://www.amazon.in/s?k=$enc');
  if (await canLaunchUrl(appUri)) {
    await launchUrl(appUri, mode: LaunchMode.externalApplication);
    return;
  }

  // Web fallback
  await launchUrl(
    Uri.parse('https://www.amazon.in/s?k=$enc'),
    mode: LaunchMode.externalApplication,
  );
}

}
