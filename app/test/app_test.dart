import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tablelink_player/src/connection.dart';
import 'package:tablelink_player/src/format.dart';
import 'package:tablelink_player/src/settings.dart';
import 'package:tablelink_player/src/tree.dart';
import 'package:tablelink_player/src/ui/home_screen.dart';

const ruven = 'charsheet.id-00001';
const goblin = 'combattracker.list.id-00003';

Map<String, dynamic> ruvenTree() => {
      'name': ['string', 'Ruven'],
      'race': ['string', 'Wood Elf'],
      'classes': {
        'id-00001': {'name': ['string', 'Ranger'], 'level': ['number', 3]}
      },
      'hp': {'total': ['number', 25], 'wounds': ['number', 4], 'temporary': ['number', 0]},
      'defenses': {'ac': {'total': ['number', 14]}},
      'initiative': {'total': ['number', 3]},
      'abilities': {
        'dexterity': {'score': ['number', 17], 'bonus': ['number', 3], 'save': ['number', 5], 'saveprof': ['number', 1]},
      },
      'weaponlist': {
        'id-00001': {'name': ['string', 'Longbow'], 'properties': ['string', 'Ammunition'], 'ammo': ['number', 2], 'maxammo': ['number', 40]},
      },
      'skilllist': {
        'id-00001': {'name': ['string', 'Stealth'], 'stat': ['string', 'dexterity'], 'total': ['number', 5], 'prof': ['number', 1]},
      },
      'powers': {
        'id-00001': {
          'name': ['string', "Hunter's Mark"],
          'group': ['string', 'Spells'],
          'level': ['number', 1],
          'actions': {
            'id-00001': {'type': ['string', 'effect'], 'label': ['string', "Hunter's Mark; (C)"], 'order': ['number', 1]}
          },
        }
      },
      'powermeta': {
        'spellslots1': {'max': ['number', 3], 'used': ['number', 1]}
      },
      'notes': ['string', 'Owes Gundren 10gp'],
    };

Map<String, dynamic> ctView() => {
      'round': 2,
      'entries': [
        {'path': 'combattracker.list.id-00001', 'name': 'Ruven', 'record': ruven, 'pc': true, 'faction': 'friend',
         'active': true, 'init': 17, 'status': '', 'hp': {'total': 25, 'wounds': 4, 'temp': 0}, 'ac': 14,
         'effects': [], 'targets': []},
        {'path': goblin, 'name': 'Goblin', 'record': '', 'pc': false, 'faction': 'foe', 'active': false, 'init': 15,
         'status': 'Healthy', 'effects': ['Prone'], 'targets': []},
      ],
    };

Future<(TableLink, List<Map<String, dynamic>>)> makeLink() async {
  SharedPreferences.setMockInitialValues({});
  final link = TableLink(await Settings.load());
  final sent = <Map<String, dynamic>>[];
  link.sendHook = sent.add;
  final pack = jsonDecode(File('../layouts/5e.json').readAsStringSync());
  final generic = jsonDecode(File('../layouts/generic.json').readAsStringSync());
  for (final m in [
    {'t': 'welcome', 'server': {'name': 'GM-PC'}, 'device': {'id': 'x', 'name': 'Tablet'}, 'actors': [ruven],
     'status': {'fgu': true, 'synced': true, 'ruleset': '5E'}},
    {'t': 'layouts', 'ruleset': '5E', 'pack': pack, 'generic': generic},
    {'t': 'characters', 'list': [{'path': ruven, 'name': 'Ruven', 'holders': ['Tablet']}]},
    {'t': 'tree', 'path': ruven, 'v': ruvenTree()},
    {'t': 'ct', 'v': ctView()},
    {'t': 'chat', 'msgs': [], 'history': true},
  ]) {
    link.handleMessage(jsonDecode(jsonEncode(m)) as Map<String, dynamic>);
  }
  link.state = LinkState.connected;
  return (link, sent);
}

Future<void> pumpHome(WidgetTester tester, TableLink link, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: ListenableBuilder(
      listenable: link,
      builder: (context, _) => HomeScreen(link: link, dark: true, onToggleDark: () {}),
    ),
  ));
  await tester.pumpAndSettle();
}

Map<String, dynamic> lastCmd(List<Map<String, dynamic>> sent) =>
    sent.lastWhere((m) => m['t'] == 'cmd')['cmd'] as Map<String, dynamic>;

