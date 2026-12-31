// lib/screens/miss_log_screen.dart
//
// What VANI could not understand, so that a tester can show it to us. It stays
// on the phone: the copy button only puts the text on the clipboard.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/words.dart';
import '../core/vani_look.dart';
import '../services/miss_log.dart';
import 'vani_widgets.dart';

class MissLogScreen extends StatefulWidget {
  const MissLogScreen({super.key});

  @override
  State<MissLogScreen> createState() => _MissLogScreenState();
}

class _MissLogScreenState extends State<MissLogScreen> {
  /// Null while loading.
  List<MissEntry>? _entries;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await MissLog.instance.entries();
    if (mounted) setState(() => _entries = list);
  }

  Future<void> _copy() async {
    final text = await MissLog.instance.asText();
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    final look = VaniLook.of(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        tr('Copy ho gaya. Ab kisi ko bhej sakte hain.',
            'Copied. You can send it to someone now.'),
        style: TextStyle(color: look.background, fontSize: 18),
      ),
      backgroundColor: look.text,
      duration: const Duration(seconds: 2),
    ));
  }

  Future<void> _clear() async {
    if (!await confirmDelete(
        context,
        tr('Ye list hatayein?', 'Delete this list?'),
        tr('Saare commands hat jayenge. Ye wapas nahi aayenge.',
            'All commands will be deleted. They can\'t be brought back.'))) {
      return;
    }
    await MissLog.instance.clear();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final look = VaniLook.of(context);
    final entries = _entries;
    return VaniPage(
      title: tr('Jo nahi samjhi', 'Not understood'),
      child: entries == null
          ? Center(child: CircularProgressIndicator(color: look.main))
          : ListView(
              padding: const EdgeInsets.only(bottom: 20),
              children: [
                Text(
                  entries.isEmpty
                      ? tr('Abhi tak koi command miss nahi hui. Jab VANI kisi baat ko samajh nahi paayegi, woh yahan dikhegi.',
                          'No commands were missed so far. When VANI doesn\'t understand something, it appears here.')
                      : tr('VANI ye baatein nahi samjhi. Ye list isi phone mein hai.',
                          'VANI didn\'t understand these. This list stays on your phone.'),
                  style: TextStyle(
                      color: look.softText, fontSize: 18, height: 1.4),
                ),
                const SizedBox(height: 16),
                for (final e in entries) _buildEntry(look, e),
                if (entries.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(
                      child: VaniButton(
                        label: 'Copy',
                        icon: Icons.copy_rounded,
                        color: look.background,
                        onColor: look.text,
                        border: look.line,
                        height: 60,
                        fontSize: 19,
                        onTap: _copy,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: VaniButton(
                        label: tr('Hatayein', 'Delete'),
                        icon: Icons.delete_outline_rounded,
                        color: look.background,
                        onColor: look.danger,
                        border: look.line,
                        height: 60,
                        fontSize: 19,
                        onTap: _clear,
                      ),
                    ),
                  ]),
                ],
              ],
            ),
    );
  }

  Widget _buildEntry(VaniLook look, MissEntry e) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: look.panel,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(e.utterance,
                style: TextStyle(
                    color: look.text,
                    fontSize: 20,
                    height: 1.25,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(_formatTime(e.at),
                style: TextStyle(color: look.softText, fontSize: 17)),
          ],
        ),
      );

  // YYYY-MM-DD HH:MM, the same in every language.
  static String _formatTime(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)}  '
        '${two(t.hour)}:${two(t.minute)}';
  }
}
