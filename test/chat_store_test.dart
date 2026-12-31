import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vani/services/chat_store.dart';
import 'package:vani/services/miss_log.dart';

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('vani_chats'));
  tearDown(() => folder.deleteSync(recursive: true));

  Future<ChatStore> open() async {
    final store = ChatStore(folder: folder);
    await store.load();
    return store;
  }

  test('keeps every line, and opens with the chat used last', () async {
    var store = await open();
    store.add('torch jalao', isUser: true);
    store.setKind('torch_toggle');
    store.add('Torch chalu "kar" rahi hoon', isUser: false);
    final first = store.current!;
    store.startNew();
    store.add('हेलो', isUser: true);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    store.open(first);
    store.add('torch band karo', isUser: true);

    store = await open();
    expect(store.chats, hasLength(2));
    expect(store.current!.title, 'torch jalao');
    expect(store.current!.kind, 'torch_toggle');
    expect([for (final l in store.current!.lines) l.isUser],
        [true, false, true]);
    expect(store.chats.last.title, 'हेलो');
    expect(store.chats.first.contains('BAND'), isTrue);
  });

  test('a damaged file does not hide the others', () async {
    final store = await open();
    store.add('torch jalao', isUser: true);
    File('${folder.path}/1.json').writeAsStringSync('{"id": 1, "lin');
    expect((await open()).chats, hasLength(1));
  });

  test('a problem that only VANI spoke of is not saved', () async {
    final store = await open();
    store.add('Mic nahi chala. Dobara dabaiye.', isUser: false);
    expect(store.current!.lines, hasLength(1));
    expect(store.chats, isEmpty);
    expect(folder.listSync(), isEmpty);
  });

  test('deleted chats are gone from the phone', () async {
    final store = await open();
    store.add('ek', isUser: true);
    store.startNew();
    store.add('do', isUser: true);
    store.delete(store.current!);
    expect(store.current, isNull);
    expect((await open()).chats.single.title, 'ek');
    File('${folder.path}/bad.json').writeAsStringSync('ek');
    store.deleteAll();
    expect(folder.listSync(), isEmpty);
  });

  test('the list of missed commands forgets them too', () async {
    SharedPreferences.setMockInitialValues({});
    await MissLog.instance.record('gaana gao');
    await MissLog.instance.record('chai banao');
    await MissLog.instance.forget(['gaana gao']);
    expect((await MissLog.instance.entries()).single.utterance, 'chai banao');
  });

  test('private words are shown but never saved', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await open();
    store.add('mera otp batao', isUser: true);
    expect(store.current!.lines, hasLength(1));
    expect(folder.listSync(), isEmpty);
    store.add('torch jalao', isUser: true);
    for (final said in [
      'papa ko message karo password hai kela',
      'code 48 21 hai',
      '9 8 7 6 5 par call karun?',
      'bank ka PIN',
      'ओटीपी भेजो',
    ]) {
      store.add(said, isUser: true);
      await MissLog.instance.record(said);
    }
    store.add('pinki ko 10 baje call karo', isUser: true);
    expect([for (final l in (await open()).current!.lines) l.text],
        ['torch jalao', 'pinki ko 10 baje call karo']);
    expect(await MissLog.instance.entries(), isEmpty);
  });
}