void main() {
  test('tree helpers', () {
    final t = <String, dynamic>{};
    putNode(t, 'a.b.c', ['number', 3]);
    expect(numAt(t, 'a.b.c'), 3);
    putNode(t, 'a.x', []);
    expect(getNode(t, 'a.x'), isA<Map>());
    deleteNode(t, 'a.b');
    expect(getNode(t, 'a.b.c'), isNull);
    expect(fillTemplate({'kind': 'skill', 'node': '{node}'}, {'node': 'p.q'}), {'kind': 'skill', 'node': 'p.q'});
  });

  test('formatted text', () {
    expect(formattedToPlain('<p>One &amp; two</p><list><li>a</li><li>b</li></list>'), 'One & two\n\n• a\n• b');
    expect(signed(3), '+3');
    expect(signed(-1), '-1');
  });

  testWidgets('wide layout: drag an attack onto a goblin', (tester) async {
    final (link, sent) = await makeLink();
    await pumpHome(tester, link, const Size(1280, 800));
    expect(find.text('Longbow'), findsOneWidget);
    expect(find.text('21/25'), findsWidgets);   // header HP and CT

    final attack = find.text('Attack').first;
    final target = find.text('Goblin');
    final gesture = await tester.startGesture(tester.getCenter(attack));
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.moveTo(tester.getCenter(target));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    final cmd = lastCmd(sent);
    expect(cmd['type'], 'perform');
    expect(cmd['kind'], 'attack');
    expect(cmd['node'], '$ruven.weaponlist.id-00001');
    expect(cmd['targets'], [goblin]);
  });

  testWidgets('buttons show what they roll', (tester) async {
    final (link, sent) = await makeLink();
    link.handleMessage({'t': 'action_texts', 'actor': ruven, 'texts': {
      '$ruven.weaponlist.id-00001#attack': '+7',
      '$ruven.weaponlist.id-00001#damage': '1d8+3 piercing',
    }});
    await pumpHome(tester, link, const Size(1280, 800));
    expect(find.text('Attack +7'), findsOneWidget);
    expect(find.text('Damage 1d8+3 piercing'), findsOneWidget);
  });

  testWidgets('buttons fall back to the action formula, long text goes to the tooltip', (tester) async {
    final tree = jsonDecode(jsonEncode(ruvenTree())) as Map<String, dynamic>;
    ((tree['powers'] as Map)['id-00001']['actions'] as Map)['id-00002'] = <String, dynamic>{
      'type': ['string', 'damage'], 'order': ['number', 2],
      'damagelist': {
        'id-00001': {'dice': ['dice', ['d6', 'd6']], 'bonus': ['number', 3], 'type': ['string', 'fire']},
        'id-00002': {'dice': ['dice', ['d8', 'd8', 'd8', 'd8']], 'type': ['string', 'radiant, magic, silver, cold iron']},
      },
    };
    final (link, sent) = await makeLink();
    link.handleMessage({'t': 'tree', 'path': ruven, 'v': tree});
    await pumpHome(tester, link, const Size(1280, 800));
    const full = 'Damage 2d6+3 fire + 4d8 radiant, magic, silver, cold iron';
    expect(find.text(full), findsOneWidget);   // the chip text (shown cut short with ...)
    final tip = tester.widget<Tooltip>(find.ancestor(of: find.text(full), matching: find.byType(Tooltip)).first);
    expect(tip.message, contains(full));
  });

  testWidgets('HP can be changed from the header on any tab', (tester) async {
    final (link, sent) = await makeLink();
    await pumpHome(tester, link, const Size(1280, 800));
    await tester.tap(find.text('Skills'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Change hit points'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Damage'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '5');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(lastCmd(sent), {'type': 'set_value', 'actor': ruven, 'path': '$ruven.hp.wounds', 'vtype': 'number', 'value': 9});
    expect(find.text('16 / 25'), findsOneWidget);   // 25 - 9 wounds, updated in the open editor
    await tester.tap(find.text('Set current'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '25');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(lastCmd(sent)['value'], 0);
  });

  testWidgets('tap a skill and a save', (tester) async {
    final (link, sent) = await makeLink();
    await pumpHome(tester, link, const Size(1280, 800));
    await tester.tap(find.text('Skills'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stealth'));
    await tester.pump();
    expect(lastCmd(sent), containsPair('kind', 'skill'));
    expect(lastCmd(sent)['node'], '$ruven.skilllist.id-00001');
    await tester.tap(find.text('Save +5'));
    await tester.pump();
    expect(lastCmd(sent), containsPair('kind', 'save'));
    expect(lastCmd(sent)['stat'], 'dexterity');
  });

  testWidgets('narrow layout: target from the combat tab, prompts, patches', (tester) async {
    final (link, sent) = await makeLink();
    await pumpHome(tester, link, const Size(420, 860));
    await tester.tap(find.text('Combat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Goblin'));
    await tester.pumpAndSettle();
    expect(lastCmd(sent), {'type': 'set_targets', 'actor': ruven, 'targets': [goblin]});
    expect(find.text('1 targeted'), findsOneWidget);

    link.handleMessage({'t': 'rr', 'op': 'open', 'id': 'rr-1', 'actor': ruven, 'desc': '[SKILL] Perception', 'dice': 'd20+5'});
    link.notifyListeners();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Roll'));
    await tester.pump();
    expect(lastCmd(sent), {'type': 'rr_roll', 'rr': 'rr-1'});

    link.handleMessage({'t': 'patch', 'ops': [{'op': 'set', 'path': '$ruven.hp.wounds', 'v': ['number', 10]}]});
    link.notifyListeners();
    await tester.tap(find.text('Sheet'));
    await tester.pumpAndSettle();
    expect(find.text('15/25'), findsOneWidget);
  });

  testWidgets('spell slots and editing notes', (tester) async {
    final (link, sent) = await makeLink();
    await pumpHome(tester, link, const Size(1280, 800));
    expect(find.text("Effect: Hunter's Mark"), findsOneWidget);
    await tester.tap(find.text("Effect: Hunter's Mark"));
    await tester.pump();
    expect(lastCmd(sent), {'kind': 'power', 'node': '$ruven.powers.id-00001.actions.id-00001',
                           'type': 'perform', 'actor': ruven, 'targets': []});
    await tester.tap(find.byTooltip('Available').first);
    await tester.pump();
    expect(lastCmd(sent), containsPair('path', '$ruven.powermeta.spellslots1.used'));
    expect(lastCmd(sent)['value'], 2);
  });
}
