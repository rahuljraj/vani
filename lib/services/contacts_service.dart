// lib/services/contacts_service.dart
//
// Resolves a spoken name → phone number using on-device contacts
// (READ_CONTACTS via the com.vani/app_actions MethodChannel).
// Normalized matching handles "mummy ji" → "Mummyji" vs "Mummy" cleanly.

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:string_similarity/string_similarity.dart';
import 'package:logger/logger.dart';

class Contact {
  final String name;
  final String number;
  const Contact(this.name, this.number);
}

/// A contact that fits a spoken name.
class ContactMatch {
  const ContactMatch(this.contact, {required this.isSure});
  final Contact contact;

  /// True only for the exact saved name, or whole words of a single contact's
  /// name, with one number behind it. Otherwise ask before calling.
  final bool isSure;
}

class ContactsService {
  static ContactsService? _instance;
  static ContactsService get instance => _instance ??= ContactsService._();
  ContactsService._();

  /// Tests replace the shared instance with a fake; null restores the real one.
  @visibleForTesting
  static set instanceForTest(ContactsService? value) => _instance = value;

  final _channel = const MethodChannel('com.vani/app_actions');
  final _log = Logger();

  List<Contact> _contacts = [];
  bool _loaded = false;

  // Raised from 0.45 → 0.62: a lone "best" guess was dialing wrong people.
  static const double _fuzzyThreshold = 0.62;
  // Top match must also beat the runner-up by this margin to commit.
  static const double _fuzzyMargin = 0.12;

  static String _norm(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[\s._\-]+'), '');

   /// Folds sounds that Indian English STT swaps freely, so a transcript like
  /// "Shizuka" can still reach the contact "Sizu". Applied to BOTH sides of
  /// the fuzzy comparison, so it never favours one direction.
  ///
  /// Deliberately conservative: only collapses pairs that are genuinely
  /// interchangeable in Indian pronunciation. It does NOT strip vowels or
  /// truncate — those make distinct names collide, which is how you dial the
  /// wrong person. The threshold stays at 0.62; this only cleans the input.
  static String _phonetic(String s) {
    var t = s.toLowerCase().replaceAll(RegExp(r'[\s._\-]+'), '');
    t = t.replaceAll('sh', 's');
    t = t.replaceAll('ph', 'f');
    t = t.replaceAll('th', 't');
    t = t.replaceAll('z', 'j');
    t = t.replaceAll('w', 'v');
    t = t.replaceAll('aa', 'a');
    t = t.replaceAll('ee', 'i');
    t = t.replaceAll('oo', 'u');
    t = t.replaceAll('ii', 'i');
    return t;
  }  


  /// Requests permission (first time) and loads contacts into cache.
  Future<bool> ensureLoaded() async {
    if (_loaded) return true;
    final status = await Permission.contacts.request();
    if (!status.isGranted) {
      _log.w('📇 READ_CONTACTS not granted');
      return false;
    }
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('getContacts');
      if (raw == null) return false;
      _contacts = raw
          .map((e) {
            final m = Map<String, dynamic>.from(e as Map);
            return Contact(
              (m['name'] ?? '').toString(),
              (m['number'] ?? '').toString(),
            );
          })
          .where((c) => c.name.isNotEmpty && c.number.isNotEmpty)
          .toList();
      _loaded = true;
      _log.i('📇 Loaded ${_contacts.length} contacts');
      return true;
    } catch (e) {
      _log.e('📇 getContacts failed: $e');
      return false;
    }
  }

