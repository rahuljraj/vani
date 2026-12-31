// lib/screens/vani_widgets.dart
//
// Pieces shared by VANI's screens.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/words.dart';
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
    this.borderWidth = 2,
    this.stacked = false,
    this.toLeft = false,
  });

  final String label;
  final Color color, onColor;
  final VoidCallback? onTap;
  final IconData? icon;

  /// Takes the place of [icon].
  final Widget? leading;
  final double height, fontSize;
  final Color? border;
  final double borderWidth;

  /// The icon above the label, for narrow buttons.
  final bool stacked;

  /// Icon and label start at the left, so that they line up between buttons.
  final bool toLeft;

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
          borderRadius: BorderRadius.circular(math.min(height / 2, 28)),
          side: border == null
              ? BorderSide.none
              : BorderSide(color: border!, width: borderWidth),
        ),
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          button: true,
          enabled: onTap != null,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: stacked ? 10 : toLeft ? 16 : 20, vertical: 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment:
                    toLeft ? Alignment.centerLeft : Alignment.center,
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

/// VANI's sign: an open V, like a person with raised arms. The app icon has the
/// same shape (res/drawable/ic_launcher_foreground.xml).
class VaniV extends StatelessWidget {
  const VaniV({super.key, this.size = 34, required this.color, required this.dot});
  final double size;
  final Color color, dot;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(
          size: Size.square(size),
          painter: _VPainter(color, dot),
        ),
      );
}

/// The V on its green square.
class VaniMark extends StatelessWidget {
  const VaniMark({super.key, this.size = 112});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * 0.11),
        decoration: BoxDecoration(
          color: VaniLook.card,
          borderRadius: BorderRadius.circular(size * 0.28),
        ),
        child: VaniV(
            size: size * 0.78, color: VaniLook.onCard, dot: VaniLook.count),
      );
}

class _VPainter extends CustomPainter {
  const _VPainter(this.color, this.dot);
  final Color color, dot;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 56);
    canvas.translate(-8, -8);
    canvas.drawPath(
      Path()
        ..moveTo(17, 20)
        ..lineTo(36, 52)
        ..lineTo(55, 20),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 11
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(const Offset(36, 21), 6.5, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(_VPainter old) => old.color != color || old.dot != dot;
}

/// A page inside VANI: a back button, a title and maybe a button.
class PageTop extends StatelessWidget {
  const PageTop(this.title, {super.key, required this.onBack, this.trailing});
  final String title;
  final VoidCallback onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      SquareButton(Icons.arrow_back_rounded, tr('Wapas', 'Back'), onTap: onBack),
      const SizedBox(width: 12),
      Expanded(
        child: Semantics(
          header: true,
          child: PageTitle(title),
        ),
      ),
      if (trailing != null) trailing!,
    ]);
  }
}

/// Shrinks before it is ever cut off.
class PageTitle extends StatelessWidget {
  const PageTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          text,
          style: TextStyle(
              color: VaniLook.of(context).text,
              fontSize: 28,
              fontWeight: FontWeight.w800),
        ),
      );
}

class SquareButton extends StatelessWidget {
  const SquareButton(this.icon, this.label, {super.key, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = VaniLook.of(context);
    return SizedBox.square(
      dimension: 48,
      child: Material(
        color: look.panel,
        borderRadius: BorderRadius.circular(16),
        child: IconButton(
          tooltip: label,
          onPressed: onTap,
          icon: Icon(icon, color: look.text, size: 26),
        ),
      ),
    );
  }
}

/// A large row to tap: an icon, a title, and a line below it.
class VaniRow extends StatelessWidget {
  const VaniRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle = '',
    this.sign,
    this.trailing,
    this.isOn = false,
  });
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;

  /// Takes the place of the arrow, as part of the row.
  final Widget? sign;

  /// A button of its own at the end of the row.
  final Widget? trailing;
  final bool isOn;

  @override
  Widget build(BuildContext context) {
    final look = VaniLook.of(context);
    // With large text there is no room beside the title.
    final signBelow =
        sign != null && MediaQuery.textScalerOf(context).scale(10) > 11.5;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: isOn ? look.tint : look.panel,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: Row(children: [
          Expanded(
            child: Semantics(
              button: true,
              child: InkWell(
                onTap: onTap,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 80),
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                  child: Row(children: [
                    Icon(icon, color: look.main, size: 30),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: look.text,
                                fontSize: 21,
                                fontWeight: FontWeight.w700),
                          ),
                          if (subtitle.isNotEmpty)
                            Text(
                              subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: look.softText, fontSize: 17),
                            ),
                          if (signBelow) sign!,
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (!signBelow)
                      sign ??
                        (trailing != null
                            ? const SizedBox()
                            : ExcludeSemantics(
                                child: Icon(Icons.chevron_right_rounded,
                                    color: look.text, size: 28),
                              )),
                  ]),
                ),
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ]),
      ),
    );
  }
}

