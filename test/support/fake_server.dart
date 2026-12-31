// A pretend Supabase and VANI server, with pretend versions of Google's window
// and the phone's encrypted storage. Nothing here reaches the internet. It
// needs no test package, so a demo app can use it too.

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vani/core/login_config.dart';
import 'package:vani/services/account_service.dart';
import 'package:vani/services/google_login.dart';
import 'package:vani/services/token_box.dart';

/// What the server keeps about one user.
class FakeAccount {
  FakeAccount(this.id, this.createdAt);
  final String id;
  final DateTime createdAt;
  final consents = <String, Map<String, Object?>?>{
    'failed_text': null,
    'ai': null,
  };

  /// Day to app version.
  final activeDays = <String, String>{};
}

/// One login at Supabase.
class _Login {
  _Login(this.person);
  final String person;
  String access = '', refresh = '';
  bool isOpen = true;
}

class FakeServer {
  FakeServer({DateTime Function()? now}) : now = now ?? DateTime.now;

  static const config = LoginConfig(
    apiUrl: 'https://api.vani.example',
    supabaseUrl: 'https://login.vani.example',
    supabaseKey: 'sb_publishable_test',
    googleClientId: 'made-up.apps.googleusercontent.com',
  );

  /// The server's clock, which may differ from the phone's.
  DateTime Function() now;

  late final http.Client client = MockClient.streaming(_receive);

  bool offline = false;

  /// Every answer takes this long.
  Duration delay = Duration.zero;

  /// VANI's server, or Supabase, answers everything with this status.
  int? failWith, failLoginWith;

  /// Sent with those two instead of an error in JSON.
  String? failText;

  /// VANI's server takes no token at all, not even a new one.
  bool refuseTokens = false;

  /// The AI brain is switched on.
  bool hasAssistant = false;

  /// By the person in Google's proof. Filled by the first GET /me.
  final accounts = <String, FakeAccount>{};

  /// People whose account is being deleted.
  final deleting = <String>{};

  /// Such as "GET /me" or "POST /token refresh_token".
  final requests = <String>[];

  /// Requests that a correct app never sends.
  final mistakes = <String>[];

  /// Unhashed, as Supabase got them.
  final nonces = <String>[];

  /// Everything that must never be printed.
  final secrets = <String>{};

  final _logins = <_Login>[];
  final _expired = <String>{};
  final _held = <String, Completer<void>>{};
  int _count = 0;

  /// The people who are logged in at Supabase.
  List<String> get loggedIn => [
        for (final l in _logins)
          if (l.isOpen) l.person,
      ];

  int count(String request) => requests.where((r) => r == request).length;

  /// The answer to the next such request is worked out at once, but sent only
  /// after the result completes.
  Completer<void> hold(String request) => _held[request] = Completer<void>();

  /// Access tokens given out so far stop working. The phone can't know.
  void expireTokens() => _expired.addAll(_logins.map((l) => l.access));

  /// Ends every login at Supabase, so that no refresh token works.
  void endLogins() {
    for (final l in _logins) {
      l.isOpen = false;
    }
  }

  Future<http.StreamedResponse> _receive(
      http.BaseRequest request, http.ByteStream bytes) async {
    final text = await bytes.bytesToString();
    final isLogin = request.url.origin == config.supabaseUrl;
    final path = request.url.path.replaceFirst(RegExp('^/(app|auth)/v1'), '');
    final grant = request.url.queryParameters['grant_type'];
    final name = '${request.method} $path${grant == null ? '' : ' $grant'}';
    if (offline) throw http.ClientException('No internet', request.url);
    requests.add(name);
    if (request.followRedirects) mistakes.add('$name follows redirects');

    final fail = isLogin ? failLoginWith : failWith;
    final int status;
    final Object? answer;
    if (fail != null) {
      (status, answer) = (
        fail,
        failText ??
            (isLogin
                ? _loginError(fail, 'unexpected_failure').$2
                : _error(
                    fail,
                    const {401: 'invalid_token', 410: 'account_deleted'}[fail] ??
                        'made_up').$2)
      );
    } else {
      final Object? body;
      try {
        body = text.isEmpty ? null : jsonDecode(text);
      } on FormatException {
        mistakes.add('$name without JSON');
        return _send(400, null);
      }
      if (body != null &&
          request.headers['content-type'] != 'application/json') {
        mistakes.add('$name without a content type');
      }
      (status, answer) = isLogin
          ? _supabase(request, name, body)
          : request.url.origin == config.apiUrl
              ? _vani(request, name, body)
              : _mistake(name, _error(404, 'not_found'));
    }
    final response = _send(status, answer);
    await _held.remove(name)?.future;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return response;
  }

