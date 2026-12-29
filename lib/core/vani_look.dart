// lib/core/vani_look.dart
//
// The colours of VANI. Light or dark, following the phone's own setting.

import 'package:flutter/material.dart';

@immutable
class VaniLook {
  const VaniLook._({
    required this.isDark,
    required this.background,
    required this.text,
    required this.softText,
    required this.chip,
    required this.main,
    required this.onMain,
    required this.wave,
    required this.wavePanel,
    required this.onWavePanel,
    required this.tiles,
    required this.badge,
    required this.onBadge,
    required this.card,
    required this.onCard,
    required this.count,
    required this.track,
    required this.cancel,
    required this.onCancel,
  });

  final bool isDark;
  final Color background, text, softText;

  /// Small buttons, bubbles and the text box.
  final Color chip;

  /// The mic button and other main actions.
  final Color main, onMain;

  /// The moving bars on [main], and the large panel behind them.
  final Color wave, wavePanel, onWavePanel;

  /// Tiles and contact rows, in order.
  final List<Color> tiles;
  final Color badge, onBadge;

  /// The card that asks about a call.
  final Color card, onCard, count, track;
  final Color cancel, onCancel;

  static const light = VaniLook._(
    isDark: false,
    background: Color(0xFFF1FAF6),
    text: Color(0xFF06332F),
    softText: Color(0xFF3B5F5A),
    chip: Color(0xFFCFEEE2),
    main: Color(0xFF00594F),
    onMain: Color(0xFFFFFFFF),
    wave: Color(0xFFFFDF80),
    wavePanel: Color(0xFFFFDF80),
    onWavePanel: Color(0xFF00594F),
    tiles: [
      Color(0xFFFFB8A3),
      Color(0xFFFFDF80),
      Color(0xFFCBD8FF),
      Color(0xFFB5ECD3),
    ],
    badge: Color(0xFFFFFFFF),
    onBadge: Color(0xFF06332F),
    card: Color(0xFF00594F),
    onCard: Color(0xFFFFFFFF),
    count: Color(0xFFFFDF80),
    track: Color(0xFF2B7A70),
    cancel: Color(0xFFFFB8A3),
    onCancel: Color(0xFF3A0F04),
  );

  static const dark = VaniLook._(
    isDark: true,
    background: Color(0xFF0F1524),
    text: Color(0xFFF3F6FC),
    softText: Color(0xFFB6C0D4),
    chip: Color(0xFF27314B),
    main: Color(0xFFCDF564),
    onMain: Color(0xFF0F1524),
    wave: Color(0xFF0F1524),
    wavePanel: Color(0xFF1C253B),
    onWavePanel: Color(0xFFCDF564),
    tiles: [
      Color(0xFF1C253B),
      Color(0xFF1C253B),
      Color(0xFF1C253B),
      Color(0xFF1C253B),
    ],
    badge: Color(0xFFCDF564),
    onBadge: Color(0xFF0F1524),
    card: Color(0xFF1C253B),
    onCard: Color(0xFFF3F6FC),
    count: Color(0xFFCDF564),
    track: Color(0xFF3A4663),
    cancel: Color(0xFFFF9B85),
    onCancel: Color(0xFF2A0B04),
  );

  static VaniLook of(BuildContext context) =>
      MediaQuery.platformBrightnessOf(context) == Brightness.dark
          ? dark
          : light;
}
