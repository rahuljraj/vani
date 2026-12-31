// lib/services/fast_intent_engine.dart

import '../core/words.dart';
import '../core/debug_log.dart';
import '../models/vani_intent.dart';
import 'intent_disambiguator.dart';
import 'app_registry.dart';
import 'app_deep_links.dart';


class FastIntentEngine {
 static VaniIntent? tryMatch(String text) {
  var t = text.toLowerCase().trim();
  if (t.isEmpty) return null;

  // Logging for diagnostic — see what STT actually gives us
  debugLog('🎤 Heard: "$t"');

  // Step 1: Normalize common STT phonetic splits and misrecognitions
  t = t
    // Brand name normalization
    .replaceAll(RegExp(r'\bblink\s*kit\b'), 'blinkit')
    .replaceAll(RegExp(r'\bblink\s*it\b'), 'blinkit')
    .replaceAll(RegExp(r'\bblinked\b'), 'blinkit')
    .replaceAll(RegExp(r'\bblinking\b'), 'blinkit')
    .replaceAll(RegExp(r'\blink\s*it\b'), 'blinkit')
    .replaceAll(RegExp(r'\bpink\s*it\b'), 'blinkit')
    .replaceAll(RegExp(r'\bblanket\b'), 'blinkit')
    .replaceAll(RegExp(r'\bblink\s+gate\b'), 'blinkit')
    .replaceAll(RegExp(r'\bblinking\b'), 'blinkit')
    .replaceAll(RegExp(r'\bblanket\b'), 'blinkit')
    .replaceAll(RegExp(r'\bblink\s+gate\b'), 'blinkit')
    .replaceAll(RegExp(r'\bblanking\b'), 'blinkit')
    .replaceAll(RegExp(r'\blinkin\b'), 'blinkit')
    .replaceAll(RegExp(r'\bswigy\b'), 'swiggy')
    .replaceAll(RegExp(r'\bswiggi\b'), 'swiggy')
    .replaceAll(RegExp(r'\bzomatto\b'), 'zomato')
    .replaceAll(RegExp(r'\bjomato\b'), 'zomato')
    .replaceAll(RegExp(r'\bwhats\s*app\b'), 'whatsapp')
    .replaceAll(RegExp(r'\bwhats\s*up\b'), 'whatsapp')
    .replaceAll(RegExp(r'\bwatsap\b'), 'whatsapp')
    .replaceAll(RegExp(r'\byou\s*tube\b'), 'youtube')
    .replaceAll(RegExp(r'\bgoogle\s*map(s)?\b'), 'maps')
    // Common Hinglish noun misrecognitions
    .replaceAll(RegExp(r'\b(aata|ata|aadha|adha|aatta)\b'), 'atta')
    .replaceAll(RegExp(r'\b(doodh|doodt|dudh)\b'), 'doodh')
    // Verb misrecognitions
    .replaceAll(RegExp(r'\b(doondo|dundho|doondho|dhundo|dhondo|dundo)\b'), 'dhundho')
    .replaceAll(RegExp(r'\bchaalao\b'), 'chalao')
    .replaceAll(RegExp(r'\bsunaao\b'), 'sunao')
    // Preposition fixes (STT often hears 'per' or 'pr' instead of 'pe')
    .replaceAll(RegExp(r'\bper\b'), 'pe')
    .replaceAll(RegExp(r'\bpr\b'), 'pe')
    .replaceAll(RegExp(r'\bpaar\b'), 'pe');

  t = _fromEnglish(t);

  debugLog('🔍 FastIntent normalized: "$t"');

  // Step 2: Disambiguate ambiguous brand mentions (Blinkit vs LinkedIn, etc.)
  // `said` stays exactly what the user said. The app name added to `t` below is
  // only a hint about which app is meant, so it must never end up in a contact
  // or a place ("papa ko phone lagao" once looked for "amazon papa").
  final said = t;
  final resolved = IntentDisambiguator.resolve(t);
  if (resolved != null) {
    debugLog('🎯 Disambiguator resolved to: $resolved');
    if (!t.contains(resolved)) {
      t = '$resolved $t';
    }
  }

  // Step 3: Run the match chain
  final result = _torch(said)
      ?? _call(said)
      ?? _openApp(said)
      ?? _openApp(t)
      ?? _navigate(said)
      ?? _nearby(said)
      ?? _blinkit(t)
      ?? _swiggy(t)
      ?? _amazon(t)    
      ?? _zomato(t)
      ?? _youtube(said)
      ?? _searchInApp(t)  
      ?? _whatsapp(said, hint: t)
      ?? _greeting(t);

  if (result != null) {
    debugLog('🔍 FastIntent matched: ${result.actionCode}');
    return result;
  }

  // Grocery command → offer the INSTALLED grocery apps (Blinkit/Zepto/BigBasket).
  // Keeps grocery out of Swiggy's food search, and adapts to what the user has.
  if (IntentDisambiguator.isGroceryCommand(t)) {
    final grocers = IntentDisambiguator.installedGroceryApps();
    if (grocers.length >= 2) {
      debugLog('🎯 Grocery choice: ${grocers.map((e) => e.value).join(", ")}');
      return _groceryDisambiguate(t, grocers);
    }
    if (grocers.length == 1) {
      debugLog('🛒 Single grocery app installed → ${grocers.first.value}');
      return _grocerySearch(t, grocers.first.key, grocers.first.value);
    }
    // none installed → fall through to normal matching (likely Blinkit by name)
  }

  // Food command with no app named → Swiggy direct (Zomato deferred to v1.1).
  // Mirrors grocery: keeps food off Gemma so it works on a cold tile launch.
  if (IntentDisambiguator.isFoodCommand(t)) {
    final food = _foodDirect(t);
    if (food != null) {
      debugLog('🍔 Food → Swiggy direct: "${food.parameters['item']}"');
      return food;
    }
  }
  // No direct match. Before falling to Gemma, check for an ambiguous app tie
  // (e.g. "biryani mangwa do" → Swiggy vs Zomato) and ASK rather than guess.
  final candidates = IntentDisambiguator.disambiguationCandidates(t);
  if (candidates.length >= 2) {
    debugLog('🎯 Disambiguation needed: ${candidates.join(", ")}');
    return _disambiguate(t, candidates);
  }

   debugLog('🔍 No FastIntent match for: "$t" — logging miss');
  return null;
}

