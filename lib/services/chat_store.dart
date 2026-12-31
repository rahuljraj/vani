// lib/services/chat_store.dart
//
// The user's conversations with VANI, one small file each. They stay on this
// phone until the user deletes them, and backups are off for the whole app.
// Lines with an OTP, a password or bank details are never saved.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';
import 'package:path_provider/path_provider.dart';

import '../core/private_words.dart';

@immutable
class ChatLine {
  const ChatLine(this.text, {required this.isUser});
  final String text;
  final bool isUser;
}

class Chat {
  Chat(this.id, {required this.updated, this.kind = '', List<ChatLine>? lines})
      : lines = lines ?? [];

  final int id;
  DateTime updated;

  /// What the first command did, such as "phone_dial". For the icon.
  String kind;
  final List<ChatLine> lines;

  String get title => lines
      .firstWhere((l) => l.isUser, orElse: () => lines.first)
      .text;
  String get lastReply =>
      lines.lastWhere((l) => !l.isUser, orElse: () => lines.last).text;

  bool contains(String words) {
    final w = words.toLowerCase();
    return lines.any((l) => l.text.toLowerCase().contains(w));
  }
}

class ChatStore {
  /// [folder] is for tests. The app keeps chats in its own private folder.
  ChatStore({Directory? folder}) : _folder = folder;

  static ChatStore? _instance;
  static ChatStore get instance => _instance ??= ChatStore();

  @visibleForTesting
  static set instanceForTest(ChatStore? value) => _instance = value;

  final _log = Logger();
  Directory? _folder;
  Future<void>? _loading;
  final _chats = <Chat>[];

  /// New commands go here. Null until the first command, or after "Nayi baat".
  Chat? current;

  /// Newest first.
  List<Chat> get chats => List.unmodifiable(
      [..._chats]..sort((a, b) => b.updated.compareTo(a.updated)));

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final folder = _folder ??=
          Directory('${(await getApplicationSupportDirectory()).path}/chats');
      folder.createSync(recursive: true);
      for (final file in folder.listSync().whereType<File>()) {
        final chat = _read(file);
        if (chat != null) _chats.add(chat);
      }
    } catch (e) {
      _log.w('Chats could not be read: ${e.runtimeType}');
    }
    // A command may have come in while the files were being read.
    final early = current;
    if (early == null) {
      current = chats.firstOrNull;
    } else if (_chats.contains(early)) {
      _write(early);
    }
  }

  Chat? _read(File file) {
    if (!file.path.endsWith('.json')) return null;
    try {
      final data = jsonDecode(file.readAsStringSync()) as Map;
      final lines = [
        for (final l in data['lines'] as List)
          ChatLine((l as List)[1] as String, isUser: l[0] == 1),
      ];
      if (lines.isEmpty) return null;
      return Chat(
        data['id'] as int,
        updated: DateTime.fromMillisecondsSinceEpoch(data['updated'] as int),
        kind: data['kind'] as String,
        lines: lines,
      );
    } catch (e) {
      // One bad file must not hide the other chats.
      _log.w('A chat could not be read: ${e.runtimeType}');
      return null;
    }
  }

  void add(String text, {required bool isUser}) {
    final now = DateTime.now();
    var chat = current;
    if (chat == null) {
      final newest = _chats.fold(0, (id, c) => math.max(id, c.id));
      chat = current =
          Chat(math.max(now.millisecondsSinceEpoch, newest + 1), updated: now);
    }
    // Something only VANI said, such as a mic problem, is not worth keeping.
    if (isUser && !_chats.contains(chat)) _chats.add(chat);
    chat.lines.add(ChatLine(text, isUser: isUser));
    chat.updated = now;
    if (_chats.contains(chat)) _write(chat);
  }

  /// Remembers what the first command of the open chat did.
  void setKind(String kind) {
    final chat = current;
    if (chat == null || chat.kind.isNotEmpty || kind == 'none') return;
    chat.kind = kind;
    _write(chat);
  }

  /// The next command starts a new chat.
  void startNew() => current = null;

  void open(Chat chat) => current = chat;

  void delete(Chat chat) {
    _chats.remove(chat);
    if (current == chat) current = null;
    try {
      final file = _file(chat);
      if (file != null && file.existsSync()) file.deleteSync();
    } catch (e) {
      _log.w('A chat could not be deleted: ${e.runtimeType}');
    }
  }

  void deleteAll() {
    _chats.clear();
    current = null;
    try {
      // Also files that could not be read.
      _folder?.listSync().forEach((f) => f.deleteSync(recursive: true));
    } catch (e) {
      _log.w('Chats could not be deleted: ${e.runtimeType}');
    }
  }

  File? _file(Chat chat) =>
      _folder == null ? null : File('${_folder!.path}/${chat.id}.json');

  void _write(Chat chat) {
    final file = _file(chat);
    if (file == null) return; // Still loading. _load writes it.
    // Private lines stay on the screen until the app closes, and only there.
    final lines = [
      for (final l in chat.lines)
        if (!isPrivate(l.text)) l,
    ];
    if (!lines.any((l) => l.isUser)) return;
    try {
      // Written beside the old file first, so a crash can't lose the chat.
      final part = File('${file.path}.part')
        ..writeAsStringSync(
            jsonEncode({
              'id': chat.id,
              'updated': chat.updated.millisecondsSinceEpoch,
              'kind': chat.kind,
              'lines': [
                for (final l in lines) [l.isUser ? 1 : 0, l.text],
              ],
            }),
            flush: true);
      part.renameSync(file.path);
    } catch (e) {
      _log.w('A chat could not be saved: ${e.runtimeType}');
    }
  }
}
