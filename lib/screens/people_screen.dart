// lib/screens/people_screen.dart
//
// Choose who appears on the home screen for a call with one tap.

import 'package:flutter/material.dart';

import '../core/vani_look.dart';
import '../services/contacts_service.dart';
import '../services/people.dart';
import 'vani_widgets.dart';

class PeopleScreen extends StatefulWidget {
  const PeopleScreen({super.key});

  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  List<Contact> _contacts = const [];
  bool _isLoading = true, _mayRead = true;
  String _search = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await ContactsService.instance.all();
    if (!mounted) return;
    setState(() {
      _contacts = all ?? const [];
      _mayRead = all != null;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final look = VaniLook.of(context);
    return VaniPage(
      title: 'Aapke log',
      child: ValueListenableBuilder<List<Contact>>(
        valueListenable: People.instance.list,
        builder: (_, chosen, __) {
          final people = People.instance;
          final words = _search.trim().toLowerCase();
          final others = [
            for (final c in _contacts)
              if (!people.has(c) && c.name.toLowerCase().contains(words)) c,
          ];
          return Column(children: [
            SearchBox('Naam dhundhiye',
                onChanged: (text) => setState(() => _search = text)),
            const SizedBox(height: 12),
            Expanded(
              child: CustomScrollView(slivers: [
                SliverList.list(children: [
                  if (words.isEmpty)
                    for (final c in chosen)
                      _buildPerson(look, c, isChosen: true),
                  if (people.isFull)
                    _buildNote(look,
                        '${People.most} log ho gaye. Naya jodne ke liye pehle kisi ko hataiye.')
                  else if (!_isLoading && !_mayRead)
                    _buildNote(look,
                        'Contacts dekhne ki permission nahi hai. Phone ki Settings mein VANI ko Contacts ki permission dijiye.')
                  else if (!_isLoading && others.isEmpty)
                    _buildNote(look, 'Koi contact nahi mila.'),
                ]),
                if (!people.isFull)
                  SliverList.builder(
                    itemCount: others.length,
                    itemBuilder: (_, i) =>
                        _buildPerson(look, others[i], isChosen: false),
                  ),
              ]),
            ),
          ]);
        },
      ),
    );
  }

  Widget _buildNote(VaniLook look, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
        child: Text(text,
            style: TextStyle(color: look.softText, fontSize: 19, height: 1.35)),
      );

  Widget _buildPerson(VaniLook look, Contact c, {required bool isChosen}) {
    final people = People.instance;
    void change() => isChosen ? people.remove(c) : people.add(c);
    return VaniRow(
      key: ValueKey('${c.name}/${c.number}'),
      icon: Icons.person_rounded,
      title: c.name,
      subtitle: c.number,
      isOn: isChosen,
      onTap: change,
      sign: Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Text(
          isChosen ? 'Hatayein' : 'Jodein',
          style: TextStyle(
            color: isChosen ? look.danger : look.main,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
