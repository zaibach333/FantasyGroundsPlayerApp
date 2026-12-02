import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tablelink_player/src/power_uses.dart';

import 'app_test.dart' show ruven, ruvenTree, lastCmd, pumpHome;
import 'features_test.dart' show makeLink;

Map<String, dynamic> powersNode() => {
      'id-1': {'name': ['string', 'Cure Wounds'], 'group': ['string', 'Spells'], 'level': ['number', 1],
               'prepared': ['number', 1], 'cast': ['number', 0]},
      'id-2': {'name': ['string', 'Action Surge'], 'group': ['string', 'Class Features'],
               'prepared': ['number', 2], 'cast': ['number', 1], 'usesperiod': ['string', 'enc']},
      'id-3': {'name': ['string', 'Flurry of Blows'], 'group': ['string', 'Ki'], 'cast': ['number', 1]},
      'id-4': {'name': ['string', 'Patient Defense'], 'group': ['string', 'Ki'], 'cast': ['number', 2]},
      'id-5': {'name': ['string', 'Darkvision'], 'group': ['string', 'Class Features']},
      'id-6': {'name': ['string', 'Lucky'], 'prepared': ['number', 3], 'cast': ['number', 0]},  // no group record
    };

Map<String, dynamic> groupsNode() => {
      'id-1': {'name': ['string', 'Spells'], 'castertype': ['string', 'memorization']},
      'id-2': {'name': ['string', 'Class Features']},
      'id-3': {'name': ['string', 'Ki'], 'uses': ['number', 5], 'usesperiod': ['string', 'enc']},
    };

void main() {
  group('powerUsesFor', () {
    final uses = powerUsesFor(powersNode(), groupsNode(), PowerUsesSpec(null));

    test('spells in a caster group have no counter', () {
      expect(uses.containsKey('id-1'), isFalse);
    });

    test('a power with its own uses', () {
      final u = uses['id-2']!;
      expect([u.max, u.spent, u.left, u.pooled, u.period], [2, 1, 1, false, 'enc']);
      expect(u.tap(2), 2);     // spend the next one
      expect(u.tap(1), 0);     // tap a spent pip: give one back
    });

    test('a shared pool adds up what every power in the group spent', () {
      final a = uses['id-3']!, b = uses['id-4']!;
      expect([a.max, a.spent, a.left, a.pooled], [5, 3, 2, true]);
      expect([b.max, b.spent], [5, 3]);
      expect(a.tap(4), 2);     // Flurry spends: its own cast 1 -> 2
      expect(b.tap(1), 1);     // Patient Defense gives one back: 2 -> 1
    });

    test('a pool with nothing left cannot be spent', () {
      final p = powersNode();
      p['id-3']['cast'] = ['number', 3];
      final u = powerUsesFor(p, groupsNode(), PowerUsesSpec(null))['id-3']!;
      expect(u.left, 0);
      expect(u.tap(6), isNull);     // spending past the pool does nothing
      expect(u.tap(5), 2);          // tapping a spent pip gives one back
    });

    test('powers without uses, and powers without a group record', () {
      expect(uses.containsKey('id-5'), isFalse);
      expect(uses['id-6']!.max, 3);
    });
  });

  testWidgets('tapping a pip spends a use through set_value', (tester) async {
    final (link, sent) = await makeLink(tree: {...ruvenTree(), 'powers': powersNode(), 'powergroup': groupsNode()});
    await pumpHome(tester, link, const Size(1280, 900));
    await tester.tap(find.widgetWithText(Tab, 'Actions'));
    await tester.pumpAndSettle();

    // Action Surge: 2 pips, 1 spent. Tap the second to spend it.
    await tester.tap(find.byKey(const ValueKey('pip-powers.id-2-2')));
    await tester.pump();
    expect(lastCmd(sent),
        {'type': 'set_value', 'actor': ruven, 'path': '$ruven.powers.id-2.cast', 'vtype': 'number', 'value': 2});

    // Ki pool (5): pips are shared between both Ki powers.
    expect(find.byKey(const ValueKey('pip-powers.id-3-5')), findsOneWidget);
    expect(find.byKey(const ValueKey('pip-powers.id-4-5')), findsOneWidget);
    // Spells use slots, not pips.
    expect(find.byKey(const ValueKey('pip-powers.id-1-1')), findsNothing);
  });
}