  /// Puts whole English commands into the word order the rules below expect.
  /// Anything else is left as it is.
  static String _fromEnglish(String t) {
    RegExpMatch? m;
    m = RegExp(r'^(?:search|find|order|get)\s+(?:for\s+|me\s+)?(?:some\s+)?'
            r'(.+?)\s+(?:on|from)\s+(\S+)$')
        .firstMatch(t);
    if (m != null) return '${m[2]} pe ${m[1]} dhundho';

    m = RegExp(r'^play\s+(.+?)(?:\s+on\s+youtube)?$').firstMatch(t);
    if (m != null &&
        !RegExp(r'^(store|karo|kar)\b|\b(open|khol|kholo|karo|do)$')
            .hasMatch(m[1]!)) {
      return 'youtube pe ${m[1]}';
    }

    m = RegExp(r'^(?:send\s+(?:a\s+)?message\s+to|message)\s+'
            r'(?!kar|bhej|from\b)(.+?)(?:\s+(?:that|saying)\s+(.+))?$')
        .firstMatch(t);
    if (m != null && !RegExp(r'\b(karo|kar|bhejo|bhej|do|padho)$').hasMatch(t)) {
      return '${m[1]} ko message karo ${m[2] ?? ''}'.trim();
    }

    m = RegExp(r'^(?:take\s+me\s+to|directions?\s+to|navigate\s+to)\s+'
            r'(?:the\s+)?(.+)$')
        .firstMatch(t);
    if (m != null) return 'navigate to ${m[1]}';
    return t;
  }

