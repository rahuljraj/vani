// lib/screens/miss_log_screen.dart
//
// Viewer for MissLog — the utterances FastIntentEngine could not route.
// This screen exists so a beta tester can SHOW the founder what VANI
// missed. It reads the on-device log only. Nothing here uploads: the
// copy button puts text on the clipboard, and the tester decides what
// to do with it. Retrieval stays manual and user-initiated.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/words.dart';
import '../core/vani_look.dart';
import '../services/miss_log.dart';

class MissLogScreen extends StatefulWidget {
  const MissLogScreen({super.key});

  @override
  State<MissLogScreen> createState() => _MissLogScreenState();
}

class _MissLogScreenState extends State<MissLogScreen> {
  VaniLook get look => VaniLook.of(context);


  List<MissEntry> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await MissLog.instance.entries();
    if (mounted) {
      setState(() {
        _entries = list;
        _loading = false;
      });
    }
  }

  Future<void> _copy() async {
    final text = await MissLog.instance.asText();
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(tr('Log copied — ab kisi ko bhej sakte hain.',
            'Log copied. You can send it to someone now.')),
        backgroundColor: look.panel,
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: look.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        title: Text(
          'Clear log?',
          style: TextStyle(
            color:      look.text,
            fontSize:   17,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          tr('Saare commands delete ho jayenge. Ye wapas nahi aayenge.',
              'All commands will be deleted. They can\'t be brought back.'),
          style: TextStyle(
            color:    look.softText,
            fontSize: 17,
            height:   1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              tr('Rehne do', 'Keep'),
              style: TextStyle(color: look.softText),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Clear',
              style: TextStyle(
                color:      look.danger,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );

    if (ok == true) {
      await MissLog.instance.clear();
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: look.background,
      appBar: AppBar(
        backgroundColor: look.background,
        elevation:       0,
        leading: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Icon(Icons.arrow_back_ios_rounded,
            color: look.softText, size: 20),
        ),
        title: Text(
          'Missed Commands',
          style: TextStyle(
            color:      look.text,
            fontSize:   18,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          if (_entries.isNotEmpty) ...[
            IconButton(
              onPressed: _copy,
              tooltip: 'Copy',
              icon: Icon(Icons.copy_rounded,
                color: look.softText, size: 20),
            ),
            IconButton(
              onPressed: _confirmClear,
              tooltip: 'Clear',
              icon: Icon(Icons.delete_outline_rounded,
                color: look.softText, size: 20),
            ),
          ],
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: look.line),
        ),
      ),

      body: _loading
        ? Center(
            child: CircularProgressIndicator(color: look.main),
          )
        : _entries.isEmpty
          ? _emptyState()
          : _list(),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_outline_rounded,
              color: look.main, size: 48),
            SizedBox(height: 16),
            Text(
              tr('Abhi tak koi command miss nahi hui.',
                  'No commands were missed so far.'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color:    look.softText,
                fontSize: 18,
                height:   1.4,
              ),
            ),
            SizedBox(height: 8),
            Text(
              tr('Jab VANI kisi baat ko samajh nahi paayegi,\nwoh yahan dikhegi.',
                  'When VANI doesn\'t understand something,\nit appears here.'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color:    look.softText,
                fontSize: 16,
                height:   1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list() {
    return Column(
      children: [
        _header(),
        Expanded(
          child: ListView.separated(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 32),
            itemCount: _entries.length,
            separatorBuilder: (_, __) => SizedBox(height: 8),
            itemBuilder: (_, i) => _tile(_entries[i]),
          ),
        ),
      ],
    );
  }

  Widget _header() {
    final n = _entries.length;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 12),
      child: Row(
        children: [
          Text(
            n == 1 ? '1 missed command' : '$n missed commands',
            style: TextStyle(
              color:       look.softText,
              fontSize:    16,
              fontWeight:  FontWeight.w700,
              letterSpacing: 1.0,
            ),
          ),
          const Spacer(),
          Icon(Icons.lock_rounded,
            color: look.softText, size: 13),
          SizedBox(width: 5),
          Text(
            'On-device',
            style: TextStyle(
              color:    look.softText,
              fontSize: 16,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(MissEntry e) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color:        look.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: look.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            e.utterance,
            style: TextStyle(
              color:    look.text,
              fontSize: 18,
              height:   1.3,
            ),
          ),
          SizedBox(height: 6),
          Text(
            _formatTime(e.at),
            style: TextStyle(
              color:    look.softText,
              fontSize: 16,
            ),
          ),
        ],
      ),
    );
  }

  // YYYY-MM-DD HH:MM — matches the on-device timestamp, no locale deps.
  String _formatTime(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)}  '
           '${two(t.hour)}:${two(t.minute)}';
  }
}
