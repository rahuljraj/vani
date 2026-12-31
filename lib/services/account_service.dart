// lib/services/account_service.dart
//
// Who is logged in, and everything the app asks its server about the account.
//
// Google proves who the user is, Supabase turns that proof into a token, and
// VANI's server accepts the token. A token lasts about an hour and is replaced
// with the help of a second one, the refresh token. Neither is ever logged.
//
// Everything about an account is in one [_Session]. Logging out drops it, and
// an answer that arrives later finds that its session is gone and is ignored.
// So nothing of one account can reach the next one on the same phone.

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:logger/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/login_config.dart';
import 'chat_store.dart';
import 'google_login.dart';
import 'miss_log.dart';
import 'people.dart';
import 'permission_service.dart';
import 'safe_http.dart';
import 'token_box.dart';

/// How a request about the account ended.
enum Outcome {
  done,

  /// The user closed Google's window, or Google refused.
  cancelled,
  offline,

  /// The server has a problem. The user stays logged in.
  unavailable,

  /// The login has ended. The user must log in again.
  loggedOut,

  /// The account was deleted, or its deletion is still running.
  deleted,
}

/// What the user can allow. The names are the server's.
enum Consent {
  failedText('failed_text'),
  ai('ai');

  const Consent(this.kind);
  final String kind;
}

/// What the screens may know about the logged in user.
@immutable
class Account {
  const Account({
    required this.email,
    required this.name,
    required this.allowed,
    required this.hasAssistant,
  });
  final String email, name;
  final Set<Consent> allowed;

  /// The server's AI brain is switched on.
  final bool hasAssistant;
}

/// Ends a request early.
class _Stop implements Exception {
  const _Stop(this.outcome);
  final Outcome outcome;
}

class _Session {
  _Session({
    required this.access,
    required this.refresh,
    required this.expires,
    required this.email,
    required this.name,
    this.id = '',
    this.allowed = const {},
    this.hasAssistant = false,
    this.lastDay = '',
    List<String>? days,
  }) : days = days ?? [];

  /// From Supabase's answer to a login or a refresh. Null if it is not usable.
  static _Session? fromTokens(Map<String, dynamic> body, DateTime now) {
    final user = body['user'];
    final data = user is Map ? user['user_metadata'] : null;
    String text(Object? value) => value is String ? value : '';
    final access = text(body['access_token']);
    final refresh = text(body['refresh_token']);
    final seconds = body['expires_in'];
    if (access.isEmpty || refresh.isEmpty || seconds is! int) return null;
    return _Session(
      access: access,
      refresh: refresh,
      // A strange number must not break the date.
      expires: now.add(Duration(seconds: seconds.clamp(60, 7 * 24 * 3600))),
      email: user is Map ? text(user['email']) : '',
      name: data is Map ? text(data['full_name'] ?? data['name']) : '',
    );
  }

  factory _Session.fromJson(Map<String, dynamic> json) => _Session(
        access: json['access'] as String,
        refresh: json['refresh'] as String,
        expires: DateTime.fromMillisecondsSinceEpoch(json['expires'] as int),
        email: json['email'] as String,
        name: json['name'] as String,
        id: json['id'] as String,
        allowed: {
          for (final c in Consent.values)
            if ((json['allowed'] as List).contains(c.kind)) c,
        },
        hasAssistant: json['assistant'] as bool,
        lastDay: json['lastDay'] as String,
        days: [...(json['days'] as List).cast<String>()],
      )..isDeleting = json['deleting'] as bool;

  String access, refresh;
  DateTime expires;
  final String email, name;

  /// The account's ID on our server.
  String id;
  Set<Consent> allowed;
  bool hasAssistant;

  /// The newest day the server knows about, and days it must still hear of.
  String lastDay;
  final List<String> days;

  /// When the server last refused a day. A clock that is a little ahead is
  /// refused just after midnight, and right again soon.
  DateTime? refusedAt;
  bool isSendingDays = false;

  /// The user wants the account deleted, and the server may know already.
  bool isDeleting = false;

  /// The running refresh. A refresh token works once, so there is only one.
  Future<void>? refreshing;

