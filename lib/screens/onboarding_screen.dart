// lib/screens/onboarding_screen.dart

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
  bool _isChecking    = false;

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

    await TtsService.instance.speak('VANI ready hai! Bataiye kya karein?');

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

  Widget _buildStep() => switch (_step) {
        // Honest privacy line: understanding and personal data stay on the
        // device; speech-to-text is the one part that leaves it.
        0 => _buildText(
            sign: const VaniMark(size: 88),
            title: 'Namaste! Main hoon VANI',
            subtitle: 'Aapka personal voice assistant. Sirf aapka. Sirf aapke phone pe.',
            details: [
              'Aapki baat phone pe hi samjhi jaati hai. Sirf speech-to-text online hota hai — baaki kuch bhi bahar nahi jaata.',
            ],
          ),
        1 => _buildText(
            sign: _buildSign(Icons.mic_rounded),
            title: 'Microphone ki permission',
            subtitle: 'VANI ko aapki awaaz sunne ki izazat chahiye.',
            details: ['Sirf tab recording hoti hai jab aap button dabate hain.'],
            granted: _micGranted,
          ),
        // CALL_PHONE is the most sensitive permission VANI requests. State the
        // benefit and the fallback plainly — this text is also what Play
        // review reads as the in-app justification.
        2 => _buildText(
            sign: _buildSign(Icons.call_rounded),
            title: 'Call ki permission',
            subtitle: '"Papa ko call karo" — VANI seedha call laga degi.',
            details: [
              'Bina is permission ke VANI sirf dialer kholegi, aur aapko green button dabana padega.',
              'VANI aapke call records kabhi nahi padhti.',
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
                details: [
                  '"Mummy ko call karo"',
                  '"Station ka rasta dikhao"',
                  '"Blinkit pe doodh dhundho"',
                ],
              ),
              const SizedBox(height: 4),
              // Optional: set VANI as the long-press assistant. Skippable —
              // VANI works fully without it.
              VaniRow(
                icon: Icons.power_settings_new_rounded,
                title: 'Power button se kholein',
                subtitle: "'Default digital assistant app' mein VANI chuniye",
                onTap: () =>
                    PermissionService.instance.openAssistantSettings(),
              ),
            ],
          ),
      };

  Widget _buildSign(IconData icon) => Container(
        width: 88,
        height: 88,
        decoration: BoxDecoration(
          color: look.tint,
          borderRadius: BorderRadius.circular(25),
        ),
        child: Icon(icon, color: look.main, size: 46),
      );

  Widget _buildText({
    required Widget sign,
    required String title,
    required String subtitle,
    required List<String> details,
    bool granted = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        sign,
        const SizedBox(height: 20),
        Semantics(
          header: true,
          child: Text(
            title,
            style: TextStyle(
              color: look.text,
              fontSize: 34,
              height: 1.15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          subtitle,
          style: TextStyle(color: look.softText, fontSize: 20, height: 1.35),
        ),
        const SizedBox(height: 18),
        for (final detail in details)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: look.panel,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Text(
              detail,
              style: TextStyle(color: look.text, fontSize: 19, height: 1.35),
            ),
          ),
        if (granted)
          Padding(
            padding: const EdgeInsets.only(top: 6),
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
      1 when _micGranted => ('Aage badhein', () => setState(() => _step = 2)),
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
      height: 80,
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
