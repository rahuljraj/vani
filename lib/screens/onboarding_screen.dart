// lib/screens/onboarding_screen.dart

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/vani_look.dart';
import '../services/permission_service.dart';
import '../services/tts_service.dart';
import 'vani_widgets.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  VaniLook get look => VaniLook.of(context);


  int  _step          = 0; // 0=welcome 1=mic 2=phone 3=ready
  bool _micGranted    = false;
  bool _phoneGranted  = false;
  bool  _micRefused    = false;
  bool  _isChecking    = false;

  @override
  void initState() {
    super.initState();
    _checkExistingPermissions();
  }

  Future<void> _checkExistingPermissions() async {
    final perms = await PermissionService.instance.checkAllPermissions();
    setState(() {
      _micGranted   = perms['microphone'] ?? false;
      _phoneGranted = perms['phone']      ?? false;
    });
  }

  Future<void> _requestMic() async {
    setState(() => _isChecking = true);
    final granted = await PermissionService.instance.requestMicrophone();
    setState(() {
      _micGranted  = granted;
      _micRefused  = !granted;
      _isChecking  = false;
      if (granted) _step = 2;
    });
  }

  // CALL_PHONE gets its own step. Two runtime dialogs fired back-to-back are
  // silently dropped by the platform — the phone dialog never appeared when it
  // was requested immediately after the mic one. Denial is NOT a blocker:
  // VANI degrades to opening the dialer pre-filled, so we advance either way.
  Future<void> _requestPhone() async {
    setState(() => _isChecking = true);
    final granted = await PermissionService.instance.requestPhone();
    setState(() {
      _phoneGranted = granted;
      _isChecking   = false;
      _step         = 3;
    });
  }

  Future<void> _finish() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('onboarding_done', true);

    // She speaks while the home screen opens.
    unawaited(
        TtsService.instance.speak('VANI ready hai! Bataiye kya karein?'));

    if (mounted) {
      Navigator.pushReplacementNamed(context, '/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: look.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(children: [
            _buildStepDots(),
            const SizedBox(height: 16),
            Expanded(
              child: SingleChildScrollView(
                key: ValueKey(_step), // Every step starts at its top.
                child: _buildStep(),
              ),
            ),
            const SizedBox(height: 12),
            _buildButton(),
          ]),
        ),
      ),
    );
  }

  // Every line here must be true of this build. When something new leaves the
  // phone, or the mic opens at another moment, change these words too.
  Widget _buildStep() => switch (_step) {
        0 => _buildText(
            sign: const VaniMark(size: 64),
            title: 'Namaste! Main hoon VANI',
            subtitle: 'Call, message, rasta ya search: boliye ya likhiye.',
            details: const [
              (Icons.mic_rounded,
                  'Aapki awaaz text banne ke liye phone ki speech service ko jaati hai, aam taur par Google.'),
              (Icons.phone_android_rounded,
                  'Aapka command VANI isi phone mein samajhti hai.'),
              (Icons.open_in_new_rounded,
                  'Search, rasta ya message ke shabd us app ko jaate hain, jaise Maps ya WhatsApp.'),
              (Icons.chat_bubble_rounded,
                  'Purani baatein isi phone mein rehti hain, jab tak aap na hatayein.'),
            ],
          ),
        1 => _buildText(
            sign: _buildSign(Icons.mic_rounded),
            title: 'Mic ki permission',
            subtitle: 'Aapki baat sunne ke liye VANI ko mic chahiye.',
            details: const [
              (Icons.touch_app_rounded,
                  'Mic tab chalu hota hai jab aap Boliye, koi example ya VANI ka tile dabate hain.'),
              (Icons.call_rounded,
                  'Call se pehle VANI khud bhi sunti hai, taaki aap "haan" ya "nahi" bol sakein.'),
              (Icons.graphic_eq_rounded,
                  'Mic chalu ho to screen par "Sun rahi hoon" dikhta hai.'),
              (Icons.verified_user_rounded, 'VANI aapki awaaz save nahi karti.'),
            ],
            granted: _micGranted,
            note: _micRefused
                ? 'Permission nahi mili. Aap likhkar command de sakte hain. Mic baad mein phone ki Settings se chalu ho sakta hai.'
                : null,
          ),
        // CALL_PHONE is the most sensitive permission VANI requests. State the
        // benefit and the fallback plainly — this text is also what Play
        // review reads as the in-app justification.
        2 => _buildText(
            sign: _buildSign(Icons.call_rounded),
            title: 'Call ki permission',
            subtitle: '"Papa ko call karo" boliye, aur VANI call laga degi.',
            details: const [
              (Icons.timer_rounded,
                  'Call se pehle 5 second milte hain. Tab tak aap Cancel kar sakte hain.'),
              (Icons.help_rounded,
                  'Naam pakka na ho to pehle poochegi.'),
              (Icons.dialpad_rounded,
                  'Permission na dein to call ka button aapko khud dabana hoga.'),
              (Icons.group_rounded,
                  'Naam dhundhne ke liye VANI baad mein Contacts ki permission bhi maangegi.'),
              (Icons.history_rounded,
                  'VANI aapke call records nahi padhti.'),
            ],
            granted: _phoneGranted,
          ),
        // First-use prompt: hand the user a command that works on try #1.
        _ => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildText(
                sign: _buildSign(Icons.check_rounded),
                title: 'Sab ready hai!',
                subtitle: 'Boliye dabakar kahiye:',
                details: const [
                  (Icons.lightbulb_rounded, '"Torch jalao"'),
                  (Icons.call_rounded, '"Mummy ko call karo"'),
                  (Icons.place_rounded, '"Station ka rasta dikhao"'),
                ],
              ),
              const SizedBox(height: 10),
              // Optional: set VANI as the long-press assistant. Skippable —
              // VANI works fully without it.
              VaniRow(
                icon: Icons.power_settings_new_rounded,
                title: 'Power button se kholein',
                subtitle: 'Settings mein VANI ko digital assistant chuniye',
                onTap: () =>
                    PermissionService.instance.openAssistantSettings(),
              ),
            ],
          ),
      };

  Widget _buildSign(IconData icon) => Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: look.tint,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Icon(icon, color: look.main, size: 38),
      );

  Widget _buildText({
    required Widget sign,
    required String title,
    required String subtitle,
    required List<(IconData, String)> details,
    bool granted = false,
    String? note,
  }) {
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
        if (granted)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Row(children: [
              Icon(Icons.check_circle_rounded, color: look.main, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Permission mil gayi',
                  style: TextStyle(
                      color: look.main,
                      fontSize: 19,
                      fontWeight: FontWeight.w700),
                ),
              ),
            ]),
          ),
      ],
    );
  }

  Widget _buildButton() {
    final (label, onTap) = switch (_step) {
      0 => (
          'Shuru karein',
          () => setState(() => _step = _micGranted ? 2 : 1)
        ),
      // Without the mic, typing still works.
      1 when _micGranted || _micRefused => ('Aage badhein', () => setState(() => _step = 2)),
      1 => ('Mic allow karein', _requestMic),
      2 when _phoneGranted => ('Aage badhein', () => setState(() => _step = 3)),
      2 => ('Call allow karein', _requestPhone),
      _ => ('VANI shuru karein', _finish),
    };
    return VaniButton(
      key: const Key('next'),
      label: _isChecking ? 'Rukiye...' : label,
      color: look.main,
      onColor: look.onMain,
      height: 72,
      onTap: _isChecking ? null : onTap,
    );
  }

  /// How far the setup is: four bars, filled up to this step.
  Widget _buildStepDots() => ExcludeSemantics(
        child: Row(children: [
          for (var i = 0; i < 4; i++)
            Expanded(
              child: Container(
                height: 6,
                margin: EdgeInsets.only(left: i == 0 ? 0 : 6),
                decoration: BoxDecoration(
                  color: i <= _step ? look.main : look.line,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
        ]),
      );
}