  Map<String, Object?> toJson() => {
        'access': access,
        'refresh': refresh,
        'expires': expires.millisecondsSinceEpoch,
        'email': email,
        'name': name,
        'id': id,
        'allowed': [for (final c in allowed) c.kind],
        'assistant': hasAssistant,
        'lastDay': lastDay,
        'days': days,
        'deleting': isDeleting,
      };

  /// Takes over the server's answer about the account. False if it makes no
  /// sense.
  bool takeMe(Map<String, dynamic> me) {
    final id = me['id'];
    if (id is! String || id.isEmpty) return false;
    if (this.id.isNotEmpty && this.id != id) return false; // Someone else's.
    if (!takeConsents(me['consents'])) return false;
    this.id = id;
    hasAssistant = me['assistant_enabled'] == true;
    return true;
  }

  bool takeConsents(Object? consents) {
    if (consents is! Map) return false;
    allowed = {
      for (final c in Consent.values)
        if (consents[c.kind] case {'granted': true}) c,
    };
    return true;
  }
}

class AccountService {
  /// The app uses the defaults. Tests pass fakes.
  AccountService({
    this.config = LoginConfig.fromBuild,
    http.Client? client,
    GoogleLogin? google,
    TokenBox? box,
    DateTime Function()? now,
  })  : _http = SafeHttp(client: client),
        _google = google ?? GoogleLogin(),
        _box = box ?? TokenBox(),
        _now = now ?? DateTime.now;

  static AccountService? _instance;
  static AccountService get instance => _instance ??= AccountService();

  @visibleForTesting
  static set instanceForTest(AccountService? value) => _instance = value;

  /// Goes up when the words next to a consent change. The server keeps it, to
  /// know what the user said yes to. A draft until the final wording (T6).
  static const wordingVersion = 'draft-1';

  static const _leftKey = 'vani_logged_out';

  /// A new token is fetched when the old one has less time left than this.
  static const _spare = Duration(minutes: 1);

  /// Supabase's words for a login that can't go on. Anything else, such as a
  /// server error, must not log the user out.
  static const _ended = {
    'refresh_token_not_found',
    'refresh_token_already_used',
    'session_not_found',
    'session_expired',
    'user_not_found',
    'user_banned',
  };

  final LoginConfig config;
  final SafeHttp _http;
  final GoogleLogin _google;
  final TokenBox _box;
  final DateTime Function() _now;
  final _log = Logger();

  /// Null while nobody is logged in.
  final account = ValueNotifier<Account?>(null);

  /// This build has a login.
  bool get isAvailable => config.isComplete;

  String get _servers => '${config.apiUrl} ${config.supabaseUrl}';