  http.StreamedResponse _send(int status, Object? answer) {
    final text = switch (answer) {
      null => '',
      String() => answer,
      _ => jsonEncode(answer),
    };
    return http.StreamedResponse(Stream.value(utf8.encode(text)), status,
        headers: {if (status == 302) 'location': 'https://other.example/'});
  }

  (int, Object?) _mistake(String what, (int, Object?) answer) {
    mistakes.add(what);
    return answer;
  }

  /// The body has these keys and no others.
  bool _has(Object? body, Set<String> keys) =>
      body is Map && body.length == keys.length && keys.every(body.containsKey);

  String? _bearer(http.BaseRequest request) {
    final value = request.headers['authorization'] ?? '';
    return value.startsWith('Bearer ') ? value.substring(7) : null;
  }

  // ── Supabase ────────────────────────────────────
  (int, Object?) _loginError(int status, String code) =>
      (status, {'code': status, 'error_code': code, 'msg': 'Made up: $code'});

  (int, Object?) _supabase(
      http.BaseRequest request, String name, Object? body) {
    if (request.headers['apikey'] != config.supabaseKey) {
      return _mistake('$name without the key',
          (401, {'message': 'No API key found in request'}));
    }
    switch (name) {
      case 'POST /token id_token':
        if (!_has(body, {'provider', 'id_token', 'nonce'})) break;
        body as Map;
        final nonce = body['nonce'] as String;
        final proof = FakeGoogle.open(body['id_token'] as String);
        nonces.add(nonce);
        secrets.addAll([nonce, body['id_token'] as String, proof['email']!]);
        if (body['provider'] != 'google' ||
            proof['nonce'] != sha256.convert(utf8.encode(nonce)).toString()) {
          return _mistake(
              '$name with a wrong nonce', _loginError(400, 'bad_jwt'));
        }
        final login = _Login(proof['person']!);
        _logins.add(login);
        return (200, _newTokens(login));
      case 'POST /token refresh_token':
        if (!_has(body, {'refresh_token'})) break;
        final old = (body as Map)['refresh_token'];
        final login =
            _logins.where((l) => l.isOpen && l.refresh == old).firstOrNull;
        return login == null
            ? _loginError(400, 'refresh_token_not_found')
            : (200, _newTokens(login));
      case 'POST /logout':
        if (request.url.queryParameters['scope'] != 'local') break;
        final token = _bearer(request);
        final login = _logins
            .where((l) => l.isOpen && l.access == token)
            .firstOrNull;
        if (login == null || _expired.contains(token)) {
          return _loginError(403, 'session_not_found');
        }
        login.isOpen = false;
        return (204, null);
    }
    return _mistake('$name in a wrong form', _loginError(400, 'bad_json'));
  }

  /// Both old tokens of [login] are replaced.
  Map<String, Object?> _newTokens(_Login login) {
    _count++;
    login
      ..access = 'eyJhead.access$_count.sign'
      ..refresh = 'refresh$_count';
    secrets.addAll([login.access, login.refresh]);
    return {
      'access_token': login.access,
      'token_type': 'bearer',
      'expires_in': 3600,
      'refresh_token': login.refresh,
      'user': {
        'id': 'user-${login.person}',
        'email': FakeGoogle.emailOf(login.person),
        'user_metadata': {'full_name': FakeGoogle.nameOf(login.person)},
      },
    };
  }

  // ── VANI's server ───────────────────────────────
  (int, Object?) _error(int status, String code) => (
        status,
        {
          'error': {'code': code, 'message': 'Made up: $code'}
        }
      );

