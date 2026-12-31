import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vani/services/safe_http.dart';

final _address = Uri.parse('https://api.vani.example/app/v1/me');

/// The app's client in front of a server that answers with [stream].
SafeHttp _server(Stream<List<int>> stream, [int status = 200]) => SafeHttp(
    client: MockClient.streaming(
        (_, __) async => http.StreamedResponse(stream, status)));

void main() {
  final fails = throwsA(isA<NoConnection>());

  test('sends JSON and reads the answer', () async {
    late http.Request sent;
    final client = SafeHttp(client: MockClient((request) async {
      sent = request;
      return http.Response('{"naam": "आशा"}', 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));
    final answer = await client.send('PUT', _address,
        headers: {'authorization': 'Bearer t'}, body: {'a': 'हाँ'});
    expect(answer.status, 200);
    expect(answer.body, {'naam': 'आशा'});
    expect(sent.method, 'PUT');
    expect(sent.headers['authorization'], 'Bearer t');
    expect(sent.headers['content-type'], 'application/json');
    expect(jsonDecode(utf8.decode(sent.bodyBytes)), {'a': 'हाँ'});
  });

  test('nothing is sent without encryption', () async {
    var sent = 0;
    final client = SafeHttp(client: MockClient((_) async {
      sent++;
      return http.Response('{}', 200);
    }));
    for (final address in ['http://api.vani.example/', 'ftp://x.example/']) {
      await expectLater(client.send('GET', Uri.parse(address)), fails);
    }
    expect(sent, 0);
  });

  test('a redirect is an answer, not a new request', () async {
    final sent = <http.BaseRequest>[];
    final client = SafeHttp(client: MockClient((request) async {
      sent.add(request);
      return http.Response('', 302, headers: {'location': 'https://x.example'});
    }));
    expect((await client.send('GET', _address)).status, 302);
    expect(sent.single.followRedirects, isFalse);
  });

  test('an answer that is too large is dropped', () async {
    const most = 64 * 1024;
    final largest = utf8.encode('{}'.padRight(most));
    expect((await _server(Stream.value(largest)).send('GET', _address)).status,
        200);

    // It stops reading, so an endless answer can't fill the memory.
    var parts = 0;
    final endless = Stream.periodic(Duration.zero, (_) {
      parts++;
      return List.filled(most ~/ 4, 32);
    });
    await expectLater(_server(endless).send('GET', _address), fails);
    expect(parts, 5);
  });

  test('anything but a JSON object is an empty answer', () async {
    for (final bytes in [
      <int>[],
      utf8.encode('<html>Bad gateway</html>'),
      utf8.encode('["a"]'),
      utf8.encode('null'),
      [0xff, 0xfe],
    ]) {
      final answer = await _server(Stream.value(bytes), 502)
          .send('GET', _address);
      expect(answer.status, 502);
      expect(answer.body, isEmpty);
    }
  });

  test('an error says nothing about the request', () async {
    final broken = SafeHttp(
        client: MockClient(
            (_) async => throw http.ClientException('token t', _address)));
    final cut = _server(Stream.error(http.ClientException('t', _address)));
    for (final client in [broken, cut]) {
      await expectLater(
          client.send('GET', _address, headers: {'authorization': 't'}),
          throwsA(isA<NoConnection>()
              .having((e) => '$e', 'text', 'NoConnection')));
    }
  });

  testWidgets('a server that never answers is given up', (tester) async {
    final silent = SafeHttp(
        client: MockClient((_) => Completer<http.Response>().future));
    // Starts to answer and then stops.
    final body = StreamController<List<int>>();
    addTearDown(body.close);
    for (final client in [silent, _server(body.stream)]) {
      Object? error;
      unawaited(client
          .send('GET', _address)
          .then<void>((_) {}, onError: (Object e) => error = e));
      await tester.pump(SafeHttp.timeout - const Duration(seconds: 1));
      expect(error, isNull);
      await tester.pump(const Duration(seconds: 1));
      // Closing the answer needs a moment of real time.
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(error, isA<NoConnection>());
    }
  });
}
