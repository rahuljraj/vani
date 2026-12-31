// lib/screens/language_screen.dart

import 'package:flutter/material.dart';

import '../core/vani_look.dart';
import '../core/words.dart';
import '../services/tts_service.dart';
import 'vani_widgets.dart';

class LanguageScreen extends StatelessWidget {
  const LanguageScreen({super.key});

  Future<void> _choose(VaniLanguage language) async {
    await Words.choose(language);
    await TtsService.instance.initialize(); // The voice changes too.
  }

  @override
  Widget build(BuildContext context) {
    final look = VaniLook.of(context);
    return ValueListenableBuilder<VaniLanguage>(
      valueListenable: Words.language,
      builder: (_, chosen, __) => VaniPage(
        title: tr('Bhasha', 'Language'),
        child: ListView(padding: const EdgeInsets.only(bottom: 20), children: [
          Text(
            tr('VANI kis bhasha mein baat kare?',
                'Which language should VANI use?'),
            style: TextStyle(
                color: look.text,
                fontSize: 28,
                height: 1.2,
                fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 18),
          for (final (language, example) in const [
            (VaniLanguage.hinglish, 'Mummy ko call kar rahi hoon'),
            (VaniLanguage.english, 'Calling Mummy'),
          ])
            Semantics(
              selected: language == chosen,
              child: VaniRow(
                icon: language == chosen
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                title: language.label,
                subtitle: '"$example"',
                isOn: language == chosen,
                sign: const SizedBox(),
                onTap: () => _choose(language),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            tr('VANI isi bhasha mein bolegi aur likhegi. Aap Hinglish ya English, kisi mein bhi bol sakte hain.',
                'VANI will speak and write in this language. You can speak in Hinglish or English either way.'),
            style: TextStyle(color: look.softText, fontSize: 18, height: 1.4),
          ),
        ]),
      ),
    );
  }
}