  // ── Call ────────────────────────────────────────────────────────────────────
  static VaniIntent? _call(String t) {
    // Verbs may end the utterance ("mummy ji ko phone") — a real miss from the
    // beta log. Word-boundary matching instead of trailing-space matching, so
    // a trailing verb still counts. \b prevents "phone" matching "telephone".
    final hasCallVerb = RegExp(r'\b(call|dial)\b').hasMatch(t) ||
                        RegExp(r'\bphone\s+(karo|kar\s+do|kar|lagao)\b').hasMatch(t) ||
                        RegExp(r'\bko\s+phone\b').hasMatch(t) ||
                        RegExp(r'\bphone\s*$').hasMatch(t);
    if (!hasCallVerb) return null;

    var contact = t
        .replaceAll(RegExp(r'\b(call|phone|dial)\s*(karo|kar\s*do|kar|lagao)?\b'), '')
        .replaceAll(RegExp(r'\bko\b'), '')
       .replaceAll(RegExp(r'\b(abhi|please|jaldi|lagao)\b'), '')
        .trim();

    contact = _clean(contact) ?? '';

    return _intent(
      type:   IntentType.sendMessage, // reusing — no separate enum yet
      app:    AppTarget.none,
      params: {'contact': contact},
      speak:  contact.isNotEmpty
                ? tr('$contact ko call kar rahi hoon', 'Calling $contact')
                : tr('Dialer khol rahi hoon', 'Opening the dialer'),
      action: 'phone_dial',
    );
  }

  
  // ── Torch ───────────────────────────────────────────────────────────────────
  // Hardware toggle, not an app. Must run BEFORE _openApp or "torch chalu karo"
  // hunts for an app called "torch" and misses. No confirmation gate: the gate
  // exists for actions that cost money or reach another person. A light is
  // instant and reversible, and for an older user in the dark, a haan/nahi
  // round-trip is slower than the button they were trying to avoid.
  static VaniIntent? _torch(String t) {
    final hasNoun = RegExp(r'\b(torch|flashlight|flash|light|batti)\b').hasMatch(t);
    if (!hasNoun) return null;


    // "light" is a common adjective ("light music", "light khana"). If it's
    // followed by another word before the verb, it's modifying something —
    // not the torch. torch/flashlight/batti are unambiguous, so this guard
    // applies only to bare "light".
    final lightOnly = !RegExp(r'\b(torch|flashlight|flash|batti)\b').hasMatch(t);
    if (lightOnly && RegExp(r'\blight\s+(?!chalu|jalao|jala|on|band|bandh|bujha|bujhao|off|karo|kar)\w+').hasMatch(t)) {
      return null;
    }

    // "light" alone is ambiguous (e.g. "light music") — require a toggle verb.
    final onMatch  = RegExp(r'\b(chalu|jalao|jala|on|start)\b').hasMatch(t);
    final offMatch = RegExp(r'\b(band|bandh|bujha|bujhao|off|close)\b').hasMatch(t);

    if (!onMatch && !offMatch) return null;

    // "band karo" wins if both appear — the user's last intent is to turn it off.
    final turnOn = offMatch ? false : onMatch;

    return _intent(
      type:   IntentType.chat,
      app:    AppTarget.none,
      params: {'on': turnOn.toString()},
      speak:  turnOn ? tr('Torch chalu kar rahi hoon',
          'Turning on the torch') : tr('Torch band kar rahi hoon', 'Turning off the torch'),
      action: 'torch_toggle',
    );
  }


  
     static VaniIntent? _openApp(String t) {
  String? appName;

  // Pattern 1 (MOST SPECIFIC FIRST): "X open karo" / "X open kar do" — app BEFORE "open"
  final beforeOpenMatch = RegExp(r'^(.+?)\s+open(?:\s+karo|\s+kar\s+do)\s*$').firstMatch(t);
  if (beforeOpenMatch != null) {
    appName = beforeOpenMatch.group(1)?.trim();
  }

  // Pattern 2: "X khol do" / "X kholo" / "X khol" — app BEFORE "khol"
  if (appName == null) {
    final kholMatch = RegExp(r'^(.+?)\s+kho(?:l(?:\s+do|o)?)?\s*$').firstMatch(t);
    if (kholMatch != null) appName = kholMatch.group(1)?.trim();
  }
   
   // Pattern 2b: "X chalu karo" / "X start karo" / "X chalu" — a different verb
  // class from khol ("turn on" rather than "open"). Natural for camera, torch,
  // music. Added from a real miss: "camera chalu karo".
  if (appName == null) {
    final chaluMatch = RegExp(
      r'^(.+?)\s+(?:chalu|start)(?:\s+karo|\s+kar\s+do)?\s*$'
    ).firstMatch(t);
    if (chaluMatch != null) appName = chaluMatch.group(1)?.trim();
  }

  // Pattern 3: "X open" (no trailing verb) — app BEFORE "open"
  if (appName == null) {
    final bareOpenMatch = RegExp(r'^(.+?)\s+open\s*$').firstMatch(t);
    if (bareOpenMatch != null) appName = bareOpenMatch.group(1)?.trim();
  }

  // Pattern 4 (LESS SPECIFIC): "open X" — but X must NOT be a filler word
  if (appName == null) {
    final openMatch = RegExp(r'^open\s+(.+?)(?:\s+karo|\s+kar\s+do|\s+please)?\s*$').firstMatch(t);
    if (openMatch != null) {
      final candidate = openMatch.group(1)?.trim() ?? '';
      // Reject if it's just a filler word
      if (!RegExp(r'^(karo|kar\s*do|please|abhi|jaldi|app|application)$').hasMatch(candidate)) {
        appName = candidate;
      }
    }
  }

  // Pattern 5: "launch X"
  if (appName == null) {
    final launchMatch = RegExp(r'^launch\s+(.+?)\s*$').firstMatch(t);
    if (launchMatch != null) appName = launchMatch.group(1)?.trim();
  }

  if (appName == null || appName.isEmpty) return null;

  // Strip filler words from extracted name
  // 'application' / 'app' / 'wala' / 'wali' often follow app name in spoken Hinglish
  appName = appName
    .replaceAll(RegExp(r'\b(application|app|please|abhi|jaldi|wala|wali|ek)\b'), '')
    .replaceAll(RegExp(r'\s+'), ' ')   // collapse multiple spaces
    .trim();

  if (appName.isEmpty) return null;

  debugLog('🚀 _openApp extracted name: "$appName"');

  final app = AppRegistry.instance.findByName(appName);

  if (app == null) {
    debugLog('🚀 _openApp NO MATCH for "$appName"');
    debugLog('🚀 Sample apps: ${AppRegistry.instance.apps.take(20).map((a) => a.displayName).join(", ")}');
    return null;
  }

  debugLog('🚀 _openApp MATCHED: ${app.displayName} (${app.packageName})');

  return _intent(
    type:   IntentType.chat,
    app:    AppTarget.none,
    params: {'package': app.packageName, 'name': app.displayName},
    speak:  tr('${app.displayName} khol rahi hoon', 'Opening ${app.displayName}'),
    action: 'app_launch',
  );
}



