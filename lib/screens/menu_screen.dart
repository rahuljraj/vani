// lib/screens/menu_screen.dart
//
// Everything that is not needed for a command.

import 'package:flutter/material.dart';

import 'vani_widgets.dart';

class MenuScreen extends StatelessWidget {
  const MenuScreen({super.key});

  @override
  Widget build(BuildContext context) => VaniPage(
        title: 'Menu',
        child: ListView(children: [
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
