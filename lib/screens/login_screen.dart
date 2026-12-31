// lib/screens/login_screen.dart
//
// One Google button, and "Baad mein". What login means for the user's privacy
// stands above the button.

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/vani_look.dart';
import '../core/words.dart';
import '../services/account_service.dart';
import '../services/tts_service.dart';
import 'vani_widgets.dart';

/// What to tell the user when a request about the account didn't work.
String outcomeText(Outcome outcome) => switch (outcome) {
      Outcome.done => '',
      Outcome.cancelled => tr('Login nahi hua. Dobara try kar sakte hain.',
          'You are not logged in. You can try again.'),
      Outcome.offline => tr(
          'Internet nahi chal raha. Dekhkar dobara try karein.',
          'The internet isn\'t working. Check it and try again.'),
      Outcome.unavailable => tr(
          'Server mein dikkat hai. Thodi der baad try karein.',
          'The server has a problem. Try again in a while.'),
      Outcome.loggedOut => tr('Login khatam ho gaya. Dobara login karein.',
          'Your login has ended. Please log in again.'),
      Outcome.deleted => tr(
          'Yeh account hataya ja chuka hai, ya abhi hat raha hai. Thodi der baad naya bana sakte hain.',
          'This account was deleted, or is being deleted now. You can make a new one in a while.'),
    };

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.isAsked = false});

  /// VANI opened this page by herself, so she says why.
  final bool isAsked;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _isBusy = false;
  Outcome _outcome = Outcome.done;

  @override
  void initState() {
    super.initState();
    if (widget.isAsked) {
      unawaited(TtsService.instance.speak(tr(
          'Login kar lein, taaki aapka account safe rahe.',
          'Please log in, so that your account stays safe.')));
    }
  }

  /// However the page is closed, a login must not finish behind it.
  void _giveUp() {
    if (_isBusy) AccountService.instance.giveUp();
    _isBusy = false;
  }

  @override
  void dispose() {
    _giveUp();
    unawaited(TtsService.instance.stop());
    super.dispose();
  }

  Future<void> _logIn() async {
    setState(() {
      _isBusy = true;
      _outcome = Outcome.done;
    });
    final outcome = await AccountService.instance.logIn();
    // While the page slides away it is still there, but no longer the top one.
    if (!mounted || !ModalRoute.of(context)!.isCurrent) return;
    _isBusy = false;
    if (outcome == Outcome.done) return Navigator.pop(context);
    setState(() => _outcome = outcome);
  }

  @override
  Widget build(BuildContext context) {
    final look = VaniLook.of(context);
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _giveUp();
      },
      child: Scaffold(
        backgroundColor: look.background,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
            child: Column(children: [
              Expanded(
                // Every line here must be true of this build.
                child: SingleChildScrollView(
                  child: VaniIntro(
                    sign: const VaniMark(size: 64),
                    title: tr('Login kar lein', 'Please log in'),
                    subtitle: tr('Taaki aapka account safe rahe.',
                        'So that your account stays safe.'),
                    details: [
                      (
                        Icons.badge_rounded,
                        tr('Google se VANI ko aapka naam, email aur photo milte hain. Password nahi.',
                            'Google gives VANI your name, email and photo. Never your password.')
                      ),
                      (
                        Icons.cloud_rounded,
                        tr('Hamare server par account ID, app ka version, aur kis din VANI use hui, yeh rehta hai. Naam, email aur photo login service Supabase ke paas.',
                            'Our server keeps an account ID, the app version, and the days you used VANI. The login service Supabase keeps your name, email and photo.')
                      ),
                      (
                        Icons.phone_android_rounded,
                        tr('Login se aapki baatein, contacts ya awaaz hamare server par nahi jaate.',
                            'Logging in doesn\'t send your chats, contacts or voice to our server.')
                      ),
                      (
                        Icons.wifi_rounded,
                        tr('Login ke liye internet chahiye. Bina login ke bhi VANI chalti hai.',
                            'Logging in needs the internet. VANI also works without it.')
                      ),
                      (
                        Icons.delete_outline_rounded,
                        tr('Account kabhi bhi Menu se hata sakte hain.',
                            'You can delete the account from the Menu at any time.')
                      ),
                    ],
                  ),
                ),
              ),
              if (_outcome != Outcome.done)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      outcomeText(_outcome),
                      style: TextStyle(
                          color: look.text,
                          fontSize: 18,
                          height: 1.35,
                          fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              GoogleButton(isBusy: _isBusy, onTap: _isBusy ? null : _logIn),
              const SizedBox(height: 10),
              VaniButton(
                label: tr('Baad mein', 'Later'),
                color: look.panel,
                onColor: look.text,
                height: 60,
                fontSize: 20,
                onTap: () => Navigator.pop(context),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Google sets the colours and the sign of this button:
/// https://developers.google.com/identity/branding-guidelines
class GoogleButton extends StatelessWidget {
  const GoogleButton({super.key, required this.onTap, this.isBusy = false});
  final VoidCallback? onTap;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    final isDark = VaniLook.of(context).isDark;
    return VaniButton(
      key: const Key('google'),
      label:
          isBusy ? tr('Rukiye...', 'Please wait...') : 'Continue with Google',
      leading: isBusy
          ? null
          : const ExcludeSemantics(
              child:
                  CustomPaint(size: Size.square(28), painter: _GooglePainter()),
            ),
      color: isDark ? const Color(0xFF131314) : const Color(0xFFFFFFFF),
      onColor: isDark ? const Color(0xFFE3E3E3) : const Color(0xFF1F1F1F),
      border: isDark ? const Color(0xFF8E918F) : const Color(0xFF747775),
      height: 72,
      fontSize: 22,
      onTap: onTap,
    );
  }
}

/// Google's G, in its own four colours.
class _GooglePainter extends CustomPainter {
  const _GooglePainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48);
    void draw(int color, Path path) =>
        canvas.drawPath(path..close(), Paint()..color = Color(color));
    draw(
        0xFFEA4335,
        Path()
          ..moveTo(24, 9.5)
          ..relativeCubicTo(3.54, 0, 6.71, 1.22, 9.21, 3.6)
          ..relativeLineTo(6.85, -6.85)
          ..cubicTo(35.9, 2.38, 30.47, 0, 24, 0)
          ..cubicTo(14.62, 0, 6.51, 5.38, 2.56, 13.22)
          ..relativeLineTo(7.98, 6.19)
          ..cubicTo(12.43, 13.72, 17.74, 9.5, 24, 9.5));
    draw(
        0xFF4285F4,
        Path()
          ..moveTo(46.98, 24.55)
          ..relativeCubicTo(0, -1.57, -.15, -3.09, -.38, -4.55)
          ..lineTo(24, 20)
          ..relativeLineTo(0, 9.02)
          ..relativeLineTo(12.94, 0)
          ..relativeCubicTo(-.58, 2.96, -2.26, 5.48, -4.78, 7.18)
          ..relativeLineTo(7.73, 6)
          ..relativeCubicTo(4.51, -4.18, 7.09, -10.36, 7.09, -17.65));
    draw(
        0xFFFBBC05,
        Path()
          ..moveTo(10.53, 28.59)
          ..relativeCubicTo(-.48, -1.45, -.76, -2.99, -.76, -4.59)
          ..relativeCubicTo(0, -1.6, .27, -3.14, .76, -4.59)
          ..relativeLineTo(-7.98, -6.19)
          ..cubicTo(.92, 16.46, 0, 20.12, 0, 24)
          ..relativeCubicTo(0, 3.88, .92, 7.54, 2.56, 10.78)
          ..relativeLineTo(7.97, -6.19));
    draw(
        0xFF34A853,
        Path()
          ..moveTo(24, 48)
          ..relativeCubicTo(6.48, 0, 11.93, -2.13, 15.89, -5.81)
          ..relativeLineTo(-7.73, -6)
          ..relativeCubicTo(-2.15, 1.45, -4.92, 2.3, -8.16, 2.3)
          ..relativeCubicTo(-6.26, 0, -11.57, -4.22, -13.47, -9.91)
          ..relativeLineTo(-7.98, 6.19)
          ..cubicTo(6.51, 42.62, 14.62, 48, 24, 48));
  }

  @override
  bool shouldRepaint(_GooglePainter old) => false;
}
