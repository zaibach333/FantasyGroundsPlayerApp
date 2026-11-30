import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tablelink_player/src/connection.dart';
import 'package:tablelink_player/src/settings.dart';
import 'package:tablelink_player/src/ui/home_screen.dart';

import 'app_test.dart' show ruvenTree, ctView, ruven, goblin, lastCmd, pumpHome;

const wolf = 'combattracker.list.id-00006';

Future<(TableLink, List<Map<String, dynamic>>)> makeLink({String pack = '5e', Map<String, dynamic>? tree, String ruleset = '5E'}) async {
  SharedPreferences.setMockInitialValues({});
  final link = TableLink(await Settings.load());
  final sent = <Map<String, dynamic>>[];
  link.sendHook = sent.add;
  final packJson = pack == 'generic' ? null : jsonDecode(File('../layouts/$pack.json').readAsStringSync());
  final generic = jsonDecode(File('../layouts/generic.json').readAsStringSync());
  for (final m in [
    {'t': 'welcome', 'server': {'name': 'GM-PC'}, 'device': {'id': 'x', 'name': 'Tablet'}, 'actors': [ruven, wolf],
     'status': {'fgu': true, 'synced': true, 'ruleset': ruleset,
                'kinds': ['attack', 'damage', 'power', 'cast', 'skill', 'save', 'check', 'init', 'npcpower', 'npcskill', 'spell']}},
    {'t': 'layouts', 'ruleset': ruleset, 'pack': packJson, 'generic': generic},
    {'t': 'characters', 'list': [{'path': ruven, 'name': 'Ruven', 'holders': []}],
     'companions': [{'path': wolf, 'name': 'Wolf', 'holders': []}]},
    {'t': 'tree', 'path': ruven, 'v': tree ?? ruvenTree()},
    {'t': 'tree', 'path': wolf, 'v': {
      'name': ['string', 'Wolf'], 'hptotal': ['number', 11], 'wounds': ['number', 0], 'ac': ['number', 13],
      'skills': ['string', 'Perception +3, Stealth +4'],
      'abilities': {'dexterity': {'score': ['number', 15], 'bonus': ['number', 2]}},
      'actions': {'id-00001': {'name': ['string', 'Bite'], 'desc': ['string', 'Melee Weapon Attack: +4 to hit. Hit: 7 (2d4 + 2) piercing damage.']}},
    }},
    {'t': 'actor_actions', 'actor': wolf, 'powers': {
      '$wolf.actions.id-00001': [{'type': 'attack', 'label': '+4 to hit'}, {'type': 'damage', 'label': '7 (2d4 + 2) piercing damage'}],
    }},
    {'t': 'ct', 'v': ctView()},
    {'t': 'loot', 'items': [{'path': 'partysheet.treasureparcelitemlist.id-00001', 'name': 'Potion of Healing', 'count': 3, 'type': 'Potion'}]},
  ]) {
    link.handleMessage(jsonDecode(jsonEncode(m)) as Map<String, dynamic>);
  }
  link.state = LinkState.connected;
  return (link, sent);
}

