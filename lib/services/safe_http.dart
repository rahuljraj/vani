// lib/services/safe_http.dart
//
// The only way login tokens leave the phone. Encrypted connections only, no
// redirects (they could carry a token to another server), a time limit, and a
// limit on the size of the answer. Errors never hold an address, a token or
// what the server said, because errors end up in logs.

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// No internet, a broken connection, or no answer in time.
class NoConnection implements Exception {
  const NoConnection();
  @override
  String toString() => 'NoConnection';
}

class Answer {
  const Answer(this.status, this.body);
  final int status;

  /// Empty if the server sent anything other than a JSON object.
  final Map<String, dynamic> body;
}

class SafeHttp {
  SafeHttp({http.Client? client}) : _client = client ?? http.Client();

  static const timeout = Duration(seconds: 15);
  static const _mostBytes = 64 * 1024;

  final http.Client _client;

  /// Throws only [NoConnection].
  Future<Answer> send(String method, Uri uri,
      {Map<String, String> headers = const {},
      Map<String, Object?>? body}) async {
    if (!uri.isScheme('https')) throw const NoConnection();
    final request = http.Request(method, uri)
      ..followRedirects = false
      ..headers.addAll({'accept': 'application/json', ...headers});
    if (body != null) {
      request
        ..headers['content-type'] = 'application/json'
        ..bodyBytes = utf8.encode(jsonEncode(body));
    }

    final clock = Stopwatch()..start();
    final bytes = <int>[];
    final int status;
    try {
      final response = await _client.send(request).timeout(timeout);
      status = response.statusCode;
      await for (final part in response.stream.timeout(timeout)) {
        bytes.addAll(part);
        if (bytes.length > _mostBytes || clock.elapsed > timeout) {
          throw const NoConnection();
        }
      }
    } catch (_) {
      throw const NoConnection();
    }

    try {
      final json = jsonDecode(utf8.decode(bytes));
      if (json is Map<String, dynamic>) return Answer(status, json);
    } on FormatException {
      // Handled below.
    }
    return Answer(status, const {});
  }
}