  (int, Object?) _vani(http.BaseRequest request, String name, Object? body) {
    // Like the real one, it doesn't know of a log out until the token expires.
    final token = _bearer(request);
    if (token == null) {
      return _mistake('$name without a token', _error(401, 'missing_token'));
    }
    final person =
        _logins.where((l) => l.access == token).firstOrNull?.person;
    if (person == null || refuseTokens || _expired.contains(token)) {
      return _error(401, 'invalid_token');
    }
    if (deleting.contains(person) && name != 'DELETE /me') {
      return _error(410, 'account_deleted');
    }
    if (name == 'GET /me') {
      final account = accounts.putIfAbsent(
          person, () => FakeAccount('account-$person', now().toUtc()));
      return (
        200,
        {
          'id': account.id,
          'consents': account.consents,
          'created_at': account.createdAt.toIso8601String(),
          'assistant_enabled': hasAssistant,
        }
      );
    }
    if (name == 'DELETE /me' && (body == null || _has(body, {}))) {
      accounts.remove(person);
      deleting.add(person);
      return (202, {'status': 'pending'});
    }

    final account = accounts[person];
    final wrong = _error(400, 'invalid_request');
    final version = RegExp(r'^[A-Za-z0-9._+-]{1,32}$');
    switch (name) {
      case 'POST /me/active' when _has(body, {'date', 'app_version'}):
        final {'date': date, 'app_version': app} = body as Map;
        if (date is! String || app is! String || !version.hasMatch(app)) break;
        final days = [
          for (var i = 0; i <= 7; i++)
            AccountService.indianDay(now().subtract(Duration(days: i))),
        ];
        if (!days.contains(date)) return _error(400, 'date_out_of_range');
        if (account == null) {
          return _mistake('$name too early', _error(409, 'account_required'));
        }
        account.activeDays.putIfAbsent(date, () => app);
        return (200, {'date': date});
      case 'PUT /me/consents'
          when _has(body, {'kind', 'granted', 'wording_version'}):
        final {'kind': kind, 'granted': granted, 'wording_version': wording} =
            body as Map;
        if (!const ['failed_text', 'ai'].contains(kind) ||
            granted is! bool ||
            wording is! String ||
            wording.contains('+') ||
            !version.hasMatch(wording)) {
          break;
        }
        if (account == null) {
          return _mistake('$name too early', _error(409, 'account_required'));
        }
        account.consents[kind as String] = {
          'granted': granted,
          'wording_version': wording,
          'at': now().toUtc().toIso8601String(),
        };
        return (200, {'consents': account.consents});
    }
    return _mistake('$name in a wrong form', wrong);
  }
}

/// Google's window, in which [person] is chosen.
class FakeGoogle implements GoogleLogin {
  String person = 'asha';

  /// The user closes the window.
  bool cancels = false;

  /// Something goes wrong that the app does not expect.
  bool breaks = false;

  /// Keeps the window open until it completes.
  Completer<void>? gate;

  /// What the app asked Google to sign.
  final hashes = <String>[];
  int forgotten = 0;

  static String emailOf(String person) => '$person@mail.example';
  static String nameOf(String person) =>
      '${person[0].toUpperCase()}${person.substring(1)} Kumar';

  /// What is inside a proof.
  static Map<String, String> open(String proof) =>
      (jsonDecode(utf8.decode(base64Url.decode(proof))) as Map)
          .cast<String, String>();

  @override
  Future<String?> proof(
      {required String clientId, required String nonce}) async {
    hashes.add(nonce);
    await gate?.future;
    if (breaks) throw StateError('Made up: ${emailOf(person)}');
    if (cancels) return null;
    return base64Url.encode(utf8.encode(jsonEncode(
        {'person': person, 'email': emailOf(person), 'nonce': nonce})));
  }

  @override
  Future<void> forget() async {
    forgotten++;
    if (breaks) throw StateError('Made up: ${emailOf(person)}');
  }
}

/// The encrypted storage. [text] is what is on the phone.
class FakeBox implements TokenBox {
  String? text;
  bool breaks = false;

  /// Holds back every write until it completes.
  Completer<void>? gate;

  void _check() {
    if (breaks) throw StateError('Made up: $text');
  }

  @override
  Future<String?> read() async {
    _check();
    return text;
  }

  @override
  Future<void> write(String text) async {
    await gate?.future;
    _check();
    this.text = text;
  }

  @override
  Future<void> delete() async {
    _check();
    text = null;
  }
}
