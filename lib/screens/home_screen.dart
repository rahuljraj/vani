// lib/screens/home_screen.dart
//
// Home, and the conversation. A command opens the conversation, and VANI also
// listens there, so what was said before stays in view. Only a question about a
// call takes its place.

import 'dart:async';

import 'package:flutter/material.dart';
import '../core/words.dart';
import '../core/constants.dart';
import '../core/vani_look.dart';
import '../models/vani_intent.dart';
import '../services/account_service.dart';
import '../services/actions/action_router.dart';
import '../services/app_deep_links.dart';
import '../services/app_registry.dart';
import '../services/audio_service.dart';
import '../services/call_flow.dart';
import '../services/chat_store.dart';
import '../services/contacts_service.dart';
import '../services/intent_service.dart';
import '../services/login_ask.dart';
import '../services/people.dart';
import '../services/permission_service.dart';
import '../services/tts_service.dart';
import 'login_screen.dart';
import 'menu_screen.dart';
import 'vani_widgets.dart';

enum VaniState { idle, listening, thinking, speaking }

/// What the tiles offer: a name, and something to say that really works.
List<({IconData icon, String name, String say})> get homeTiles => [
  (icon: Icons.music_note_rounded, name: 'Bhajan',
      say: tr('YouTube pe bhajan chalao', 'Play bhajan on YouTube')),
  (icon: Icons.place_rounded, name: tr('Rasta',
      'Directions'), say: tr('Station ka rasta dikhao', 'Navigate to station')),
  (icon: Icons.lightbulb_rounded, name: 'Torch', say: tr('Torch jalao',
      'Turn on the torch')),
];

