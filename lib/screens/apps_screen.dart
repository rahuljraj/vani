// lib/screens/apps_screen.dart
//
// The apps VANI can work with, and something to say for each.

import 'package:flutter/material.dart';

import '../core/constants.dart';
import '../core/vani_look.dart';
import '../services/permission_service.dart';
import 'vani_widgets.dart';

/// What VANI really does today. Zomato only opens: it has no search link.
const vaniApps = [
  (icon: Icons.place_rounded, name: 'Google Maps', package: VaniPackages.maps,
      say: 'Station ka rasta dikhao'),
  (icon: Icons.chat_rounded, name: 'WhatsApp', package: VaniPackages.whatsapp,
      say: 'Mummy ko message karo'),
  (icon: Icons.play_circle_rounded, name: 'YouTube',
      package: VaniPackages.youtube, say: 'YouTube pe bhajan chalao'),
  (icon: Icons.shopping_basket_rounded, name: 'Blinkit',
      package: VaniPackages.blinkit, say: 'Blinkit pe doodh dhundho'),
  (icon: Icons.restaurant_rounded, name: 'Swiggy',
      package: VaniPackages.swiggy, say: 'Swiggy pe biryani dhundho'),
  (icon: Icons.shopping_bag_rounded, name: 'Amazon',
      package: VaniPackages.amazon, say: 'Amazon pe charger dhundho'),
  (icon: Icons.restaurant_menu_rounded, name: 'Zomato',
      package: VaniPackages.zomato, say: 'Zomato kholo'),
];

class AppsScreen extends StatefulWidget {
  const AppsScreen({super.key});

  @override
  State<AppsScreen> createState() => _AppsScreenState();
}

class _AppsScreenState extends State<AppsScreen> {
  /// Null while checking.
  Set<String>? _installed;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final found = await Future.wait([
      for (final app in vaniApps)
        PermissionService.instance.isAppInstalled(app.package),
    ]);
    if (!mounted) return;
    setState(() => _installed = {
          for (final (i, app) in vaniApps.indexed)
            if (found[i]) app.package,
        });
  }

  @override
  Widget build(BuildContext context) {
    final look = VaniLook.of(context);
    final installed = _installed;
    return VaniPage(
      title: 'Apps',
      child: installed == null
          ? Center(child: CircularProgressIndicator(color: look.main))
          : ListView(children: [
              for (final isHere in [true, false]) ...[
                if (vaniApps.any(
                    (a) => installed.contains(a.package) == isHere))
                  SectionTitle(isHere
                      ? 'VANI in apps mein kaam karti hai'
                      : 'Phone mein nahi hain'),
                for (final app in vaniApps)
                  if (installed.contains(app.package) == isHere)
                    _buildApp(look, app.icon, app.name, app.say),
              ],
              const SizedBox(height: 8),
              // For testers, to show what VANI missed. It stays on the phone.
              TextButton.icon(
                onPressed: () => Navigator.pushNamed(context, '/misslog'),
                icon: Icon(Icons.history_rounded, color: look.softText),
                label: Text('Jo VANI nahi samjhi',
                    style: TextStyle(color: look.softText, fontSize: 17)),
              ),
            ]),
    );
  }

  Widget _buildApp(VaniLook look, IconData icon, String name, String say) =>
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: look.panel,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(children: [
          Icon(icon, color: look.main, size: 30),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    style: TextStyle(
                        color: look.text,
                        fontSize: 21,
                        fontWeight: FontWeight.w700)),
                Text('"$say"',
                    style: TextStyle(color: look.softText, fontSize: 17)),
              ],
            ),
          ),
        ]),
      );
}
