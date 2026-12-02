import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tablelink_player/src/format.dart';

import 'app_test.dart' show ruven, pumpHome;
import 'features_test.dart' show makeLink;

void main() {
  test('dice sizes come from the formula text', () {
    expect(parseDiceSizes('2d6+1d4+3'), [6, 6, 4]);
    expect(parseDiceSizes('d20'), [20]);
    expect(parseDiceSizes('1d100'), [10, 10]);
    expect(parseDiceSizes('Dex DC 13'), isEmpty);
    expect(parseDiceSizes('Melee +5'), isEmpty);
    expect(parseDiceSizes('12d6 fire'), hasLength(8));      // capped
  });

  test('the dice a roll will use, before FGU rolls it', () async {
    final (link, sent) = await makeLink();
    expect(link.diceFor(ruven, {'kind': 'skill'}, const []), [20]);
    expect(link.diceFor(ruven, {'kind': 'attack'}, const ['ADV']), [20, 20]);
    expect(link.diceFor(ruven, {'kind': 'dice', 'expr': '3d6'}, const []), [6, 6, 6]);
    link.actionTexts[ruven] = {'$ruven.weaponlist.id-00001#damage': '1d8+3 slashing'};
    expect(link.diceFor(ruven, {'kind': 'damage', 'node': '$ruven.weaponlist.id-00001'}, const []), [8]);
    // Damage dice stored on the sheet win (Starfinder sends no button texts).
    link.actionTexts.clear();
    final tree = link.trees[ruven] as Map<String, dynamic>;
    tree['weaponlist'] = {
      'id-00009': {'name': ['string', 'Rail gun'], 'damagelist': {
        'id-00001': {'dice': ['dice', ['d8']], 'bonus': ['number', 2]},
        'id-00002': {'dice': ['dice', ['d6', 'd6']]},
      }},
    };
    expect(link.diceFor(ruven, {'kind': 'damage', 'node': '$ruven.weaponlist.id-00009'}, const []), [8, 6, 6]);
    expect(link.diceFor(ruven, {'kind': 'attack', 'node': '$ruven.weaponlist.id-00009'}, const []), [20]);
    link.ruleset = 'MGT2';
    expect(link.diceFor(ruven, {'kind': 'skill'}, const []), [6, 6]);
  });

  testWidgets('shadows tumble when a roll is sent, then go; can be turned off', (tester) async {
    final (link, sent) = await makeLink();
    await pumpHome(tester, link, const Size(1280, 900));
    expect(find.byKey(const ValueKey('dice-shadows')), findsNothing);
    link.perform(ruven, {'kind': 'skill'}, 'Stealth');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('dice-shadows')), findsOneWidget);
    // They never block taps.
    final ignore = tester.widget<IgnorePointer>(
        find.descendant(of: find.byKey(const ValueKey('dice-shadows')), matching: find.byType(IgnorePointer)).first);
    expect(ignore.ignoring, isTrue);
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.byKey(const ValueKey('dice-shadows')), findsNothing);

    link.setDiceShadows(false);
    link.perform(ruven, {'kind': 'skill'}, 'Stealth');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('dice-shadows')), findsNothing);
  });

  testWidgets("my roll result shows briefly; other players' rolls and history do not", (tester) async {
    final (link, sent) = await makeLink();
    await pumpHome(tester, link, const Size(1280, 900));
    // Someone else's roll, and old messages when connecting: no overlay.
    link.handleMessage({'t': 'chat', 'msgs': [
      {'sender': 'Brakka', 'text': '[SKILL] Athletics [via Tablet 2]', 'dice': [{'type': 'd20', 'result': 11}], 'mod': 4, 'total': 15},
    ]});
    link.handleMessage({'t': 'chat', 'history': true, 'msgs': [
      {'sender': 'Ruven', 'text': '[SKILL] Stealth [via Tablet]', 'dice': [{'type': 'd20', 'result': 3}], 'mod': 5, 'total': 8, 'mine': true},
    ]});
    link.notifyListeners();
    await tester.pump();
    expect(find.byKey(const ValueKey('roll-result')), findsNothing);

    link.handleMessage({'t': 'chat', 'msgs': [
      {'sender': 'Ruven', 'text': '[SKILL] Stealth [via Tablet]', 'mine': true,
       'dice': [{'type': 'd20', 'result': 14}, {'type': 'd20', 'result': 6, 'dropped': true}], 'mod': 5, 'total': 19},
    ]});
    link.notifyListeners();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('roll-result')), findsOneWidget);
    Finder inOverlay(String t) => find.descendant(of: find.byKey(const ValueKey('roll-result')), matching: find.text(t));
    expect(inOverlay('19'), findsOneWidget);         // the total
    expect(inOverlay('14'), findsOneWidget);         // die faces
    expect(inOverlay('Stealth'), findsOneWidget);    // the label
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.byKey(const ValueKey('roll-result')), findsNothing);   // brief: gone by itself
  });
}

