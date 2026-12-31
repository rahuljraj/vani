// lib/screens/account_screen.dart
//
// Who is logged in, what they allow, log out, and delete the account.

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/vani_look.dart';
import '../core/words.dart';
import '../services/account_service.dart';
import '../services/login_ask.dart';
import 'login_screen.dart';
import 'vani_widgets.dart';

class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _accounts = AccountService.instance;
  bool _isBusy = false;
  String _note = '';
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    unawaited(_update());
  }

  /// The account may have changed on another phone.
  Future<void> _update() async {
    await _accounts.load();
    if (_accounts.account.value == null) return;
    final outcome = await _accounts.refresh();
    if (!mounted) return;
    if (outcome == Outcome.loggedOut || outcome == Outcome.deleted) {
      setState(() => _note = outcomeText(outcome));
    }
  }

  /// One request at a time. [failed] takes the place of the usual words.
  Future<void> _run(Future<Outcome> Function() work,
      {String done = '', String? failed}) async {
    if (!mounted) return; // Closed while a question was open.
    setState(() {
      _isBusy = true;
      _note = '';
    });
    final outcome = await work();
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      _note = switch (outcome) {
        Outcome.done => done,
        Outcome.offline when failed != null => failed,
        _ => outcomeText(outcome),
      };
    });
    if (_note.isEmpty) return;
    // The answer stands at the top. It can be scrolled to once it is drawn.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  void _logIn() {
    setState(() => _note = '');
    Navigator.push(
        context, MaterialPageRoute<void>(builder: (_) => const LoginScreen()));
  }

  Future<void> _logOut() async {
    final choice = await askChoice(
      context,
      tr('Log out karein?', 'Log out?'),
      tr('Aapki baatein, Aapke log aur na samjhe gaye commands is phone mein rahenge. Koi aur yeh phone use karta hai to inhe bhi hata dijiye.',
          'Your chats, your people and the missed commands stay on this phone. If someone else uses this phone, delete them too.'),
      [
        (tr('Log out', 'Log out'), false),
        (tr('Sab hatakar log out', 'Delete and log out'), true),
        (tr('Rehne dijiye', 'Cancel'), false),
      ],
    );
    if (choice != 0 && choice != 1) return;
    await _run(() async {
      await _accounts.logOut();
      await LoginAsk.instance.rest();
      if (choice == 1) await _accounts.clearPhone();
      return Outcome.done;
    }, done: tr('Log out ho gaya.', 'You are logged out.'));
  }

  Future<void> _delete() async {
    final isSure = await confirmDelete(
      context,
      tr('Account hatayein?', 'Delete the account?'),
      tr('Server se aapka account hat jayega. Is phone se aapki baatein, Aapke log aur na samjhe gaye commands bhi. Yeh wapas nahi aa sakta.',
          'Your account is deleted from the server. Your chats, your people and the missed commands are deleted from this phone too. This can\'t be undone.'),
    );
    if (!isSure) return;
    await _run(
      () async {
        final outcome = await _accounts.deleteAccount();
        if (outcome == Outcome.done) await LoginAsk.instance.rest();
        return outcome;
      },
      done: tr(
          'Server ne account hatana shuru kar diya hai. Is phone se sab hat gaya.',
          'The server is now deleting your account. Everything is gone from this phone.'),
      failed: tr(
          'Server se jawab nahi mila, isliye pakka nahi ki account hata. Internet dekhkar dobara try karein.',
          'The server didn\'t answer, so the account may not be deleted. Check the internet and try again.'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final look = VaniLook.of(context);
    return ValueListenableBuilder<Account?>(
      valueListenable: _accounts.account,
      builder: (_, account, __) => VaniPage(
        title: 'Account',
        child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.only(bottom: 10),
            children: [
              if (_note.isNotEmpty)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Text(
                      _note,
                      style: TextStyle(
                          color: look.text,
                          fontSize: 19,
                          height: 1.35,
                          fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              if (account == null)
                ..._buildLoggedOut(look)
              else
                ..._buildLoggedIn(look, account),
            ]),
      ),
    );
  }

  List<Widget> _buildLoggedOut(VaniLook look) => [
        Text(
          tr('Aap login nahi hain. VANI bina login ke bhi chalti hai.',
              'You are not logged in. VANI also works without it.'),
          style: TextStyle(color: look.softText, fontSize: 19, height: 1.4),
        ),
        const SizedBox(height: 16),
        VaniButton(
          label: tr('Login karein', 'Log in'),
          icon: Icons.login_rounded,
          color: look.main,
          onColor: look.onMain,
          onTap: _isBusy ? null : _logIn,
        ),
      ];

  List<Widget> _buildLoggedIn(VaniLook look, Account account) => [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: look.tint,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Google se login hai', 'Logged in with Google'),
                style: TextStyle(color: look.softText, fontSize: 17),
              ),
              if (account.name.isNotEmpty)
                Text(
                  account.name,
                  style: TextStyle(
                      color: look.text,
                      fontSize: 24,
                      fontWeight: FontWeight.w800),
                ),
              Text(account.email,
                  style: TextStyle(color: look.text, fontSize: 18)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SectionTitle(tr('Aapki permission', 'What you allow')),
        // The final words come with the privacy policy. Change
        // AccountService.wordingVersion together with them.
        _buildConsent(
          look,
          account,
          Consent.failedText,
          tr('Na samjhe gaye commands bhejna', 'Send missed commands'),
          tr('VANI jo command na samjhe, uske shabd humein milein, taaki hum use sudhaar sakein. Yeh abhi shuru nahi hua, isliye abhi kuch nahi jaata.',
              'We get the words of commands VANI didn\'t understand, to make her better. This hasn\'t started, so nothing is sent yet.'),
        ),
        if (account.hasAssistant)
          _buildConsent(
            look,
            account,
            Consent.ai,
            tr('AI se madad lena', 'Get help from AI'),
            tr('VANI jo command khud na samjhe, uske shabd ek AI company ko bhejkar samjhe.',
                'When VANI doesn\'t understand a command, its words go to an AI company that does.'),
          ),
        const SizedBox(height: 8),
        VaniRow(
          icon: Icons.logout_rounded,
          title: 'Log out',
          onTap: _isBusy ? () {} : _logOut,
        ),
        VaniRow(
          icon: Icons.delete_outline_rounded,
          title: tr('Account hatayein', 'Delete account'),
          onTap: _isBusy ? () {} : _delete,
        ),
      ];

  Widget _buildConsent(VaniLook look, Account account, Consent consent,
          String title, String text) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: look.panel,
          borderRadius: BorderRadius.circular(24),
          clipBehavior: Clip.antiAlias,
          child: SwitchListTile(
            key: Key(consent.kind),
            value: account.allowed.contains(consent),
            onChanged: _isBusy
                ? null
                : (isOn) =>
                    _run(() => _accounts.allow(consent, isAllowed: isOn)),
            activeTrackColor: look.main,
            activeThumbColor: look.onMain,
            inactiveThumbColor: look.softText,
            inactiveTrackColor: look.background,
            contentPadding: const EdgeInsets.fromLTRB(18, 8, 14, 8),
            title: Text(
              title,
              style: TextStyle(
                  color: look.text, fontSize: 21, fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              text,
              style:
                  TextStyle(color: look.softText, fontSize: 17, height: 1.35),
            ),
          ),
        ),
      );
}