Future<void> selectActor(WidgetTester tester, String name) async {
  await tester.tap(find.byType(DropdownButton<String>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('cast picks a slot level', (tester) async {
    final tree = ruvenTree();
    (tree['powermeta'] as Map)['spellslots2'] = {'max': ['number', 2], 'used': ['number', 0]};
    final (link, sent) = await makeLink(tree: tree);
    await pumpHome(tester, link, const Size(1280, 900));
    await tester.tap(find.text('Cast'));
    await tester.pumpAndSettle();
    expect(find.text('Level 1 slot'), findsOneWidget);
    await tester.tap(find.text('Level 2 slot (upcast)'));
    await tester.pumpAndSettle();
    final cmd = lastCmd(sent);
    expect(cmd['kind'], 'cast');
    expect(cmd['level'], 2);
    expect(cmd['node'], '$ruven.powers.id-00001');
  });

  testWidgets('companion abilities and skills roll', (tester) async {
    final (link, sent) = await makeLink();
    await pumpHome(tester, link, const Size(1280, 900));
    await selectActor(tester, 'Wolf');
    expect(find.text('Bite'), findsOneWidget);
    await tester.tap(find.text('+4 to hit'));
    await tester.pump();
    expect(lastCmd(sent), containsPair('kind', 'npcpower'));
    expect(lastCmd(sent)['index'], 1);
    expect(lastCmd(sent)['actor'], wolf);
    await tester.tap(find.text('Skills'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stealth +4'));
    await tester.pump();
    expect(lastCmd(sent), containsPair('kind', 'npcskill'));
    expect(lastCmd(sent)['bonus'], 4);
  });

  testWidgets('take loot from the party sheet', (tester) async {
    final (link, sent) = await makeLink();
    await pumpHome(tester, link, const Size(1280, 900));
    await tester.tap(find.text('Inventory'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Take'), 200, scrollable: find.byType(Scrollable).at(1));
    await tester.tap(find.text('Take'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '2');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(lastCmd(sent), {'type': 'take_item', 'actor': ruven, 'source': 'partysheet.treasureparcelitemlist.id-00001', 'count': 2});
  });

  testWidgets('advantage and +2 go with the next roll only', (tester) async {
    final (link, sent) = await makeLink();
    await pumpHome(tester, link, const Size(1280, 900));
    await tester.tap(find.widgetWithText(FilterChip, 'DIS'));
    await tester.tap(find.widgetWithText(FilterChip, 'ADV'));   // ADV replaces DIS
    await tester.tap(find.widgetWithText(FilterChip, '+2'));
    await tester.pump();
    await tester.tap(find.text('Attack').first);
    await tester.pump();
    expect((lastCmd(sent)['keys'] as List).toSet(), {'ADV', 'PLUS2'});
    await tester.tap(find.text('Attack').first);
    await tester.pump();
    expect(lastCmd(sent).containsKey('keys'), false);
  });

  testWidgets('own dice toggle is visible on the top bar', (tester) async {
    final (link, sent) = await makeLink();
    await pumpHome(tester, link, const Size(1280, 900));
    expect(find.text('Rolling your own dice'), findsNothing);
    await tester.tap(find.byIcon(Icons.casino_outlined));
    await tester.pumpAndSettle();
    expect(link.settings.ownDice, true);
    expect(find.text('Rolling your own dice'), findsOneWidget);
    expect(find.textContaining('type in your physical dice'), findsOneWidget);
    await tester.tap(find.text('Turn off'));
    await tester.pumpAndSettle();
    expect(link.settings.ownDice, false);
    expect(find.text('Rolling your own dice'), findsNothing);
  });

  testWidgets('own dice: actions ask for manual entry, prompt accepts results', (tester) async {
    final (link, sent) = await makeLink();
    link.settings.ownDice = true;
    await pumpHome(tester, link, const Size(1280, 900));
    await tester.tap(find.text('Skills'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stealth'));
    await tester.pump();
    expect(lastCmd(sent)['manual'], true);

    link.handleMessage({'t': 'rr', 'op': 'open', 'id': 'rr-7', 'actor': ruven, 'desc': '[SKILL] Stealth',
                        'dice': 'd20+5', 'slots': ['d20'], 'manual': true});
    link.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Submit'), findsOneWidget);     // dialog opened by itself
    await tester.enterText(find.byType(TextField).last, '25');
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    expect(find.textContaining('number from 1 to 20'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '17');
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    expect(lastCmd(sent), {'type': 'rr_fill', 'rr': 'rr-7', 'values': [17]});
  });

  testWidgets('generic layout finds weapons, spells, saves and skills (Starfinder-like record)', (tester) async {
    final sf = <String, dynamic>{
      'name': ['string', 'Deckard'],
      'hp': {'total': ['number', 40], 'wounds': ['number', 0]},
      'abilities': {'strength': {'score': ['number', 18], 'bonus': ['number', 4]}},
      'saves': {'fortitude': {'total': ['number', 8]}, 'reflex': {'total': ['number', 5]}},
      'initiative': {'total': ['number', 2]},
      'skilllist': {'id-00001': {'label': ['string', 'Acrobatics'], 'total': ['number', 7]}},
      'weaponlist': {'id-00001': {'name': ['string', 'Laser Pistol']}},
      'spellset': {'id-00001': {'label': ['string', 'Technomancer'], 'levels': {'level1': {'spells': {
        'id-00001': {'name': ['string', 'Magic Missile'], 'actions': {'id-00001': {'type': ['string', 'damage'], 'order': ['number', 1]}}},
      }}}}},
    };
    final (link, sent) = await makeLink(pack: 'generic', tree: sf, ruleset: 'SomethingElse');
    await pumpHome(tester, link, const Size(1280, 900));
    expect(find.text('Laser Pistol'), findsOneWidget);
    await tester.tap(find.text('Attack'));
    await tester.pump();
    expect(lastCmd(sent)['kind'], 'attack');
    await tester.tap(find.text('Damage').last);
    await tester.pump();
    expect(lastCmd(sent), containsPair('kind', 'spell'));
    expect(lastCmd(sent)['node'], '$ruven.spellset.id-00001.levels.level1.spells.id-00001.actions.id-00001');
    await tester.tap(find.text('Skills'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fortitude +8'));
    await tester.pump();
    expect(lastCmd(sent), containsPair('stat', 'fortitude'));
    await tester.tap(find.text('Acrobatics'));
    await tester.pump();
    expect(lastCmd(sent), containsPair('kind', 'skill'));
    expect(find.text('Initiative +2'), findsOneWidget);
  });

  testWidgets('starfinder pack renders and the add dialog lists companions', (tester) async {
    final (link, _) = await makeLink(pack: 'sfrpg', ruleset: 'SFRPG', tree: {
      'name': ['string', 'Deckard'], 'sp': {'current': ['number', 40]}, 'rp': {'current': ['number', 5]},
      'ac': {'totals': {'eac': ['number', 21], 'kac': ['number', 24]}},
    });
    await pumpHome(tester, link, const Size(1280, 900));
    expect(find.text('EAC'), findsOneWidget);
    expect(find.text('24'), findsWidgets);
    link.handleMessage({'t': 'actors', 'actors': [ruven]});
    link.notifyListeners();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add a character'));
    await tester.pumpAndSettle();
    expect(find.text('Companions in combat'), findsOneWidget);
    expect(find.text('Wolf'), findsOneWidget);
    expect(goblin, isNotEmpty);
    expect(find.byType(HomeScreen), findsOneWidget);
  });
}
