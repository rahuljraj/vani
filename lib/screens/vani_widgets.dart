// lib/screens/vani_widgets.dart
//
// Pieces shared by VANI's screens.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/vani_look.dart';

/// A large button. Its label shrinks before it is ever cut off.
class VaniButton extends StatelessWidget {
  const VaniButton({
    super.key,
    required this.label,
    required this.color,
    required this.onColor,
    required this.onTap,
    this.icon,
    this.leading,
    this.height = 72,
    this.fontSize = 24,
    this.border,
    this.stacked = false,
  });

  final String label;
  final Color color, onColor;
  final VoidCallback? onTap;
  final IconData? icon;

  /// Takes the place of [icon].
  final Widget? leading;
  final double height, fontSize;
  final Color? border;

  /// The icon above the label, for narrow buttons.
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final mark = leading ??
        (icon == null ? null : Icon(icon, size: fontSize + 8, color: onColor));
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Material(
        color: color,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(math.min(height / 2, 40)),
          side: border == null
              ? BorderSide.none
              : BorderSide(color: border!, width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          button: true,
          enabled: onTap != null,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: stacked ? 10 : 20, vertical: 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Flex(
                  direction: stacked ? Axis.vertical : Axis.horizontal,
                  children: [
                    if (mark != null) mark,
                    if (mark != null && !stacked && label.isNotEmpty)
                      const SizedBox(width: 12),
                    Text(
                      label,
                      style: TextStyle(
                        color: onColor,
                        fontSize: fontSize,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Moving bars: the mic is on. They stand still if the phone is set to reduce
/// motion.
class SoundBars extends StatefulWidget {
  const SoundBars({
    super.key,
    required this.color,
    this.heights = const [16, 30, 22, 34, 18],
    this.barWidth = 6,
    this.gap = 5,
  });

  final Color color;
  final List<double> heights;
  final double barWidth, gap;

  @override
  State<SoundBars> createState() => _SoundBarsState();
}

class _SoundBarsState extends State<SoundBars>
    with SingleTickerProviderStateMixin {
  late final _ctrl = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _ctrl.stop() : _ctrl.repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  double _scale(int bar) {
    if (!_ctrl.isAnimating) return 1;
    // Every bar at its own pace, and back in step when the loop restarts.
    final speed = 1 + bar % 3;
    return 0.7 +
        0.3 * math.sin(2 * math.pi * (_ctrl.value * speed + bar * 0.37));
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: SizedBox(
          height: widget.heights.reduce(math.max),
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (_, __) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < widget.heights.length; i++)
                  Container(
                    width: widget.barWidth,
                    height: widget.heights[i] * _scale(i),
                    margin: EdgeInsets.only(left: i == 0 ? 0 : widget.gap),
                    decoration: BoxDecoration(
                      color: widget.color,
                      borderRadius: BorderRadius.circular(widget.barWidth / 2),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
}

/// VANI's mark: a V made of sound bars. The app icon has the same shape
/// (res/drawable/ic_launcher_foreground.xml).
class VaniMark extends StatelessWidget {
  const VaniMark({super.key, this.size = 112});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(size: Size.square(size), painter: _MarkPainter()),
      );
}

class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 72);
    canvas.drawRRect(
      RRect.fromLTRBR(0, 0, 72, 72, const Radius.circular(20)),
      Paint()..color = VaniLook.light.main,
    );
    // Left edge, top and bottom of each bar.
    const bars = [
      (7.0, 14.0, 37.0),
      (19.0, 23.0, 49.0),
      (31.0, 33.0, 61.0),
      (43.0, 23.0, 49.0),
      (55.0, 14.0, 37.0),
    ];
    for (final (x, top, bottom) in bars) {
      canvas.drawRRect(
        RRect.fromLTRBR(x, top, x + 10, bottom, const Radius.circular(5)),
        Paint()
          ..color = x == 31 ? VaniLook.light.wave : VaniLook.light.onMain,
      );
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) => false;
}
