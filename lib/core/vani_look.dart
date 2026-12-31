// lib/core/vani_look.dart
//
// The colours of VANI. Light or dark, following the phone's own setting.
// Green is VANI, and yellow always means "VANI needs your haan".

import 'package:flutter/material.dart';

@immutable
class VaniLook {
  const VaniLook._({
    required this.isDark,
    required this.background,
    required this.text,
    required this.softText,
    required this.panel,
    required this.tint,
    required this.line,
    required this.main,
    required this.onMain,
    required this.dotOnMain,
    required this.dot,
    required this.danger,
  });

  final bool isDark;
  final Color background, text, softText;

  /// Buttons, rows and VANI's messages.
  final Color panel;

  /// The user's messages, and whatever is open now.
  final Color tint;
  final Color line;

  /// The Boliye button and other main actions. Also VANI's green on [background].
  final Color main, onMain;

  /// The dot of the V, on [main] and on [background].
  final Color dotOnMain, dot;
  final Color danger;

  /// The card that counts down to a call. The same in light and dark.
  static const card = Color(0xFF0A5C46);
  static const onCard = Color(0xFFFFFFFF);
  static const count = Color(0xFFFFC93C);
  static const track = Color(0xFF2F7A66);
  static const cancel = Color(0xFFFFD9D2);
  static const onCancel = Color(0xFF5A120A);

  /// VANI needs a clear yes.
  static const ask = Color(0xFFFFC93C);
  static const onAsk = Color(0xFF231A00);

  static const light = VaniLook._(
    isDark: false,
    background: Color(0xFFFFFFFF),
    text: Color(0xFF10201B),
    softText: Color(0xFF4A5B54),
    panel: Color(0xFFEEF3F0),
    tint: Color(0xFFD9EDE4),
    line: Color(0xFFC9D5CF),
    main: Color(0xFF0A5C46),
    onMain: Color(0xFFFFFFFF),
    dotOnMain: Color(0xFFFFC93C),
    dot: Color(0xFFC98A00),
    danger: Color(0xFFA3261C),
  );

  static const dark = VaniLook._(
    isDark: true,
    background: Color(0xFF0E1714),
    text: Color(0xFFEEF5F1),
    softText: Color(0xFFA9BBB3),
    panel: Color(0xFF1B2823),
    tint: Color(0xFF1D3A30),
    line: Color(0xFF50645B),
    main: Color(0xFF7FE0B8),
    onMain: Color(0xFF06281D),
    dotOnMain: Color(0xFF8A5200),
    dot: Color(0xFFFFC93C),
    danger: Color(0xFFFF9B85),
  );

  static VaniLook of(BuildContext context) =>
      MediaQuery.platformBrightnessOf(context) == Brightness.dark
          ? dark
          : light;

  ThemeData get theme => ThemeData(
        brightness: isDark ? Brightness.dark : Brightness.light,
        scaffoldBackgroundColor: background,
        colorScheme: ColorScheme.fromSeed(
          seedColor: card,
          brightness: isDark ? Brightness.dark : Brightness.light,
          primary: main,
          onPrimary: onMain,
          surface: background,
          onSurface: text,
          error: danger,
        ),
        fontFamily: 'Roboto',
        useMaterial3: true,
      );
}