  // ── Navigation ──────────────────────────────────────────────────────────────
  static VaniIntent? _navigate(String t) {
    String? dest;

    if (t.contains('navigate to '))        dest = _after(t, 'navigate to ');
    else if (t.contains('navigate karo ')) dest = _after(t, 'navigate karo ');
    else if (t.contains(' ka rasta'))      dest = t.split(' ka rasta').first.trim();
    else if (t.contains(' navigate'))      dest = t.split(' navigate').first.trim();
    else if (t.contains(' jaana hai'))     dest = t.split(' jaana hai').first.trim();
    else if (t.contains(' jana hai'))      dest = t.split(' jana hai').first.trim();
    else if (t.contains(' jaane'))         dest = t.split(' jaane').first.trim();
    else if (t.contains(' jane'))          dest = t.split(' jane').first.trim();
    else if (t.startsWith('le chal '))     dest = _after(t, 'le chal ');
    else if (t.contains('direction to '))  dest = _after(t, 'direction to ');

    dest = _clean(dest);
    if (dest == null) return null;

    return _intent(
      type:    IntentType.navigate,
      app:     AppTarget.googleMaps,
      params:  {'destination': dest},
      speak:   tr('$dest ka rasta dikha rahi hoon', 'Showing the way to $dest'),
      action:  'maps_navigate',
    );
  }

  // ── Nearby ──────────────────────────────────────────────────────────────────
  static VaniIntent? _nearby(String t) {
    String? place;

    if (t.contains('paas mein '))      place = _after(t, 'paas mein ');
    else if (t.contains('paas me '))   place = _after(t, 'paas me ');
    else if (t.contains('aas paas '))  place = _after(t, 'aas paas ');
    else if (t.contains('nearby '))    place = _after(t, 'nearby ');
    else if (t.contains(' near me'))   place = t.split(' near me').first.trim();
    else if (t.contains('najdiki '))   place = _after(t, 'najdiki ');
    else if (t.contains('nazdiki '))   place = _after(t, 'nazdiki ');

    place = _clean(place);
    if (place == null) return null;

    return _intent(
      type:   IntentType.findNearby,
      app:    AppTarget.googleMaps,
      params: {'place_type': place},
      speak:  tr('Paas ka $place dhundh rahi hoon', 'Looking for $place nearby'),
      action: 'maps_nearby',
    );
  }