/// A text box with a search sign.
class SearchBox extends StatelessWidget {
  const SearchBox(this.hint, {super.key, required this.onChanged});
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final look = VaniLook.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(20),
      borderSide: BorderSide(color: look.line, width: 2),
    );
    return TextField(
      onChanged: onChanged,
      style: TextStyle(color: look.text, fontSize: 19),
      cursorColor: look.text,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: look.softText, fontSize: 19),
        prefixIcon: Icon(Icons.search_rounded, color: look.softText),
        enabledBorder: border,
        focusedBorder:
            border.copyWith(borderSide: BorderSide(color: look.main, width: 2)),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 10),
        child: Semantics(
          header: true,
          child: Text(
            text,
            style: TextStyle(
              color: VaniLook.of(context).softText,
              fontSize: 19,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
}

/// Likhiye and Boliye, at the bottom of every page.
class StartBar extends StatelessWidget {
  const StartBar({
    super.key,
    required this.onType,
    required this.onTalk,
    this.talkKey,
    this.isThinking = false,
  });
  final VoidCallback onType;
  final VoidCallback? onTalk;
  final Key? talkKey;
  final bool isThinking;

  @override
  Widget build(BuildContext context) {
    final look = VaniLook.of(context);
    return Row(children: [
      SideButton(tr('Likhiye', 'Type'), Icons.keyboard_rounded, onType),
      const SizedBox(width: 10),
      Expanded(
        child: VaniButton(
          key: talkKey,
          label: isThinking
              ? tr('Samajh rahi hoon...', 'Thinking...')
              : tr('Boliye', 'Speak'),
          leading: isThinking
              ? null
              : VaniV(size: 40, color: look.onMain, dot: look.dotOnMain),
          color: look.main,
          onColor: look.onMain,
          height: 88,
          fontSize: 25,
          onTap: onTalk,
        ),
      ),
    ]);
  }
}

/// A narrow button beside Boliye.
class SideButton extends StatelessWidget {
  const SideButton(this.label, this.icon, this.onTap, {super.key});
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = VaniLook.of(context);
    return SizedBox(
      width: 84,
      child: VaniButton(
        label: label,
        leading: Icon(icon, color: look.text, size: 30),
        stacked: true,
        color: look.panel,
        onColor: look.text,
        height: 88,
        fontSize: 17,
        onTap: onTap,
      ),
    );
  }
}

/// A page behind the menu.
class VaniPage extends StatelessWidget {
  const VaniPage(
      {super.key, required this.title, required this.child, this.trailing});
  final String title;
  final Widget child;
  final Widget? trailing;

  /// Closes the pages and starts a command. Set by the home screen.
  static void Function({required bool byTyping})? onStart;

  @override
  Widget build(BuildContext context) {
    final start = onStart;
    // The keyboard needs the room.
    final hasKeyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      backgroundColor: VaniLook.of(context).background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Column(children: [
            PageTop(title,
                onBack: () => Navigator.maybePop(context), trailing: trailing),
            const SizedBox(height: 16),
            Expanded(child: child),
            if (start != null && !hasKeyboard)
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 20),
                child: StartBar(
                  onType: () => start(byTyping: true),
                  onTalk: () => start(byTyping: false),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

class NewChatButton extends StatelessWidget {
  const NewChatButton({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = VaniLook.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: SizedBox(
        width: 140,
        child: VaniButton(
          label: tr('Nayi baat', 'New chat'),
          icon: Icons.add_rounded,
          color: look.panel,
          onColor: look.text,
          height: 48,
          fontSize: 18,
          onTap: onTap,
        ),
      ),
    );
  }
}

/// The top of a page that explains something: a sign, a title, and lines with
/// an icon each.
class VaniIntro extends StatelessWidget {
  const VaniIntro({
    super.key,
    required this.sign,
    required this.title,
    required this.subtitle,
    required this.details,
    this.note,
  });
  final Widget sign;
  final String title, subtitle;
  final List<(IconData, String)> details;

  /// Something that just went wrong.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final look = VaniLook.of(context);
    final note = this.note;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        sign,
        const SizedBox(height: 16),
        Semantics(
          header: true,
          child: Text(
            title,
            style: TextStyle(
              color: look.text,
              fontSize: 32,
              height: 1.15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          style: TextStyle(color: look.softText, fontSize: 20, height: 1.35),
        ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              note,
              style: TextStyle(color: look.text, fontSize: 18,
                  height: 1.35,
                  fontWeight: FontWeight.w700),
            ),
          ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          decoration: BoxDecoration(
            color: look.panel,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(children: [
            for (final (icon, text) in details)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, color: look.main, size: 26),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        text,
                        style: TextStyle(
                            color: look.text, fontSize: 18, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
          ]),
        ),
      ],
    );
  }
}

/// True only if the user taps the delete button.
Future<bool> confirmDelete(
        BuildContext context, String title, String text) async =>
    await askChoice(context, title, text, [
      (tr('Hatayein', 'Delete'), true),
      (tr('Rehne dijiye', 'Keep'), false),
    ]) ==
    0;

/// The number of the button the user taps, or null. Buttons that delete
/// something are red.
Future<int?> askChoice(BuildContext context, String title, String text,
    List<(String, bool)> buttons) {
  final look = VaniLook.of(context);
  return showDialog<int>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: look.background,
      scrollable: true,
      title: Text(title,
          style: TextStyle(
              color: look.text, fontSize: 24, fontWeight: FontWeight.w700)),
      content: Text(text,
          style: TextStyle(color: look.softText, fontSize: 19, height: 1.35)),
      actions: [
        for (final (i, (label, deletes)) in buttons.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          VaniButton(
            label: label,
            color: deletes ? VaniLook.cancel : look.panel,
            onColor: deletes ? VaniLook.onCancel : look.text,
            height: 60,
            fontSize: 20,
            onTap: () => Navigator.pop(context, i),
          ),
        ],
      ],
    ),
  );
}
