// lib/screens/home_screen.dart
//
// The main screen: tiles until the user says something, then the conversation.
// While VANI listens or asks about a call, that takes over the whole screen.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/constants.dart';
import '../core/vani_look.dart';
import '../models/vani_intent.dart';
import '../services/actions/action_router.dart';
import '../services/app_deep_links.dart';
import '../services/app_registry.dart';
import '../services/audio_service.dart';
import '../services/call_flow.dart';
import '../services/contacts_service.dart';
import '../services/intent_service.dart';
import '../services/permission_service.dart';
import '../services/tts_service.dart';
import 'vani_widgets.dart';

enum VaniState { idle, listening, thinking, speaking }

/// What the tiles offer: a name, and something to say that really works.
const homeTiles = [
  (icon: Icons.call_rounded, name: 'Call', say: 'Mummy ko call karo'),
  (icon: Icons.place_rounded, name: 'Rasta', say: 'Station ka rasta dikhao'),
  (icon: Icons.play_arrow_rounded, name: 'Gaane',
      say: 'YouTube pe bhajan chalao'),
  (icon: Icons.lightbulb_rounded, name: 'Torch', say: 'Torch jalao'),
];

class _Line {
  const _Line(this.text, {required this.isUser});
  final String text;
  final bool isUser;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final _router   = ActionRouter();
  final _textCtrl = TextEditingController();

  VaniState _state = VaniState.idle;

  /// This visit only. Nothing is saved.
  final _talk = <_Line>[];