  // ── Blinkit ─────────────────────────────────────────────────────────────────
  static VaniIntent? _blinkit(String t) {
    if (!t.contains('blinkit')) return null;
    final item = _extractFoodItem(t, 'blinkit');
    if (item == null) return null;

    final qty = _extractQty(item);
    final cleaned = qty != null ? item.replaceFirst(qty, '').trim() : item;
    if (cleaned.isEmpty) return null;

    return _intent(
      type:   IntentType.orderFood,
      app:    AppTarget.blinkit,
      params: {'item': cleaned, if (qty != null) 'quantity': qty},
      speak:  tr('Blinkit pe $cleaned dhundh rahi hoon',
          'Searching for $cleaned on Blinkit'),
      action: 'blinkit_search',
    );
  }

  // ── Swiggy ──────────────────────────────────────────────────────────────────
  static VaniIntent? _swiggy(String t) {
    if (!t.contains('swiggy')) return null;
    final item = _extractFoodItem(t, 'swiggy');
    if (item == null) return null;

    return _intent(
      type:   IntentType.orderFood,
      app:    AppTarget.swiggy,
      params: {'item': item},
      speak:  tr('Swiggy pe $item dhundh rahi hoon',
          'Searching for $item on Swiggy'),
      action: 'swiggy_search',
    );
  }


   static VaniIntent? _amazon(String t) {
  if (!t.contains('amazon')) return null;

  String? item;

  // Pattern 1: "amazon pe X dhundho" / "amazon par X dhundho"
  final m1 = RegExp(r'amazon\s+(?:pe|par|me|mein)\s+(.+?)(?:\s+dhundho|\s+dikha|\s+search)?\s*$').firstMatch(t);
  if (m1 != null) item = m1.group(1)?.trim();

  // Pattern 2: "amazon pe X" (bare)
  if (item == null) {
    final m2 = RegExp(r'amazon\s+(?:pe|par|me|mein)\s+(.+?)\s*$').firstMatch(t);
    if (m2 != null) item = m2.group(1)?.trim();
  }

  // Pattern 3: "X amazon" or "amazon X dhundho"
  if (item == null) {
    final m3 = RegExp(r'amazon\s+(.+?)\s+dhundho\s*$').firstMatch(t);
    if (m3 != null) item = m3.group(1)?.trim();
  }

  // Pattern 4: just "amazon dhundho" — open Amazon, no specific item
  if (item == null && (t.contains('amazon dhundho') || t == 'amazon')) {
    item = ''; // empty query, just open Amazon
  }

  if (item == null) return null;

  return _intent(
    type:   IntentType.searchProduct,
    app:    AppTarget.amazon,
    params: {'item': item, 'query': item},
    speak:  item.isEmpty ? tr('Amazon khol rahi hoon',
        'Opening Amazon') : tr('Amazon pe $item dhundh rahi hoon', 'Searching for $item on Amazon'),
    action: 'amazon_search',
  );
}



  // ── Zomato ──────────────────────────────────────────────────────────────────
  // v1.1: DEGRADED, honestly. No working in-app search link is known
  // (zomato:// opens the app but drops the query), so the copy promises only
  // an open — "khol rahi hoon" — never a search. The item still rides along
  // in params so the router/web fallback can use it.
  static VaniIntent? _zomato(String t) {
    if (!t.contains('zomato')) return null;
    final item = _extractFoodItem(t, 'zomato');
    if (item == null) return null;

    return _intent(
      type:   IntentType.orderFood,
      app:    AppTarget.zomato,
      params: {'item': item},
      speak:  tr('Zomato khol rahi hoon — $item wahan khud dhundhna',
          'Opening Zomato. Please search for $item there yourself'),
      action: 'zomato_search',
    );
  }

  /// Aggressively strip filler words so we get just the food item.
  /// Handles: "Swiggy pe mere lie pav bhaji order karo" → "pav bhaji"
  static String? _extractFoodItem(String t, String appName) {
    var item = t
      // Remove app name + postpositions
      .replaceAll(RegExp('$appName\\s*(pe|par|se|mein|me|ke|ki)?'), ' ')
      // Remove "mere lie / mere liye / ke lie / ke liye / mujhe / mujhko"
      .replaceAll(RegExp(r'\b(mere|mujhe|mujhko|hamare|humein|apke|aapke|tere)\s*(lie|liye|ke\s*lie|ke\s*liye)?\b'), ' ')
      .replaceAll(RegExp(r'\bke\s*(lie|liye)\b'), ' ')
      // Remove order verbs and intent markers
      .replaceAll(RegExp(r'\b(order\s*karo|order\s*kar\s*do|mangao|mangwa\s*do|mangwana\s*hai|search\s*karo|dhundho|dhundh\s*do|dhundo|dhundh|dhoondho|dhoond|chahiye|lao|dedo|de\s*do|add\s*karo|ka\s*order|ek)\b'), ' ')
      // Remove time/urgency fillers
      .replaceAll(RegExp(r'\b(abhi|jaldi|please|bhai|yaar|hai|hain|h)\b'), ' ')
      .trim();

    item = _clean(item) ?? '';
    if (item.isEmpty) return null;
    return item;
  }

