// lib/screens/menu_screen.dart
//
// Everything that is not needed for a command.

import 'package:flutter/material.dart';

import '../core/words.dart';
import '../services/account_service.dart';
import '../services/chat_store.dart';
import 'account_screen.dart';
import 'chats_screen.dart';
import 'language_screen.dart';
import 'vani_widgets.dart';

class MenuScreen extends StatelessWidget {
  const MenuScreen({super.key, required this.onOpenChat});

  /// Goes back to the conversation. Null starts a new one.
  final void Function(Chat? chat) onOpenChat;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<VaniLanguage>(
        valueListenable: Words.language,
        builder: (context, language, _) => _buildMenu(context, language),
      );

  Widget _buildMenu(BuildContext context, VaniLanguage language) => VaniPage(
        title: 'Menu',
        child: ListView(padding: const EdgeInsets.only(bottom: 10), children: [
          VaniRow(
            icon: Icons.chat_bubble_rounded,
            title: tr('Baatein', 'Chats'),
            subtitle: tr('Purani baatein dekhiye', 'See your old chats'),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                  builder: (_) => ChatsScreen(onOpen: onOpenChat)),
            ),
          ),
          VaniRow(
            icon: Icons.group_rounded,
            title: tr('Aapke log', 'Your people'),
            subtitle: tr('Ek tap mein call', 'Call with one tap'),
            onTap: () => Navigator.pushNamed(context, '/people'),
          ),
          VaniRow(
            icon: Icons.grid_view_rounded,
            title: 'Apps',
            subtitle: tr('VANI ke kaam ke apps', 'Apps VANI can use'),
            onTap: () => Navigator.pushNamed(context, '/apps'),
          ),
          VaniRow(
            icon: Icons.translate_rounded,
            title: tr('Bhasha', 'Language'),
            subtitle: language.label,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const LanguageScreen()),
            ),
          ),
          if (AccountService.instance.isAvailable)
            ValueListenableBuilder<Account?>(
              valueListenable: AccountService.instance.account,
              builder: (_, account, __) => VaniRow(
                icon: Icons.account_circle_rounded,
                title: 'Account',
                subtitle: account?.email ??
                    tr('Login nahi hai', 'Not logged in'),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                      builder: (_) => const AccountScreen()),
                ),
              ),
            ),
        ]),
      );
}