  _Session? _session;
  Future<Outcome>? _deleting;
  Future<void>? _loading;
  Future<void> _writing = Future.value();
  int _attempt = 0; // Goes up when a login is started or given up.

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    if (!isAvailable) return;
    final String? text;
    try {
      if ((await SharedPreferences.getInstance()).getBool(_leftKey) == true) {
        return await _save(); // Deletes what log out could not.
      }
      text = await _box.read();
    } catch (e) {
      // It may work again the next time the app starts. A login that can't be
      // decrypted any more is deleted by the storage itself.
      _log.w('The login could not be read: ${e.runtimeType}');
      return;
    }
    if (text == null) return;
    try {
      final json = jsonDecode(text) as Map<String, dynamic>;
      if (json['servers'] == _servers) {
        _session = _Session.fromJson(json);
        return _show();
      }
      await _save(); // Tokens of other servers must not go to these.
    } catch (e) {
      _log.w('The saved login makes no sense: ${e.runtimeType}');
      await _save(); // Nobody is logged in, so this deletes it.
    }
  }

  // ── Log in and out ──────────────────────────────
  Future<Outcome> logIn() async {
    if (!isAvailable) return Outcome.unavailable;
    final attempt = ++_attempt;
    bool isGivenUp() => attempt != _attempt;
    await load();
    if (_session != null) return Outcome.done;
    if (isGivenUp()) return Outcome.cancelled;

    final random = Random.secure();
    final nonce =
        base64UrlEncode([for (var i = 0; i < 32; i++) random.nextInt(256)]);
    final _Session session;
    try {
      // Google signs the hash of the nonce. Supabase gets the nonce itself and
      // checks that the two belong together.
      final String? proof;
      try {
        proof = await _google.proof(
          clientId: config.googleClientId,
          nonce: sha256.convert(utf8.encode(nonce)).toString(),
        );
      } catch (e) {
        _log.w('Google login failed: ${e.runtimeType}');
        return Outcome.cancelled;
      }
      if (proof == null) return Outcome.cancelled;
      if (isGivenUp()) {
        await _forgetGoogle();
        return Outcome.cancelled;
      }

      final tokens = await _auth('/token', {'grant_type': 'id_token'},
          {'provider': 'google', 'id_token': proof, 'nonce': nonce});
      final made = tokens.status == 200
          ? _Session.fromTokens(tokens.body, _now())
          : null;
      if (made == null) {
        _log.w('Supabase refused the login: ${tokens.status}');
        await _forgetGoogle();
        return Outcome.unavailable;
      }
      session = made;
    } on NoConnection {
      await _forgetGoogle();
      return Outcome.offline;
    }

    // The first request creates the account. Without it nothing else works, so
    // it is part of the login.
    var outcome = Outcome.offline;
    try {
      if (!isGivenUp()) {
        final me = await _api('GET', '/me', session.access);
        outcome = switch (me.status) {
          200 when session.takeMe(me.body) => Outcome.done,
          410 when _isCode(me, _deleted) => Outcome.deleted,
          _ => Outcome.unavailable,
        };
      }
    } on NoConnection {
      // Still offline.
    }
    if (isGivenUp()) outcome = Outcome.cancelled;
    if (outcome != Outcome.done) {
      unawaited(_revoke(session));
      await _forgetGoogle();
      return outcome;
    }
    _session = session;
    _show();
    await _save();
    return Outcome.done;
  }

  /// "Baad mein" while a login is still running.
  void giveUp() => _attempt++;

  Future<void> logOut() async {
    await load();
    await _deleting; // Its answer decides what stays on the phone.
    final session = _session;
    if (session == null) return;
    await _end(session);
    unawaited(_revoke(session));
  }

  /// Deletes the account, here and on the server. The phone is cleared only
  /// once the server has agreed.
  Future<Outcome> deleteAccount() =>
      _deleting ??= _deleteAccount().whenComplete(() => _deleting = null);

  Future<Outcome> _deleteAccount() async {
    await load();
    final session = _session;
    // An earlier answer may have been lost. If the account is gone since then,
    // the login has ended too, and the server can't say so any more.
    final mayBeGone = session?.isDeleting ?? false;
    if (session != null && !mayBeGone) {
      session.isDeleting = true;
      await _save();
    }
    final outcome = await _ask('DELETE', '/me',
        use: (_, body) => body['status'] == 'pending');
    if (outcome == Outcome.done && session != null) {
      await clearPhone();
      await _end(session);
    } else if (outcome == Outcome.loggedOut && mayBeGone) {
      await clearPhone();
    }
    // Deleted before, perhaps from another phone.
    return outcome == Outcome.deleted ? Outcome.done : outcome;
  }

  // ── The account ─────────────────────────────────
  /// Asks the server for the newest state.
  Future<Outcome> refresh() async {
    await load();
    final before = _session?.allowed;
    return _ask('GET', '/me', use: (session, body) {
      // If the user changed a consent meanwhile, this answer is older.
      final newer = identical(session.allowed, before) ? null : session.allowed;
      if (!session.takeMe(body)) return false;
      if (newer != null) session.allowed = newer;
      return true;
    });
  }

  Future<Outcome> allow(Consent consent, {required bool isAllowed}) => _ask(
        'PUT',
        '/me/consents',
        body: {
          'kind': consent.kind,
          'granted': isAllowed,
          'wording_version': wordingVersion,
        },
        use: (session, body) => session.takeConsents(body['consents']),
      );

  /// Notes that VANI was used today, and tells the server when it can. Days
  /// without internet are sent later. A command must not wait for it. The
  /// answer tells whether the account was found to be deleted.
  Future<bool> markActive() async {
    await load();
    final session = _session;
    if (session == null) return false;
    final today = indianDay(_now());
    final refusedAt = session.refusedAt;
    final mayTry = refusedAt == null ||
        _now().difference(refusedAt).abs() >= const Duration(hours: 1);
    if (session.lastDay != today && mayTry && !session.days.contains(today)) {
      session.days.add(today);
      await _save();
    }
    if (session.isSendingDays) return false;
    session.isSendingDays = true;
    try {
      // The server takes today and the 7 days before.
      final oldest = indianDay(_now().subtract(const Duration(days: 7)));
      session.days.removeWhere((day) => day.compareTo(oldest) < 0);
      if (session.days.isEmpty) return false;
      final version = await PermissionService.instance.appVersion();
      while (session.days.isNotEmpty && identical(_session, session)) {
        final day = session.days.first;
        final (outcome, status) = await _askFor(session, 'POST', '/me/active',
            body: {'date': day, 'app_version': version},
            use: (_, body) => body['date'] == day);
        if (outcome == Outcome.done) {
          session.refusedAt = null;
          if (day.compareTo(session.lastDay) > 0) session.lastDay = day;
        } else if (status == 400) {
          // The date on this phone is wrong. Trying again won't help.
          session.refusedAt = _now();
        } else {
          return outcome == Outcome.deleted;
        }
        session.days.remove(day);
        if (identical(_session, session)) await _save();
      }
      return false;
    } finally {
      session.isSendingDays = false;
    }
  }

  /// The date in India, whatever the phone's time zone. India is 5:30 ahead.
  static String indianDay(DateTime time) => time
      .toUtc()
      .add(const Duration(hours: 5, minutes: 30))
      .toIso8601String()
      .substring(0, 10);

  /// The server's own words. Something between the phone and the server, such as
  /// a hotel's Wi-Fi, may answer with the same numbers.
  static const _refused = {'invalid_token', 'missing_token'};
  static const _deleted = {'account_deleted'};

  bool _isCode(Answer answer, Set<String> codes) {
    final error = answer.body['error'];
    return error is Map && codes.contains(error['code']);
  }

  // ── Requests ────────────────────────────────────
  Future<Outcome> _ask(
    String method,
    String path, {
    Map<String, Object?>? body,
    required bool Function(_Session session, Map<String, dynamic> body) use,
  }) async {
    await load();
    final session = _session;
    if (session == null) return Outcome.loggedOut;
    final (outcome, _) =
        await _askFor(session, method, path, body: body, use: use);
    if (outcome == Outcome.done && identical(_session, session)) {
      _show();
      await _save();
    }
    return outcome;
  }

  /// One request for [session]. [use] takes over the answer, unless the user
  /// has logged out meanwhile.
  Future<(Outcome, int)> _askFor(
    _Session session,
    String method,
    String path, {
    Map<String, Object?>? body,
    required bool Function(_Session session, Map<String, dynamic> body) use,
  }) async {
    try {
      var token = await _token(session);
      var answer = await _api(method, path, token, body);
      bool isRefused() => answer.status == 401 && _isCode(answer, _refused);
      if (isRefused()) {
        token = await _token(session, refused: token);
        answer = await _api(method, path, token, body);
      }
      if (!identical(_session, session)) return (Outcome.loggedOut, 0);
      final status = answer.status;
      if (isRefused()) {
        await _end(session);
        return (Outcome.loggedOut, status);
      }
      if (status == 410 && _isCode(answer, _deleted)) {
        await clearPhone();
        await _end(session);
        return (Outcome.deleted, status);
      }
      final isOk = status == 200 || status == 202;
      return isOk && use(session, answer.body)
          ? (Outcome.done, status)
          : (Outcome.unavailable, status);
    } on NoConnection {
      return (Outcome.offline, 0);
    } on _Stop catch (stop) {
      return (stop.outcome, 0);
    }
  }

  /// A token that should still work. [refused] is one the server didn't take.
  Future<String> _token(_Session session, {String? refused}) async {
    if (!identical(_session, session)) throw const _Stop(Outcome.loggedOut);
    final isGood = session.access != refused &&
        _now().isBefore(session.expires.subtract(_spare));
    if (!isGood) {
      await (session.refreshing ??=
          _refresh(session).whenComplete(() => session.refreshing = null));
    }
    return session.access;
  }

  Future<void> _refresh(_Session session) async {
    final answer = await _auth('/token', {'grant_type': 'refresh_token'},
        {'refresh_token': session.refresh});
    if (answer.status == 200) {
      final fresh = _Session.fromTokens(answer.body, _now());
      if (fresh == null) throw const _Stop(Outcome.unavailable);
      session
        ..access = fresh.access
        ..refresh = fresh.refresh
        ..expires = fresh.expires;
      if (!identical(_session, session)) {
        unawaited(_revoke(session)); // Logged out while this was running.
        throw const _Stop(Outcome.loggedOut);
      }
      return _save();
    }
    final code = answer.body['error_code'] ?? answer.body['code'];
    if (!_ended.contains(code)) throw const _Stop(Outcome.unavailable);
    await _end(session);
    throw const _Stop(Outcome.loggedOut);
  }

  Future<Answer> _api(String method, String path, String token,
          [Map<String, Object?>? body]) =>
      _http.send(method, config.api(path),
          headers: {'authorization': 'Bearer $token'}, body: body);

  Future<Answer> _auth(
          String path, Map<String, String> query, Map<String, Object?>? body,
          {String? token}) =>
      _http.send('POST', config.auth(path, query),
          headers: {
            'apikey': config.supabaseKey,
            if (token != null) 'authorization': 'Bearer $token',
          },
          body: body);

  // ── What is kept on the phone ───────────────────
  /// Ends [session] on this phone.
  Future<void> _end(_Session session) async {
    if (!identical(_session, session)) return;
    _session = null;
    _show();
    await _save();
    await _forgetGoogle();
  }

  /// Ends [session] at Supabase, so that its refresh token stops working.
  /// That needs a token that still works.
  Future<void> _revoke(_Session session) async {
    try {
      var access = session.access;
      if (!_now().isBefore(session.expires)) {
        final answer = await _auth('/token', {'grant_type': 'refresh_token'},
            {'refresh_token': session.refresh});
        final fresh = _Session.fromTokens(answer.body, _now());
        if (answer.status != 200 || fresh == null) return;
        access = fresh.access;
      }
      await _auth('/logout', {'scope': 'local'}, null, token: access);
    } on NoConnection {
      // The tokens are gone from this phone either way.
    }
  }

  Future<void> _forgetGoogle() async {
    try {
      await _google.forget();
    } catch (e) {
      _log.w('Google log out failed: ${e.runtimeType}');
    }
  }

  void _show() {
    final s = _session;
    account.value = s == null
        ? null
        : Account(
            email: s.email,
            name: s.name,
            allowed: Set.unmodifiable(s.allowed),
            hasAssistant: s.hasAssistant,
          );
  }

  /// Stores the session as it is when its turn comes, or deletes it if there
  /// is none. So a late write can never bring back a login that has ended.
  Future<void> _save() => _writing = _writing.then((_) async {
        final session = _session;
        try {
          session == null
              ? await _box.delete()
              : await _box.write(
                  jsonEncode({...session.toJson(), 'servers': _servers}));
          await _markLeft(false);
        } catch (e) {
          _log.w('The login could not be saved: ${e.runtimeType}');
          if (session == null) await _markLeft(true);
        }
      });

  /// Remembers that the user has logged out while the encrypted storage could
  /// not delete the login, so that it doesn't come back.
  Future<void> _markLeft(bool isLeft) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (isLeft) {
        await prefs.setBool(_leftKey, true);
      } else if (prefs.containsKey(_leftKey)) {
        await prefs.remove(_leftKey);
      }
    } catch (e) {
      _log.w('The log out could not be noted: ${e.runtimeType}');
    }
  }

  /// Deletes what VANI knows about the user from this phone.
  Future<void> clearPhone() async {
    try {
      await ChatStore.instance.load(); // It must know where the chats are.
      ChatStore.instance.deleteAll();
      await MissLog.instance.clear();
      await People.instance.clear();
    } catch (e) {
      _log.e('The phone could not be cleared: ${e.runtimeType}');
    }
  }
}