  // ── YouTube ─────────────────────────────────────────────────────────────────
  static VaniIntent? _youtube(String t) {
    String? query;

    if (t.contains('youtube pe '))       query = _after(t, 'youtube pe ');
    else if (t.contains('youtube par ')) query = _after(t, 'youtube par ');
    else if (t.contains(' youtube'))     query = t.split(' youtube').first.trim();
    else if (t.contains(' sunao'))       query = t.replaceAll(' sunao', '').trim();
    else if (t.contains(' chalao'))      query = t.replaceAll(' chalao', '').trim();
    else if (t.contains(' play karo'))   query = t.split(' play karo').first.trim();

    // "youtube pe bhajan chalao": the verb is not part of the search.
    query = _clean(query?.replaceFirst(
        RegExp(r'\s+(chalao|chala\s+do|sunao|suna\s+do|lagao|laga\s+do|bajao)$'),
        ''));
    if (query == null) return null;

    return _intent(
      type:   IntentType.playMedia,
      app:    AppTarget.youtube,
      params: {'query': query},
      speak:  tr('YouTube pe $query laga rahi hoon', 'Playing $query on YouTube'),
      action: 'youtube_search',
    );
  }

         // ── Generic search across any installed app ──────────────────────────
// Pattern: "<app> pe <query> dhundho/search/dikha/find"
// Works for ALL apps in AppRegistry — looks up package, then looks up
// deep-link template in AppDeepLinks.
//
// Falls back to app_launch (just open the app) for apps without
// a known deep-link scheme.
static VaniIntent? _searchInApp(String t) {
  // Match: <app name> + (pe|par|me|mein) + <query> + optional verb
  final m = RegExp(
    r'^(.+?)\s+(?:pe|par|me|mein)\s+(.+?)'
    r'(?:\s+dhundho|\s+dhundh|\s+dikha|\s+dikhao|\s+search\s+karo|\s+search|\s+find|\s+kholo|\s+khol)?\s*$'
  ).firstMatch(t);

  if (m == null) return null;

  final appPhrase = m.group(1)?.trim() ?? '';
  final query     = m.group(2)?.trim() ?? '';

  if (appPhrase.isEmpty || query.isEmpty) return null;

  // Try to resolve the spoken app name against the installed-apps registry
  final app = AppRegistry.instance.findByName(appPhrase);
  if (app == null) {
    debugLog('🔎 _searchInApp: no installed app matches "$appPhrase"');
    return null;
  }

  // Look up known deep-link template
  final uri = AppDeepLinks.searchUri(app.packageName, query);

  if (uri != null) {
    debugLog('🔎 _searchInApp MATCHED with deep link: ${app.displayName} ← "$query"');
    return _intent(
      type:   IntentType.searchProduct,
      app:    AppTarget.none,
      params: {
        'package': app.packageName,
        'name':    app.displayName,
        'query':   query,
        'uri':     uri.toString(),
      },
      speak:  tr('${app.displayName} pe $query dhundh rahi hoon',
          'Searching for $query on ${app.displayName}'),
      action: 'app_search_deeplink',
    );
  }

  // No deep-link known — fall back to just opening the app
  debugLog('🔎 _searchInApp: no deep link for ${app.displayName}, falling back to launch');
  return _intent(
    type:   IntentType.chat,
    app:    AppTarget.none,
    params: {
      'package': app.packageName,
      'name':    app.displayName,
    },
    speak:  tr('${app.displayName} khol rahi hoon', 'Opening ${app.displayName}'),
    action: 'app_launch',
  );
}
         
