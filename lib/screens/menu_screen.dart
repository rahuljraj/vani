// lib/screens/menu_screen.dart
//
// Everything that is not needed for a command.

import 'package:flutter/material.dart';

import '../services/chat_store.dart';
import 'chats_screen.dart';
import 'vani_widgets.dart';

class MenuScreen extends StatelessWidget {
  const MenuScreen({super.key, required this.onOpenChat});

  /// Goes back to the conversation. Null starts a new one.
  final void Function(Chat? chat) onOpenChat;

  @override
  Widget build(BuildContext context) => VaniPage(
        title: 'Menu',
        child: ListView(children: [
          VaniRow(
            icon: Icons.chat_bubble_rounded,
            title: 'Baatein',
            subtitle: 'Purani baatein dekhiye',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                  builder: (_) => ChatsScreen(onOpen: onOpenChat)),
            ),
          ),
          VaniRow(
            icon: Icons.group_rounded,
            title: 'Aapke log',
            subtitle: 'Ek tap mein call',
            onTap: () => Navigator.pushNamed(context, '/people'),
          ),
          VaniRow(
            icon: Icons.grid_view_rounded,
            title: 'Apps',
            subtitle: 'VANI kaunse apps chalati hai',
            onTap: () => Navigator.pushNamed(context, '/apps'),
          ),
        ]),
      );
}
