// lib/screens/chats_screen.dart
//
// "Baatein": the saved conversations. Open one, search in them, or delete them.

import 'package:flutter/material.dart';

import '../core/vani_look.dart';
import '../services/chat_store.dart';
import '../services/miss_log.dart';
import 'vani_widgets.dart';

class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key, required this.onOpen});

  /// Goes back to the conversation. Null starts a new one.
  final void Function(Chat? chat) onOpen;

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  final _store = ChatStore.instance;
  String _search = '';

  @override
  void initState() {
    super.initState();
    _store.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _delete(Chat chat) async {
    if (!await confirmDelete(context, 'Ye baat hatayein?',
        '"${chat.title}"\nYe wapas nahi aayegi.')) {
      return;
    }
    _store.delete(chat);
    // The list of what VANI missed must not keep the words either.
    await MissLog.instance
        .forget([for (final l in chat.lines) if (l.isUser) l.text]);
    if (mounted) setState(() {});
  }

  Future<void> _deleteAll() async {
    if (!await confirmDelete(context, 'Sab baatein hatayein?',
        'Saari purani baatein hat jayengi. Ye wapas nahi aayengi.')) {
      return;
    }
    _store.deleteAll();
    await MissLog.instance.clear();
    if (mounted) setState(() {});
  }

  static String _day(DateTime time) {
    final now = DateTime.now();
    final days = DateTime.utc(now.year, now.month, now.day)
        .difference(DateTime.utc(time.year, time.month, time.day))
        .inDays;
    return days <= 0 ? 'Aaj' : days == 1 ? 'Kal' : 'Pehle';
  }

  static IconData _icon(String kind) => switch (kind) {
        'phone_dial' => Icons.call_rounded,
        'whatsapp_open' => Icons.chat_rounded,
        'torch_toggle' => Icons.lightbulb_rounded,
        'youtube_search' => Icons.music_note_rounded,
        'app_launch' => Icons.grid_view_rounded,
        _ when kind.startsWith('maps') => Icons.place_rounded,
        _ when kind.endsWith('_search') ||
              kind == 'app_search_deeplink' ||
              kind == 'disambiguate' =>
          Icons.shopping_basket_rounded,
        _ => Icons.chat_bubble_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final look = VaniLook.of(context);
    final words = _search.trim();
    final all = _store.chats;
    final chats = [for (final c in all) if (c.contains(words)) c];
    return VaniPage(
      title: 'Baatein',
      trailing: NewChatButton(onTap: () => widget.onOpen(null)),
      child: Column(children: [
        SearchBox('Purani baat dhundhiye',
            onChanged: (text) => setState(() => _search = text)),
        const SizedBox(height: 12),
        Expanded(
          child: ListView.builder(
            itemCount: chats.length + 1,
            itemBuilder: (_, i) {
              if (i == chats.length) {
                return _buildEnd(look,
                    hasChats: all.isNotEmpty, found: chats.isNotEmpty);
              }
              final chat = chats[i];
              final day = _day(chat.updated);
              return Column(
                key: ValueKey(chat.id),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (i == 0 || _day(chats[i - 1].updated) != day)
                    SectionTitle(day),
                  VaniRow(
                    icon: _icon(chat.kind),
                    title: chat.title,
                    subtitle: chat.lastReply,
                    isOn: chat == _store.current,
                    onTap: () => widget.onOpen(chat),
                    trailing: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: IconButton(
                        tooltip: 'Hatayein',
                        constraints:
                            const BoxConstraints(minWidth: 48, minHeight: 48),
                        onPressed: () => _delete(chat),
                        icon: Icon(Icons.delete_outline_rounded,
                            color: look.softText, size: 26),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _buildEnd(VaniLook look,
      {required bool hasChats, required bool found}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 24),
      child: Column(children: [
        Text(
          !hasChats
              ? 'Abhi koi purani baat nahi hai.'
              : !found
                  ? 'Aisi koi baat nahi mili.'
                  : 'Baatein isi phone mein save hain, jab tak aap na hatayein.',
          textAlign: TextAlign.center,
          style: TextStyle(color: look.softText, fontSize: 18, height: 1.35),
        ),
        if (hasChats && _search.trim().isEmpty)
          TextButton(
            onPressed: _deleteAll,
            child: Text('Sab baatein hatayein',
                style: TextStyle(
                    color: look.danger,
                    fontSize: 18,
                    fontWeight: FontWeight.w700)),
          ),
      ]),
    );
  }
}