  /// The words so far, while listening.
  String _hearing  = '';
  String _example  = homeTiles.first.say;
  bool   _isTyping = false;
  bool   _micBusy  = false;   // the mic is starting or stopping
  int    _command  = 0;       // goes up when a command is replaced
  VaniIntent? _pendingChoice; // set when VANI needs the user to pick an app

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _router.onStatus = _reply;
    _checkAutoListen();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router.calls.leftApp(AppLifecycleState.detached);
    _textCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Warm tile-tap: app resumes with the native flag already set.
    if (state == AppLifecycleState.resumed) {
      ContactsService.instance.refresh();
      _checkAutoListen();
    } else {
      if (_state == VaniState.thinking) _dropCommand();
      _router.calls.leftApp(state);
    }
  }

  /// Opened via the Quick Settings tile → jump straight to listening.
  /// Native sets a one-shot flag; we consume it here.
  Future<void> _checkAutoListen() async {
    final pending = await PermissionService.instance.consumeAutoListen();
    if (!pending || !mounted) return;
    if (_state == VaniState.listening) return;
    _startListening();
  }

  /// Adds what VANI says to the conversation, once.
  void _reply(String text) {
    if (!mounted || text.isEmpty) return;
    if (_talk.isNotEmpty && !_talk.last.isUser && _talk.last.text == text) {
      return;
    }
    setState(() => _talk.add(_Line(text, isUser: false)));
  }

  /// The command being worked out must not act any more.
  void _dropCommand() {
    _command++;
    if (mounted && _state != VaniState.listening) {
      setState(() => _state = VaniState.idle);
    }
  }

  /// Something new starts: nothing from before may still place a call.
  Future<void> _stopCurrent() async {
    _dropCommand();
    await _router.calls.cancel(CallStop.newCommand);
  }

  /// Back to the tiles.
  Future<void> _goHome() async {
    if (_micBusy) return;
    FocusScope.of(context).unfocus();
    if (_state == VaniState.listening) {
      _state = VaniState.idle; // So that stopping the mic runs nothing.
      _micBusy = true;
      try {
        await AudioService.instance.stopSttListening();
      } finally {
        _micBusy = false;
      }
    }
    await _stopCurrent();
    await TtsService.instance.stop();
    if (!mounted) return;
    setState(() {
      _talk.clear();
      _pendingChoice = null;
      _isTyping = false;
    });
  }

  // ── Listening ───────────────────────────────────
  Future<void> _startListening([String? example]) async {
    if (_micBusy) return;
    _micBusy = true;
    try {
      await _listen(example ?? homeTiles.first.say);
    } finally {
      _micBusy = false;
    }
  }

  Future<void> _listen(String example) async {
    FocusScope.of(context).unfocus();
    await _stopCurrent();
    await TtsService.instance.stop();
    _hearing = '';

    final ok = await AudioService.instance.startSttListening(
      onResult: (_) {},
      onWords: (text) {
        if (mounted && text.isNotEmpty) setState(() => _hearing = text);
      },
      // Silence ends it, like a tap on the stop button.
      onAutoStop: () {
        if (_state == VaniState.listening) _stopAndProcess();
      },
    );
    if (!mounted) return;
    if (!ok) return _reply('Mic nahi chala. Dobara dabaiye.');
    setState(() {
      _state    = VaniState.listening;
      _example  = example;
      _isTyping = false;
    });
  }

  Future<void> _stopAndProcess() async {
    // Stopping the mic also reports silence, so this can be asked for twice.
    if (_state != VaniState.listening || _micBusy) return;

    final String text;
    _micBusy = true;
    try {
      text = await AudioService.instance.stopSttListening();
    } finally {
      _micBusy = false;
    }

    if (text.trim().isEmpty) {
      if (mounted) setState(() => _state = VaniState.idle);
      return;
    }

    await processText(text);
  }

  // ── Commands, spoken or typed ───────────────────
  Future<void> processText(String text) async {
    if (text.trim().isEmpty) return;
    _textCtrl.clear();
    final command = ++_command;
    bool isCurrent() => mounted && command == _command;
    await _router.calls.cancel(CallStop.newCommand);
    if (!isCurrent()) return;

    setState(() {
      _state         = VaniState.thinking;
      _pendingChoice = null;   // dismiss any stale choice on a new command
      _talk.add(_Line(text.trim(), isUser: true));
    });

    // Registry load is no longer awaited in main() — make sure it's ready
    // before any intent that resolves an app name.
    await AppRegistry.instance.ensureLoaded();

    if (!isCurrent()) return;
    final intent = await IntentService.instance.process(text);

    if (!isCurrent()) return;

    // VANI needs the user to pick an app → show buttons, don't act yet.
    if (intent.actionCode == 'disambiguate') {
      setState(() {
        _state         = VaniState.idle;
        _pendingChoice = intent;
      });
      _reply(intent.speakText);
      await TtsService.instance.speak(intent.speakText);
      return;
    }

    setState(() => _state = VaniState.speaking);
    // For a call, wait for the saved name. The heard one may be wrong.
    if (intent.actionCode != 'phone_dial') _reply(intent.speakText);

    await _router.execute(intent);

    // The user may have started a new command meanwhile. Leave that alone.
    if (isCurrent() && _state == VaniState.speaking) {
      setState(() => _state = VaniState.idle);
    }
  }

  void _onChoice(String label) {
    final intent = _pendingChoice;
    final item = intent?.parameters['item'] ?? '';
    setState(() => _pendingChoice = null);

    // Grocery choices carry aligned package names → search by package directly,
    // since "zepto pe doodh" has no dedicated matcher (only _blinkit does).
    if (intent?.parameters['kind'] == 'grocery') {
      final names = (intent?.parameters['candidates'] ?? '').split(',');
      final pkgs  = (intent?.parameters['pkgs'] ?? '').split(',');
      final i = names.indexOf(label);
      if (i >= 0 && i < pkgs.length) {
        final uri = AppDeepLinks.searchUri(pkgs[i], item);
        _router.execute(VaniIntent(
          type: IntentType.orderFood,
          app: AppTarget.none,
          parameters: {
            'package': pkgs[i],
            'name': label,
            if (item.isNotEmpty) 'query': item,
            if (uri != null) 'uri': uri.toString(),
          },
          speakText: item.isEmpty ? '$label khol raha hoon'
                                  : '$label pe $item dhundh raha hoon',
          actionCode: 'app_search_deeplink',
        ));
        return;
      }
    }

    // Food/other choices → re-dispatch as text through the engine.
    processText(item.isEmpty ? label : '$label pe $item');
  }

  // ── Layout ──────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final look = VaniLook.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness:
            look.isDark ? Brightness.light : Brightness.dark,
        systemNavigationBarColor: look.background,
        systemNavigationBarIconBrightness:
            look.isDark ? Brightness.light : Brightness.dark,
      ),
      child: ValueListenableBuilder<PendingCall?>(
        valueListenable: _router.calls.pending,
        builder: (_, call, __) {
          final isHome = call == null &&
              _talk.isEmpty &&
              _state != VaniState.listening &&
              !_isTyping;
          return PopScope(
            canPop: isHome,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _goHome();
            },
            child: Scaffold(
              backgroundColor: look.background,
              body: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                  child: Column(children: [
                    _buildTopBar(look, isHome: isHome),
                    const SizedBox(height: 16),
                    Expanded(
                      child: call != null
                          ? call.choices.isNotEmpty
                              ? _buildCallChoices(look, call)
                              : _buildPendingCall(look, call)
                          : _state == VaniState.listening
                              ? _buildListening(look)
                              : Column(children: [
                                  Expanded(
                                    child: _talk.isEmpty
                                        ? _buildTiles(look)
                                        : _buildTalk(look),
                                  ),
                                  const SizedBox(height: 12),
                                  _buildBar(look),
                                ]),
                    ),
                  ]),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _iconButton(VaniLook look, IconData icon, String label,
          VoidCallback onTap) =>
      SizedBox.square(
        dimension: 48,
        child: Material(
          color: look.chip,
          borderRadius: BorderRadius.circular(16),
          child: IconButton(
            tooltip: label,
            onPressed: onTap,
            icon: Icon(icon, color: look.text, size: 24),
          ),
        ),
      );

  Widget _buildTopBar(VaniLook look, {required bool isHome}) {
    return Row(children: [
      if (!isHome) ...[
        _iconButton(look, Icons.arrow_back_rounded, 'Wapas', _goHome),
        const SizedBox(width: 14),
      ],
      Expanded(
        child: Text(
          VaniStrings.appName,
          maxLines: 1,
          style: TextStyle(
            color: look.main,
            fontSize: 26,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      _iconButton(look, Icons.grid_view_rounded, 'Apps', () {
        _stopCurrent(); // Cancel must never be hidden behind a page
        Navigator.pushNamed(context, '/apps');
      }),
    ]);
  }

  // ── Home ────────────────────────────────────────
  Widget _buildTiles(VaniLook look) {
    Widget tile(int i) {
      final tile = homeTiles[i];
      return Expanded(
        child: Material(
          color: look.tiles[i],
          borderRadius: BorderRadius.circular(32),
          clipBehavior: Clip.antiAlias,
          child: Semantics(
            button: true,
            child: InkWell(
              onTap: () => _startListening(tile.say),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: look.badge,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Icon(tile.icon, color: look.onBadge, size: 30),
                    ),
                    const SizedBox(height: 28),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        tile.name,
                        style: TextStyle(
                          color: look.text,
                          fontSize: 25,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tile.say,
                      style: TextStyle(
                        color: look.isDark ? look.softText : look.text,
                        fontSize: 16,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget row(int first) => IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tile(first),
              const SizedBox(width: 12),
              tile(first + 1),
            ],
          ),
        );

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Namaste!\nKya karna hai?',
            style: TextStyle(
              color: look.text,
              fontSize: 36,
              height: 1.15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 20),
          row(0),
          const SizedBox(height: 12),
          row(2),
        ],
      ),
    );
  }

  // ── Conversation ────────────────────────────────
  Widget _buildTalk(VaniLook look) {
    final choices = _buildChoices(look);
    return ListView(
      reverse: true,
      children: [
        if (choices != null) choices,
        for (final line in _talk.reversed)
          Align(
            alignment:
                line.isUser ? Alignment.centerRight : Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                  line.isUser ? 40 : 0, 6, line.isUser ? 0 : 40, 6),
              child: line.isUser
                  ? _buildSaid(look, line.text)
                  : Text(
                      line.text,
                      style: TextStyle(
                        color: look.text,
                        fontSize: 21,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          ),
      ],
    );
  }

  Widget _buildSaid(VaniLook look, String text, {int? maxLines}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          color: look.chip,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(24),
            topRight: Radius.circular(24),
            bottomLeft: Radius.circular(24),
            bottomRight: Radius.circular(6),
          ),
        ),
        child: Text(
          text,
          maxLines: maxLines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis,
          style: TextStyle(color: look.text, fontSize: 18, height: 1.3),
        ),
      );

  Widget? _buildChoices(VaniLook look) {
    final candidates = (_pendingChoice?.parameters['candidates'] ?? '')
        .split(',')
        .where((c) => c.isNotEmpty);
    if (candidates.isEmpty) return null;
    return Column(children: [
      for (final c in candidates)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: VaniButton(
            label: c[0].toUpperCase() + c.substring(1),
            color: look.chip,
            onColor: look.text,
            height: 64,
            fontSize: 20,
            onTap: () => _onChoice(c),
          ),
        ),
    ]);
  }

  // ── Bottom bar ──────────────────────────────────
  Widget _buildBar(VaniLook look) {
    // Not while a command is being worked out.
    final onMic = _state == VaniState.thinking ? null : _startListening;
    if (_isTyping) {
      return Row(children: [
        Expanded(
          child: TextField(
            controller: _textCtrl,
            autofocus: true,
            style: TextStyle(color: look.text, fontSize: 18),
            cursorColor: look.text,
            decoration: InputDecoration(
              hintText: 'Yahan likhiye',
              hintStyle: TextStyle(color: look.softText, fontSize: 18),
              filled: true,
              fillColor: look.chip,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(32),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
            ),
            onSubmitted: processText,
            textInputAction: TextInputAction.send,
          ),
        ),
        const SizedBox(width: 12),
        SizedBox.square(
          dimension: 64,
          child: Material(
            color: look.main,
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: 'Boliye',
              onPressed: onMic,
              icon: Icon(Icons.mic_rounded, color: look.onMain, size: 32),
            ),
          ),
        ),
      ]);
    }
    return Column(
      children: [
        if (_state == VaniState.speaking) ...[
          _buildCue(look.text, look.text, Icons.volume_up_rounded,
              'VANI bol rahi hai', ''),
          const SizedBox(height: 8),
        ],
        Row(children: [
          SizedBox(
            width: 84,
            child: Semantics(
              label: 'Likhiye',
              child: VaniButton(
                label: '',
                leading:
                    Icon(Icons.keyboard_rounded, color: look.text, size: 32),
                color: look.chip,
                onColor: look.text,
                height: 80,
                onTap: () => setState(() => _isTyping = true),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: VaniButton(
              label: _state == VaniState.thinking
                  ? VaniStrings.thinking
                  : 'Boliye',
              icon: _state == VaniState.thinking ? null : Icons.mic_rounded,
              color: look.main,
              onColor: look.onMain,
              height: 80,
              fontSize: 26,
              onTap: onMic,
            ),
          ),
        ]),
      ],
    );
  }

  // ── Listening ───────────────────────────────────
  Widget _buildListening(VaniLook look) {
    final heardNothing = _hearing.isEmpty;
    return Column(children: [
      Expanded(
        child: Center(
          child: SingleChildScrollView(
            child: Column(children: [
              Container(
                width: 260,
                height: 180,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: look.wavePanel,
                  borderRadius: BorderRadius.circular(60),
                ),
                child: SoundBars(
                  color: look.onWavePanel,
                  heights: const [40, 76, 112, 64, 124, 88, 52],
                  barWidth: 16,
                  gap: 12,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Sun rahi hoon',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: look.main,
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                heardNothing ? 'Jaise: "$_example"' : _hearing,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: heardNothing ? look.softText : look.text,
                  fontSize: heardNothing ? 20 : 30,
                  height: 1.25,
                  fontWeight:
                      heardNothing ? FontWeight.w400 : FontWeight.w700,
                ),
              ),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 12),
      VaniButton(
        label: 'Bas, ho gaya',
        icon: Icons.stop_rounded,
        color: look.main,
        onColor: look.onMain,
        height: 80,
        onTap: _stopAndProcess,
      ),
    ]);
  }

  // ── Is VANI listening? ──────────────────────────
  /// One line that says who may talk now. Always the same height, so the
  /// buttons near it never move.
  Widget _buildCue(
          Color bars, Color color, IconData? icon, String title, String what) =>
      SizedBox(
        height: 52,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(children: [
            if (icon == null)
              SoundBars(color: bars)
            else
              Icon(icon, color: color, size: 30),
            const SizedBox(width: 14),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                title,
                style: TextStyle(
                    color: color, fontSize: 20, fontWeight: FontWeight.w700),
              ),
              if (what.isNotEmpty)
                Text(what, style: TextStyle(color: color, fontSize: 17)),
            ]),
          ]),
        ),
      );

  /// Follows the real mic while VANI asks about a call.
  Widget _buildCallMic(Color bars, Color color,
          {required String say, required String tap}) =>
      ValueListenableBuilder<CallMic>(
        valueListenable: _router.calls.mic,
        builder: (_, mic, __) => switch (mic) {
          CallMic.none => const SizedBox(height: 52),
          CallMic.speaking => _buildCue(bars, color, Icons.volume_up_rounded,
              'VANI bol rahi hai', 'Thoda rukiye'),
          CallMic.listening =>
            _buildCue(bars, color, null, 'Sun rahi hoon', say),
          CallMic.tapOnly => _buildCue(
              bars, color, Icons.mic_off_rounded, 'Mic band hai', tap),
        },
      );

  void _cancelCall() => _router.calls.cancel(CallStop.cancelButton);

  // ── Waiting call ────────────────────────────────
  // The name scrolls if it has to. Cancel is always on the screen.
  Widget _buildPendingCall(VaniLook look, PendingCall call) {
    final seconds = call.secondsLeft;
    final said = _talk.where((l) => l.isUser).lastOrNull?.text;
    return LayoutBuilder(
      builder: (_, box) => Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (said != null && box.maxHeight > 620) ...[
            Align(
              alignment: Alignment.centerRight,
              child: _buildSaid(look, said, maxLines: 1),
            ),
            const Spacer(),
          ],
          Flexible(
            flex: 100,
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              decoration: BoxDecoration(
                color: look.card,
                borderRadius: BorderRadius.circular(36),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(children: [
                        Text(
                          call.question,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: look.onCard, fontSize: 20),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          width: double.infinity,
                          child: Text(
                            call.name,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: look.onCard,
                              fontSize: 36,
                              height: 1.15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ]),
                    ),
                  ),
                  if (!call.needsYes) ...[
                    SizedBox(
                      height: box.maxHeight > 560 ? 104 : 60,
                      child: FittedBox(
                        child: Text(
                          seconds == null ? ' ' : '$seconds',
                          style: TextStyle(
                            color: look.count,
                            fontSize: 88,
                            height: 1.1,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    _buildTimeLeft(look, seconds),
                  ],
                  const SizedBox(height: 12),
                  _buildCallMic(
                    look.count,
                    look.onCard,
                    say: call.needsYes
                        ? '"Haan" ya "nahi" boliye'
                        : 'Rokna ho to "nahi" boliye',
                    tap: 'Button dabaiye',
                  ),
                  const SizedBox(height: 12),
                  if (call.needsYes)
                    VaniButton(
                      label: 'Haan, call karo',
                      icon: Icons.call_rounded,
                      color: look.count,
                      onColor: VaniLook.light.text,
                      onTap: _router.calls.confirm,
                    )
                  else
                    VaniButton(
                      label: 'Abhi call karo',
                      icon: Icons.call_rounded,
                      color: look.card,
                      onColor: look.onCard,
                      border: look.count,
                      height: 60,
                      fontSize: 20,
                      onTap: _router.calls.confirm,
                    ),
                  const SizedBox(height: 12),
                  VaniButton(
                    label: 'Cancel',
                    icon: Icons.close_rounded,
                    color: look.cancel,
                    onColor: look.onCancel,
                    height: box.maxHeight > 560 ? 96 : 72,
                    fontSize: 30,
                    onTap: _cancelCall,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Full until the countdown starts, then empties a second at a time.
  Widget _buildTimeLeft(VaniLook look, int? seconds) {
    final left = seconds == null
        ? 1.0
        : (seconds - 1).clamp(0, CallFlow.countdownSeconds) /
            CallFlow.countdownSeconds;
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: left),
        duration: const Duration(seconds: 1),
        builder: (_, value, __) => LinearProgressIndicator(
          value: value,
          minHeight: 14,
          borderRadius: BorderRadius.circular(7),
          color: look.count,
          backgroundColor: look.track,
        ),
      ),
    );
  }

  // ── Several people fit the name ─────────────────
  // The names scroll if they have to. The buttons never do.
  Widget _buildCallChoices(VaniLook look, PendingCall call) {
    return Column(children: [
      Expanded(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                call.question,
                style: TextStyle(
                  color: look.text,
                  fontSize: 32,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Dabaiye, ya boliye "pehla", "doosra"',
                style: TextStyle(color: look.softText, fontSize: 18),
              ),
              const SizedBox(height: 14),
              for (final (i, contact) in call.choices.indexed) ...[
                _buildContact(look, i, contact),
                const SizedBox(height: 10),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 4),
      if (call.hasMore) ...[
        VaniButton(
          label: 'Koi aur',
          color: look.background,
          onColor: look.text,
          border: look.softText,
          height: 56,
          fontSize: 20,
          onTap: _router.calls.showMore,
        ),
        const SizedBox(height: 12),
      ],
      Row(children: [
        SizedBox(
          width: 100,
          child: VaniButton(
            label: 'Cancel',
            icon: Icons.close_rounded,
            stacked: true,
            color: look.cancel,
            onColor: look.onCancel,
            height: 80,
            fontSize: 20,
            onTap: _cancelCall,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Container(
            height: 80,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: look.main,
              borderRadius: BorderRadius.circular(40),
            ),
            child: _buildCallMic(
              look.wave,
              look.onMain,
              say: 'Naam boliye',
              tap: 'Naam par tap kijiye',
            ),
          ),
        ),
      ]),
    ]);
  }

  Widget _buildContact(VaniLook look, int i, Contact contact) => Material(
        color: look.tiles[i],
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          button: true,
          child: InkWell(
            onTap: () => _router.calls.pick(contact),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 20, 14),
              child: Row(children: [
                Container(
                  width: 54,
                  height: 54,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: look.badge,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${i + 1}',
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      color: look.onBadge,
                      fontSize: 27,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        contact.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: look.text,
                          fontSize: 22,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Number ka end: ${_lastDigits(contact.number)}',
                        style: TextStyle(
                          color: look.isDark ? look.softText : look.text,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.call_rounded, color: look.text, size: 28),
              ]),
            ),
          ),
        ),
      );

  static String _lastDigits(String number) {
    final digits = number.replaceAll(RegExp(r'\D'), '');
    return digits.length > 4 ? digits.substring(digits.length - 4) : digits;
  }
}