  // ── WhatsApp ────────────────────────────────────────────────────────────────
  /// [hint] may have "whatsapp" added when the words point to it, as in
  /// "papa ko message kar do". Names and messages come only from [t].
  static VaniIntent? _whatsapp(String t, {required String hint}) {
    final hasWa = hint.contains('whatsapp') ||
                  t.contains('message karo') || t.contains('msg karo') ||
                  t.contains('message bhej')  || t.contains('msg bhej');
    if (!hasWa) return null;

    String contact = '';
    String message = '';

    // "<contact> ko <verb> <message>"  — message is everything after the verb.
    final m = RegExp(
      r'^(.+?)\s+ko\s+(?:whatsapp|message|msg)\s*'
      r'(?:karo|kar\s*do|bhej\s*do|bhejo)?\s*(.*)$',
    ).firstMatch(t);

    if (m != null) {
      contact = (m.group(1) ?? '').trim();
      message = (m.group(2) ?? '').trim();
    } else {
      // No "ko" structure — strip keywords, treat remainder as contact.
      contact = t
          .replaceAll(RegExp(r'(ko\s+)?whatsapp(\s+karo)?'), '')
          .replaceAll(RegExp(r'(ko\s+)?(message|msg)\s+karo'), '')
          .replaceAll(RegExp(r'whatsapp\s*(pe|par)?'), '')
          .replaceAll(' ko ', ' ')
          .trim();
    }

    contact = _clean(contact) ?? '';   // clean the name; leave message untouched

    return _intent(
      type:   IntentType.sendMessage,
      app:    AppTarget.whatsapp,
      params: {
        'contact': contact,
        if (message.isNotEmpty) 'message': message,
      },
      speak:  message.isNotEmpty
                ? (contact.isNotEmpty ? tr('$contact ko message likh rahi hoon',
                    'Writing a message to $contact')
                                      : tr('Message likh rahi hoon',
                                          'Writing a message'))
                : (contact.isNotEmpty ? tr('$contact ka WhatsApp khol rahi hoon',
                    'Opening WhatsApp for $contact')
                                      : tr('WhatsApp khol rahi hoon',
                                          'Opening WhatsApp')),
      action: 'whatsapp_open',
    );
  }
  // ── Greetings ───────────────────────────────────────────────────────────────
  static Map<String, String> get _greetMap => {
    'hello':        tr('Hello! Kya madad kar sakti hoon?',
        'Hello! How can I help?'),
    'hi ':          tr('Hi! Bataiye kya karein?', 'Hi! What shall we do?'),
    'namaste':      tr('Namaste! Kya seva karein?', 'Namaste! How can I help?'),
    'namaskar':     tr('Namaskar! Kya madad karein?', 'Namaskar! How can I help?'),
    'shukriya':     tr('Ji bilkul! Koi aur kaam?',
        'You\'re welcome! Anything else?'),
    'dhanyawad':    tr('Ji bilkul! Koi aur kaam?',
        'You\'re welcome! Anything else?'),
    'thank you':    tr('My pleasure! Koi aur kaam?', 'My pleasure! Anything else?'),
    'thanks':       tr('My pleasure! Koi aur kaam?', 'My pleasure! Anything else?'),
    'good morning': tr('Good morning! Aaj kya karein?',
        'Good morning! What shall we do today?'),
    'good night':   tr('Good night! Shubh ratri.', 'Good night! Sleep well.'),
    'kya haal':     tr('Sab theek hai! Kya seva karein?',
        'All good! How can I help?'),
    'kya chal':     tr('Sab badhiya! Kya karein?', 'All great! What shall we do?'),
    'kaise ho':     tr('Main theek hoon! Aap bataiye?', 'I\'m fine! How are you?'),
    'bye':          tr('Alvida! Phir milenge.', 'Goodbye! See you soon.'),
    'alvida':       tr('Alvida! Phir milenge.', 'Goodbye! See you soon.'),
  };

  static VaniIntent? _greeting(String t) {
    for (final entry in _greetMap.entries) {
      if (t.contains(entry.key)) {
        return _intent(
          type:   IntentType.chat,
          app:    AppTarget.none,
          params: {},
          speak:  entry.value,
          action: 'none',
        );
      }
    }
    return null;
  }

  // ── Helpers ─────────────────────────────────────────────────────────────────
  static VaniIntent _intent({
    required IntentType type,
    required AppTarget app,
    required Map<String, String> params,
    required String speak,
    required String action,
  }) => VaniIntent(
    type:       type,
    app:        app,
    parameters: params,
    speakText:  speak,
    actionCode: action,
  );

  static String _after(String text, String prefix) {
    final idx = text.indexOf(prefix);
    if (idx < 0) return '';
    return text.substring(idx + prefix.length).trim();
  }