/// On the big card on the home screen.
String get homeExample => tr('Mummy ko call karo', 'Call Mummy');

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final _router   = ActionRouter();
  final _textCtrl = TextEditingController();

  VaniState _state = VaniState.idle;

  /// The open conversation is `_chats.current`.
  final _chats = ChatStore.instance;
  List<ChatLine> get _talk => _chats.current?.lines ?? const [];

  /// The words so far, while listening.
  String _hearing  = '';
  String _example  = '';
  bool   _inChat   = false;   // or on the home screen
  bool   _fromHome = false;   // where to go back to if nothing is said
  bool   _isTyping = false;
  bool   _micBusy  = false;   // the mic is starting or stopping
  int    _command  = 0;       // goes up when a command is replaced
  VaniIntent? _pendingChoice; // set when VANI needs the user to pick an app

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _router.onStatus = _reply;
    People.instance.load();
    _chats.load();
    AccountService.instance.load();
    _checkAutoListen();
    _askSoon(); // Android may have closed VANI since the last command.
    VaniPage.onStart = _startFromPage;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (VaniPage.onStart == _startFromPage) VaniPage.onStart = null;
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
      _askSoon();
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
    _startFromPage(byTyping: false); // The mic must not open behind a page.
  }

  // ── Login ───────────────────────────────────────
  /// Runs a command that has been worked out. Never waits for the internet.
  Future<void> _execute(VaniIntent intent) async {
    final worked = await _router.execute(intent);
    _afterCommand(worked, package: intent.parameters['package']);
  }

  void _afterCommand(bool worked, {String? package}) {
    unawaited(_markActive());
    if (!worked) return;
    unawaited(LoginAsk.instance.commandWorked(package: package));
    // Most commands open another app. Then this waits until the user is back.
    _askSoon();
  }

  Future<void> _markActive() async {
    if (!await AccountService.instance.markActive()) return;
    // The account was deleted on another phone, and with it the chats here.
    unawaited(LoginAsk.instance.rest());
    if (!mounted) return;
    setState(() {
      _inChat = _inChat || _isQuiet;
      _chats.add(outcomeText(Outcome.deleted), isUser: false);
    });
  }

  /// After a moment, so that an app or a call that is just opening comes first.
  void _askSoon() {
    if (AccountService.instance.isAvailable) {
      Future<void>.delayed(const Duration(milliseconds: 1500), _askLogin);
    }
  }

  /// Nothing is going on, and the user can see the home screen or the chat.
  bool get _isQuiet =>
      mounted &&
      _state == VaniState.idle &&
      !_micBusy &&
      _textCtrl.text.isEmpty &&
      MediaQuery.viewInsetsOf(context).bottom == 0 && // No keyboard.
      _pendingChoice == null &&
      _router.calls.pending.value == null &&
      (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) ==
          AppLifecycleState.resumed &&
      ModalRoute.of(context)!.isCurrent;

  Future<void> _askLogin() async {
    if (!_isQuiet || !await LoginAsk.instance.isDue()) return;
    if (await PermissionService.instance.isInCall()) return;
    if (!mounted || !_isQuiet) return;
    unawaited(LoginAsk.instance.rest());
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) => const LoginScreen(isAsked: true)));
    // The command from before the login was the first one of today.
    unawaited(_markActive());
  }

  /// Adds what VANI says to the conversation, once.
  void _reply(String text) {
    if (!mounted || text.isEmpty) return;
    // Late news about a command from before "Nayi baat".
    if (!_inChat && _chats.current == null) return;
    if (_talk.isNotEmpty && !_talk.last.isUser && _talk.last.text == text) {
      return;
    }
    setState(() => _chats.add(text, isUser: false));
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

  /// Turns the mic off without running what was heard.
  Future<void> _dropListening() async {
    if (_state != VaniState.listening) return;
    _state = VaniState.idle; // So that stopping the mic runs nothing.
    _micBusy = true;
    try {
      await AudioService.instance.stopSttListening();
    } finally {
      _micBusy = false;
    }
  }

  /// Back to the home screen. The conversation stays, unless [forget].
  Future<void> _goHome({bool forget = false}) async {
    if (_micBusy) return;
    FocusScope.of(context).unfocus();
    await _dropListening();
    await _stopCurrent();
    await TtsService.instance.stop();
    if (!mounted) return;
    setState(() {
      if (forget) _chats.startNew();
      _pendingChoice = null;
      _isTyping = false;
      _inChat = false;
    });
  }

  /// "Roko": nothing that was heard is used.
  Future<void> _cancelListening() async {
    if (_micBusy) return;
    await _dropListening();
    if (mounted) setState(() => _inChat = !_fromHome);
  }

  Future<void> _startTyping() async {
    if (_micBusy) return;
    await _dropListening();
    if (mounted) setState(() => _isTyping = true);
  }

  /// Before another page opens. Cancel and an open mic must never be hidden
  /// behind it.
  Future<bool> _pause() async {
    if (_micBusy) return false;
    if (_state == VaniState.listening) await _cancelListening();
    await _stopCurrent();
    return mounted;
  }

  Future<void> _openMenu() async {
    if (!await _pause() || !mounted) return;
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) => MenuScreen(onOpenChat: _openChat)));
    if (!mounted) return;
    // The open chat may have been deleted there.
    setState(() {
      if (_chats.current == null) _inChat = false;
    });
  }

  /// Likhiye or Boliye on a page behind the menu.
  void _startFromPage({required bool byTyping}) {
    final home = ModalRoute.of(context);
    Navigator.popUntil(context, (route) => route == home);
    byTyping ? _startTyping() : _startListening();
  }

  /// From the list of old chats.
  void _openChat(Chat? chat) {
    final home = ModalRoute.of(context);
    Navigator.popUntil(context, (route) => route == home);
    setState(() {
      chat == null ? _chats.startNew() : _chats.open(chat);
      _pendingChoice = null;
      _isTyping = false;
      _inChat = chat != null;
    });
  }

  Future<void> _openPage(String route) async {
    if (!await _pause() || !mounted) return;
    Navigator.pushNamed(context, route);
  }

  // ── Listening ───────────────────────────────────
  Future<void> _startListening([String? example]) async {
    if (_micBusy) return;
    _micBusy = true;
    try {
      await _listen(example ?? homeExample);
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
    if (!ok) {
      _inChat = true;
      return _reply(tr('Mic nahi chala. Dobara dabaiye.',
          'The mic didn\'t start. Please tap again.'));
    }
    setState(() {
      _state    = VaniState.listening;
      _fromHome = !_inChat;
      _inChat   = true;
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
      if (!mounted) return;
      setState(() {
        _state  = VaniState.idle;
        _inChat = !_fromHome;
      });
      return;
    }

    await processText(text);
  }

  // ── Commands, spoken or typed ───────────────────
  /// Shows what the user wants. The answer tells whether that is still the
  /// newest command.
  Future<bool Function()> _begin(String text) async {
    final command = ++_command;
    bool isCurrent() => mounted && command == _command;
    await _router.calls.cancel(CallStop.newCommand);
    await _chats.load(); // So that the newest chat goes on.
    if (!isCurrent()) return isCurrent;
    setState(() {
      _state         = VaniState.thinking;
      _inChat        = true;
      _pendingChoice = null;   // dismiss any stale choice on a new command
      _chats.add(text, isUser: true);
    });
    return isCurrent;
  }

  /// A tap on someone on the home screen.
  Future<void> _callPerson(Contact contact) async {
    if (_micBusy) return;
    final isCurrent = await _begin(tr('${contact.name} ko call karo',
        'Call ${contact.name}'));
    if (!isCurrent()) return;
    _chats.setKind('phone_dial');
    final isSaved = await ContactsService.instance.isStillSaved(contact);
    if (!isCurrent()) return;
    setState(() => _state = VaniState.speaking);
    // If the contact has changed, look the name up like a spoken one.
    await (isSaved
        ? _router.calls.runFor(contact)
        : _router.calls.run(contact.name));
    if (isCurrent() && _state == VaniState.speaking) {
      setState(() => _state = VaniState.idle);
    }
    _afterCommand(_router.calls.wasPlaced);
  }

  Future<void> processText(String text) async {
    if (text.trim().isEmpty) return;
    _textCtrl.clear();
    final isCurrent = await _begin(text.trim());
    if (!isCurrent()) return;

    // Registry load is no longer awaited in main() — make sure it's ready
    // before any intent that resolves an app name.
    await AppRegistry.instance.ensureLoaded();

    if (!isCurrent()) return;
    final intent = await IntentService.instance.process(text);

    if (!isCurrent()) return;
    _chats.setKind(intent.actionCode);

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

    await _execute(intent);

    // The user may have started a new command meanwhile. Leave that alone.
    if (isCurrent() && _state == VaniState.speaking) {
      setState(() => _state = VaniState.idle);
    }
  }

  Future<void> _runChoice(VaniIntent intent) async {
    final command = _command;
    setState(() => _state = VaniState.speaking);
    await _execute(intent);
    if (mounted && command == _command && _state == VaniState.speaking) {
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
        _runChoice(VaniIntent(
          type: IntentType.orderFood,
          app: AppTarget.none,
          parameters: {
            'package': pkgs[i],
            'name': label,
            if (item.isNotEmpty) 'query': item,
            if (uri != null) 'uri': uri.toString(),
          },
          speakText: item.isEmpty ? tr('$label khol rahi hoon', 'Opening $label')
                                  : tr('$label pe $item dhundh rahi hoon',
                                      'Searching for $item on $label'),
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
    return ValueListenableBuilder<PendingCall?>(
      valueListenable: _router.calls.pending,
      builder: (_, call, __) {
        final isHome = call == null && !_inChat;
        return PopScope(
          canPop: isHome && !_isTyping,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _goHome();
          },
          child: Scaffold(
            backgroundColor: look.background,
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: Column(children: [
                  _buildTopBar(look, isHome: isHome, hasCall: call != null),
                  const SizedBox(height: 16),
                  if (call != null)
                    Expanded(
                      child: call.choices.isNotEmpty
                          ? _buildCallChoices(look, call)
                          : _buildPendingCall(look, call),
                    )
                  else ...[
                    Expanded(
                        child: isHome ? _buildHome(look) : _buildTalk(look)),
                    const SizedBox(height: 12),
                    _buildBar(look),
                  ],
                ]),
              ),
            ),
          ),
        );
      },
    );
  }

  static String _greeting() => switch (DateTime.now().hour) {
        >= 5 && < 12 => tr('Subah ki namaste', 'Good morning'),
        >= 12 && < 16 => tr('Dopahar ki namaste', 'Good afternoon'),
        >= 16 && < 21 => tr('Shaam ki namaste', 'Good evening'),
        _ => tr('Namaste', 'Hello'),
      };

  Widget _buildTopBar(VaniLook look,
      {required bool isHome, required bool hasCall}) {
    return Row(children: [
      SquareButton(Icons.menu_rounded, 'Menu', onTap: _openMenu),
      const SizedBox(width: 12),
      Expanded(
        child: isHome
            ? Text(
                _greeting(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: look.softText, fontSize: 20),
              )
            : const PageTitle(VaniStrings.appName),
      ),
      if (!isHome && !hasCall)
        NewChatButton(onTap: () => _goHome(forget: true)),
    ]);
  }

  // ── Home ────────────────────────────────────────
  Widget _buildHome(VaniLook look) {
    Widget tile(IconData icon, String name, VoidCallback onTap) => Expanded(
          child: VaniButton(
            label: name,
            icon: icon,
            color: look.panel,
            onColor: look.text,
            height: 60,
            fontSize: 20,
            toLeft: true,
            onTap: onTap,
          ),
        );
    Widget example(int i) => tile(homeTiles[i].icon, homeTiles[i].name,
        () => _startListening(homeTiles[i].say));

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Kya karun\naapke liye?', 'What can I\ndo for you?'),
            style: TextStyle(
              color: look.text,
              fontSize: 37,
              height: 1.1,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 14),
          Material(
            color: look.tint,
            borderRadius: BorderRadius.circular(28),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _startListening,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                    horizontal: 20, vertical: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Boliye dabakar kahiye', 'Tap Speak and say'),
                        style: TextStyle(color: look.softText, fontSize: 18)),
                    const SizedBox(height: 4),
                    Text(
                      '"$homeExample"',
                      style: TextStyle(
                        color: look.text,
                        fontSize: 26,
                        height: 1.2,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SectionTitle(tr('Aapke log', 'Your people')),
          ValueListenableBuilder<List<Contact>>(
            valueListenable: People.instance.list,
            builder: (_, people, __) => LayoutBuilder(builder: (_, box) {
              final width = box.maxWidth / 4; // Four in a row.
                return Wrap(
                runSpacing: 12,
                children: [
                  for (final c in people)
                    _buildPerson(
                      look,
                      Text(
                        c.name.characters.first.toUpperCase(),
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          color: look.text,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      c.name,
                      tr('${c.name} ko call karo', 'Call ${c.name}'),
                      () => _callPerson(c),
                      look.tint,
                      width,
                    ),
                  if (people.length < People.most)
                    _buildPerson(
                      look,
                      Icon(Icons.add_rounded, color: look.text, size: 32),
                      tr('Jodein', 'Add'),
                      tr('Apne log jodein', 'Add your people'),
                      () => _openPage('/people'),
                      look.panel,
                      width,
                    ),
                ],
              );
            }),
          ),
          const SizedBox(height: 12),
          SectionTitle(tr('Aapke kaam', 'Quick tasks')),
          Row(children: [example(0), const SizedBox(width: 10), example(1)]),
          const SizedBox(height: 10),
          Row(children: [
            example(2),
            const SizedBox(width: 10),
            tile(Icons.grid_view_rounded, 'Apps', () => _openPage('/apps')),
          ]),
        ],
      ),
    );
  }

  Widget _buildPerson(VaniLook look, Widget inside, String name, String label,
          VoidCallback onTap, Color color, double width) =>
      Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: SizedBox(
            width: width,
            child: Column(children: [
              Container(
                width: 66,
                height: 66,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: inside,
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.2),
                  style: TextStyle(
                    color: look.text,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ]),
          ),
        ),
      );

  // ── Conversation ────────────────────────────────
  Widget _buildTalk(VaniLook look) {
    final choices = _buildChoices(look);
    final isListening = _state == VaniState.listening;
    final talk = _talk;
    return ListView.builder(
      reverse: true,
      itemCount: talk.length + 1,
      itemBuilder: (_, i) {
        if (i == 0) {
          return Column(children: [
            if (isListening) _buildHearing(look),
            if (choices != null) choices,
          ]);
        }
        final line = talk[talk.length - i];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: line.isUser
              ? Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 40),
                    child: _buildSaid(look, line.text),
                  ),
                )
              : _buildAnswer(look, line.text),
        );
      },
    );
  }

  Widget _buildAnswer(VaniLook look, String text) => Padding(
        padding: const EdgeInsets.only(right: 24),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: VaniV(size: 32, color: look.main, dot: look.dot),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                decoration: BoxDecoration(
                  color: look.panel,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(6),
                    topRight: Radius.circular(24),
                    bottomLeft: Radius.circular(24),
                    bottomRight: Radius.circular(24),
                  ),
                ),
                child: Text(
                  text,
                  style:
                      TextStyle(color: look.text, fontSize: 19, height: 1.35),
                ),
              ),
            ),
          ],
        ),
      );

  /// The words so far, or something to say.
  Widget _buildHearing(VaniLook look) {
    final heardNothing = _hearing.isEmpty;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: look.tint,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(28),
          topRight: Radius.circular(28),
          bottomLeft: Radius.circular(28),
          bottomRight: Radius.circular(6),
        ),
      ),
      child: Text(
        heardNothing ? tr('Jaise: "$_example"', 'Like: "$_example"') : _hearing,
        style: TextStyle(
          color: heardNothing ? look.softText : look.text,
          fontSize: heardNothing ? 22 : 34,
          height: 1.2,
          fontWeight: heardNothing ? FontWeight.w500 : FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildSaid(VaniLook look, String text, {int? maxLines}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: BoxDecoration(
          color: look.tint,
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
          style: TextStyle(color: look.text, fontSize: 19, height: 1.35),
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
            color: look.background,
            onColor: look.text,
            border: look.line,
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
              hintText: tr('Yahan likhiye', 'Type here'),
              hintStyle: TextStyle(color: look.softText, fontSize: 18),
              filled: true,
              fillColor: look.panel,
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
            borderRadius: BorderRadius.circular(22),
            child: IconButton(
              key: const Key('talk'),
              tooltip: tr('Boliye', 'Speak'),
              onPressed: onMic,
              icon: VaniV(
                  size: 36, color: look.onMain, dot: look.dotOnMain),
            ),
          ),
        ),
      ]);
    }

    final type =
        SideButton(tr('Likhiye', 'Type'), Icons.keyboard_rounded, _startTyping);

    if (_state == VaniState.listening) {
      return Row(children: [
        type,
        const SizedBox(width: 8),
        Expanded(
          child: Semantics(
            hint: tr('Bas, ho gaya', 'Done'),
            child: VaniButton(
              key: const Key('done'),
              label: tr('Sun rahi hoon', 'Listening'),
              leading: SizedBox(
                height: 40,
                child: Center(child: SoundBars(color: look.main)),
              ),
              stacked: true,
              color: look.background,
              onColor: look.main,
              border: look.main,
              borderWidth: 4,
              height: 88,
              fontSize: 19,
              onTap: _stopAndProcess,
            ),
          ),
        ),
        const SizedBox(width: 8),
        SideButton(tr('Roko', 'Stop'), Icons.close_rounded, _cancelListening),
      ]);
    }

    return Column(children: [
      if (_state == VaniState.speaking) ...[
        _buildCue(look.main, look.text, Icons.volume_up_rounded,
            tr('VANI bol rahi hai', 'VANI is speaking'), ''),
        const SizedBox(height: 8),
      ],
      StartBar(
        talkKey: const Key('talk'),
        isThinking: _state == VaniState.thinking,
        onType: _startTyping,
        onTalk: onMic,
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
              tr('VANI bol rahi hai',
                  'VANI is speaking'), tr('Thoda rukiye', 'One moment')),
          CallMic.listening =>
            _buildCue(bars, color, null, tr('Sun rahi hoon', 'Listening'), say),
          CallMic.tapOnly => _buildCue(
              bars, color, Icons.mic_off_rounded, tr('Mic band hai',
                  'The mic is off'), tap),
        },
      );

  /// A small screen, or large text: only what is needed for a call.
  static bool _isTight(BuildContext context, BoxConstraints box) =>
      box.maxHeight < 560 ||
      box.maxHeight / MediaQuery.textScalerOf(context).scale(1) < 400;

  void _cancelCall() => _router.calls.cancel(CallStop.cancelButton);

  // ── Waiting call ────────────────────────────────
  // The name scrolls if it has to. Cancel is always on the screen.
  Widget _buildPendingCall(VaniLook look, PendingCall call) {
    final seconds = call.secondsLeft;
    final said = _talk.where((l) => l.isUser).lastOrNull?.text;
    // Yellow means that nothing happens without a "haan".
    final onCard = call.needsYes ? VaniLook.onAsk : VaniLook.onCard;
    final accent = call.needsYes ? VaniLook.card : VaniLook.count;
    return LayoutBuilder(
      builder: (context, box) {
        final isTight = _isTight(context, box);
        final gap = SizedBox(height: isTight ? 6 : 12);
        return Column(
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
                padding: isTight
                    ? const EdgeInsets.fromLTRB(16, 12, 16, 12)
                    : const EdgeInsets.fromLTRB(20, 20, 20, 16),
                decoration: BoxDecoration(
                  color: call.needsYes ? VaniLook.ask : VaniLook.card,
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
                            style: TextStyle(color: onCard, fontSize: 20),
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
                                color: onCard,
                                fontSize: isTight ? 30 : 36,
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
                        height: isTight ? 52 : 104,
                        child: FittedBox(
                          child: Text(
                            seconds == null ? ' ' : '$seconds',
                            style: TextStyle(
                              color: accent,
                              fontSize: 88,
                              height: 1.1,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      _buildTimeLeft(look, seconds),
                    ],
                    gap,
                    _buildCallMic(
                      accent,
                      onCard,
                      say: call.needsYes
                          ? tr('"Haan" ya "nahi" boliye', 'Say "yes" or "no"')
                          : tr('Rokna ho to "nahi" boliye', 'Say "no" to stop'),
                      tap: tr('Button dabaiye', 'Tap a button'),
                    ),
                    gap,
                    if (call.needsYes)
                      VaniButton(
                        label: tr('Haan, call karo', 'Yes, call'),
                        icon: Icons.call_rounded,
                        color: accent,
                        onColor: VaniLook.onCard,
                        onTap: _router.calls.confirm,
                      )
                    else
                      VaniButton(
                        label: tr('Abhi call karo', 'Call now'),
                        icon: Icons.call_rounded,
                        color: VaniLook.card,
                        onColor: onCard,
                        border: accent,
                        height: isTight ? 52 : 60,
                        fontSize: 20,
                        onTap: _router.calls.confirm,
                      ),
                    gap,
                    VaniButton(
                      label: 'Cancel',
                      icon: Icons.close_rounded,
                      color: VaniLook.cancel,
                      onColor: VaniLook.onCancel,
                      height: isTight ? 64 : 96,
                      fontSize: 30,
                      onTap: _cancelCall,
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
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
          color: VaniLook.count,
          backgroundColor: VaniLook.track,
        ),
      ),
    );
  }

  // ── Several people fit the name ─────────────────
  // The names scroll if they have to. The buttons never do.
  Widget _buildCallChoices(VaniLook look, PendingCall call) {
    final more = VaniButton(
      label: tr('Koi aur', 'Someone else'),
      color: look.background,
      onColor: look.text,
      border: look.softText,
      height: 56,
      fontSize: 20,
      onTap: _router.calls.showMore,
    );
    return LayoutBuilder(builder: (context, box) {
      final isTight = box.maxHeight /
              MediaQuery.textScalerOf(context).scale(1) <
          520;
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
                    fontSize: isTight ? 24 : 32,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (!isTight) ...[
                  const SizedBox(height: 4),
                  Text(
                    tr('Dabaiye, ya boliye "pehla", "doosra"',
                        'Tap, or say "first", "second"'),
                    style: TextStyle(color: look.softText, fontSize: 18),
                  ),
                ],
                const SizedBox(height: 14),
                for (final (i, contact) in call.choices.indexed) ...[
                  _buildContact(look, i, contact),
                  const SizedBox(height: 10),
                ],
                if (isTight && call.hasMore) more,
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        if (!isTight && call.hasMore) ...[more, const SizedBox(height: 12)],
        Row(children: [
          SizedBox(
            width: 100,
            child: VaniButton(
              label: 'Cancel',
              icon: Icons.close_rounded,
              stacked: true,
              color: VaniLook.cancel,
              onColor: VaniLook.onCancel,
              height: isTight ? 68 : 80,
              fontSize: 20,
              onTap: _cancelCall,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              height: isTight ? 68 : 80,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: look.main,
                borderRadius: BorderRadius.circular(40),
              ),
              child: _buildCallMic(
                look.dotOnMain,
                look.onMain,
                say: tr('Naam boliye', 'Say the name'),
                tap: tr('Naam par tap kijiye', 'Tap a name'),
              ),
            ),
          ),
        ]),
      ]);
    });
  }

  Widget _buildContact(VaniLook look, int i, Contact contact) => Material(
        color: look.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: look.line, width: 2),
        ),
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
                    color: look.tint,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${i + 1}',
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      color: look.text,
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
                        tr('Number ka end: ${_lastDigits(contact.number)}',
                            'Number ends in ${_lastDigits(contact.number)}'),
                        style: TextStyle(
                          color: look.softText,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.call_rounded, color: look.main, size: 28),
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