  /// Everyone in the phone's contacts, one row per number, by name. Null if
  /// VANI may not read them.
  Future<List<Contact>?> all() async {
    if (!await ensureLoaded()) return null;
    final seen = <String>{};
    return _contacts.where((c) => seen.add(_digits(c.number))).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// True if this number is still saved under this name.
  Future<bool> isStillSaved(Contact contact) async =>
      await ensureLoaded() &&
      _contacts.any((c) =>
          sameNumber(c.number, contact.number) && sameName(c, contact));

  /// Reads the contacts again next time. They may have changed.
  void refresh() => _loaded = false;

  /// Best match for a spoken name → phone number, or null if no good match.
  Future<String?> resolveNumber(String spokenName) async =>
      (await find(spokenName))?.contact.number;

  /// True if both are the same number, with or without the country code.
  static bool sameNumber(String a, String b) => _digits(a) == _digits(b);

  static String _digits(String number) {
    final d = number.replaceAll(RegExp(r'[^0-9]'), '');
    return d.length > 10 ? d.substring(d.length - 10) : d;
  }

  static ContactMatch _match(List<Contact> rows, {required bool nameIsClear}) =>
      ContactMatch(rows.first,
          isSure: nameIsClear &&
              rows.every((c) => sameNumber(c.number, rows.first.number)));

  /// True if [spoken] is one or more whole words of [name]: "raju" fits
  /// "Raju Sharma", but "ram" doesn't fit "Ramesh".
  static bool _isWholeWords(String spoken, String name) {
    String words(String s) =>
        ' ${s.toLowerCase().trim().split(RegExp(r'[\s._\-]+')).join(' ')} ';
    return words(name).contains(words(spoken));
  }

  /// Everyone [spokenName] could mean, one row per number, best fit first. For
  /// the user to choose from, so it is wider than [find]. Never call the first.
  Future<List<Contact>> candidates(String spokenName) async {
    if (!await ensureLoaded()) return const [];
    final q = spokenName.toLowerCase().trim();
    final qn = _norm(q);
    if (qn.isEmpty) return const [];

    var hits = _contacts.where((c) => _norm(c.name) == qn).toList();
    if (hits.isEmpty) {
      hits = _contacts.where((c) => _norm(c.name).contains(qn)).toList();
      int rank(Contact c) => _isWholeWords(q, c.name) ? 0 : 1;
      hits.sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        return byRank != 0
            ? byRank
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    }
    final seen = <String>{};
    return hits.where((c) => seen.add(_digits(c.number))).toList();
  }

  /// The people in [from] that [spoken] fits: the full name if there is one,
  /// otherwise whole words of it, such as a surname.
  static List<Contact> narrow(List<Contact> from, String spoken) {
    final full = _norm(spoken);
    if (full.isEmpty) return const [];
    final exact = from.where((c) => _norm(c.name) == full).toList();
    return exact.isNotEmpty
        ? exact
        : from.where((c) => _isWholeWords(spoken, c.name)).toList();
  }

  /// True if both are saved under the same name.
  static bool sameName(Contact a, Contact b) => _norm(a.name) == _norm(b.name);

  /// Best match for a spoken name, or null if no good match.
  Future<ContactMatch?> find(String spokenName) async {
    if (!await ensureLoaded() || _contacts.isEmpty) return null;
    final q = spokenName.toLowerCase().trim();
    final qn = _norm(q);
    // An empty name would be "part of" every contact.
    if (qn.isEmpty) return null;

   // Stage 1: normalized exact — "mummy ji" → "Mummyji", "mummy" → "Mummy".
    final exact = _contacts.where((c) => _norm(c.name) == qn).toList();
    if (exact.isNotEmpty) {
      _log.d('📇 exact: "$q" → ${exact.first.name}');
      return _match(exact, nameIsClear: true);
    }

    // Stages 2 & 3: substring — "raju" → "Raju Bhaisa".
    //
    // These used to return on the FIRST hit. With auto-dial live that means
    // "raju" silently rings whichever of "Raju" / "Raju Bhaisa" the contacts
    // query happened to return first — a wrong call with no signal to the
    // user. So: collect every hit and commit only when they resolve to ONE
    // distinct name. Multiple rows of the same person are fine (a contact
    // with two numbers, or synced from two accounts). Two different people
    // means the input was genuinely ambiguous — fall through to fuzzy, which
    // has its own margin guard, and let VANI say "nahi mila" if that also
    // can't separate them. Honest dead-end > wrong call.
    final subHits = _contacts
        .where((c) => c.name.toLowerCase().contains(q) || _norm(c.name).contains(qn))
        .toList();
    final subNames = subHits.map((c) => _norm(c.name)).toSet();
    if (subNames.length == 1) {
      _log.d('📇 substring: "$q" → ${subHits.first.name}');
      return _match(subHits,
          nameIsClear: _isWholeWords(q, subHits.first.name));
    }
    if (subNames.length > 1) {
      _log.w('📇 substring ambiguous for "$q": '
          '${subHits.map((c) => c.name).toSet().join(", ")} — deferring to fuzzy');
    }
    
    // Score by DISTINCT name: contacts with multiple numbers (or synced from
    // several accounts) appear once per row, so the same person can occupy
    // both best and runner-up and collapse the margin to 0.00. The margin
    // guard exists to separate two different PEOPLE, not two rows of one.
    Contact? best;
    double bestScore = 0;
    double secondScore = 0;
    String bestKey = '';
    for (final c in _contacts) {
      final s = _phonetic(q).similarityTo(_phonetic(c.name));
      final key = _norm(c.name);
      if (s > bestScore) {
        if (key != bestKey) secondScore = bestScore;
        bestScore = s;
        best = c;
        bestKey = key;
      } else if (key != bestKey && s > secondScore) {
        secondScore = s;
      }
    }
    final margin = bestScore - secondScore;

    
   _log.d('📇 fuzzy top: "$q" (${_phonetic(q)}) → ${best?.name} '
        '(${bestScore.toStringAsFixed(2)}, margin ${margin.toStringAsFixed(2)})');
    if (best != null && bestScore >= _fuzzyThreshold && margin >= _fuzzyMargin) {
      _log.d('📇 fuzzy commit: "$q" → ${best.name}');
      return ContactMatch(best, isSure: false);
    }
    _log.w('📇 no confident match for "$q" '
        '(top ${bestScore.toStringAsFixed(2)}, '
        'runner-up ${secondScore.toStringAsFixed(2)})');
    return null;
  }
}