  static String? _clean(String? s) {
    if (s == null || s.isEmpty) return null;
    final out = s
        .replaceAll(RegExp(r'\b(karo|karna|dikhao|dhundho|dhundh|batao|lao|dedo)\b'), '')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
    return out.isEmpty ? null : out;
  }
   
   // ── Disambiguation ────────────────────────────────────────────────────────
  /// Ask-the-user intent when scoring ties between apps.
  static VaniIntent _disambiguate(String t, List<String> candidates) {
    final item = _pendingItem(t);
    final pretty = candidates
        .map((c) => c.isEmpty ? c : c[0].toUpperCase() + c.substring(1))
        .join(tr(' ya ', ' or '));
    return _intent(
      type:   IntentType.orderFood,
      app:    AppTarget.none,
      params: {
        'candidates': candidates.join(','),
        if (item.isNotEmpty) 'item': item,
      },
      speak:  item.isNotEmpty ? tr('$item kahaan se? $pretty?',
          'Where should I get $item? $pretty?')
                              : tr('Kahaan se order karun? $pretty?',
                                  'Where should I order from? $pretty?'),
      action: 'disambiguate',
    );
  }

  /// Recover the bare item from a command with no app name ("biryani mangwa do").
  static String _pendingItem(String t) {
    var item = t
     .replaceAll(RegExp(r'\b(order\s*karo|order\s*kar\s*do|mangao|mangwa\s*do|mangwa|mangwana\s*hai|search\s*karo|dhundho|dhundh\s*do|dhundo|dhundh|chahiye|lao|dedo|de\s*do|ka\s*order|order|ek)\b'), ' ')
      .replaceAll(RegExp(r'\b(abhi|jaldi|please|bhai|yaar|hai|hain|h|mujhe|mere|lie|liye)\b'), ' ')
      .trim();
    return _clean(item) ?? '';
  }

  /// Ask which grocery app, carrying package names so the UI can re-dispatch.
  static VaniIntent _groceryDisambiguate(
      String t, List<MapEntry<String, String>> grocers) {
    final item = _pendingItem(t);
    final pretty = grocers.map((e) => e.value).join(tr(' ya ', ' or '));
    return _intent(
      type:   IntentType.orderFood,
      app:    AppTarget.none,
      params: {
        // candidates = display names; pkgs = matching package names (CSV, aligned)
        'candidates': grocers.map((e) => e.value).join(','),
        'pkgs':       grocers.map((e) => e.key).join(','),
        if (item.isNotEmpty) 'item': item,
        'kind': 'grocery',
      },
      speak:  item.isNotEmpty ? tr('$item kahaan se? $pretty?',
          'Where should I get $item? $pretty?')
                              : tr('Grocery kahaan se? $pretty?',
                                  'Groceries from where? $pretty?'),
      action: 'disambiguate',
    );
  }

  /// Direct grocery search when exactly one grocery app is installed.
  static VaniIntent _grocerySearch(String t, String pkg, String name) {
    final item = _pendingItem(t);
    return _intent(
      type:   IntentType.orderFood,
      app:    AppTarget.none,
      params: {
        'package': pkg,
        'name':    name,
        if (item.isNotEmpty) 'query': item,
      },
      speak:  item.isNotEmpty ? tr('$name pe $item dhundh rahi hoon',
          'Searching for $item on $name')
                              : tr('$name khol rahi hoon', 'Opening $name'),
      action: 'app_search_deeplink',
    );
  }

  /// Food command with no app named → route straight to Swiggy, the only
  /// food app whose in-app search is verified for v1.0 (Zomato deferred).
  /// Routes via swiggy_search → SwiggyAction (package-pinned app-link), so it
  /// never depends on Gemma being loaded.
  static VaniIntent? _foodDirect(String t) {
    final item = _extractFoodItem(t, 'swiggy');
    if (item == null || item.isEmpty) return null;
    return _intent(
      type:   IntentType.orderFood,
      app:    AppTarget.swiggy,
      params: {'item': item},
      speak:  tr('Swiggy pe $item dhundh rahi hoon',
          'Searching for $item on Swiggy'),
      action: 'swiggy_search',
    );
  }

  static String? _extractQty(String text) {
    final m = RegExp(
      r'\d+\s*(?:kg|g|gm|gram|litre|liter|l|piece|pcs|dozen)',
      caseSensitive: false,
    ).firstMatch(text);
    return m?.group(0);
  }
   

}