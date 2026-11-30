import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_test.dart' show ruven, ruvenTree, lastCmd, pumpHome;
import 'features_test.dart' show makeLink, wolf;

Map<String, dynamic> druid() => {
      ...ruvenTree(),
      'classes': {
        'id-00001': {'name': ['string', 'Ranger'], 'level': ['number', 5]}
      },
      'profbonus': ['number', 3],
      'abilities': {
        'wisdom': {'score': ['number', 16], 'bonus': ['number', 3]},
      },
      'polymorphism': {
        'id-00001': {'DisplayText': ['string', 'Wolf (beast)'], 'valid': ['number', 1]},
        'id-00002': {'DisplayText': ['string', 'Brown Bear (beast)'], 'valid': ['number', 1]},
      },
    };

void main() {
  testWidgets('shapeshift panel only with the Polymorphism extension', (tester) async {
    final (link, sent) = await makeLink(tree: druid());
    link.kinds = ['attack', 'damage'];             // FGU without Polymorphism
    await pumpHome(tester, link, const Size(1280, 900));
    expect(find.text('Transform'), findsNothing);
  });

  testWidgets('transform, switch to the form, revert', (tester) async {
    final (link, sent) = await makeLink(tree: druid());
    link.kinds = ['attack', 'damage', 'shapeshift'];
    link.handleMessage({'t': 'shape_info', 'actor': ruven, 'filters': ['Wild Shape']});
    await pumpHome(tester, link, const Size(1280, 900));
    await tester.tap(find.text('Brown Bear (beast)'));   // the form picker (first form, sorted)
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wolf (beast)').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transform'));
    await tester.pump();
    expect(lastCmd(sent), {'type': 'perform', 'kind': 'shapeshift', 'actor': ruven, 'op': 'on',
                           'form': 'Wolf (beast)', 'filter': 'Wild Shape', 'targets': <String>[]});

    // FGU swaps the character's CT entry for the form; the device gets it and switches to it
    const form = 'combattracker.list.id-00099';
    link.handleMessage({'t': 'tree', 'path': form, 'v': {
      'name': ['string', 'Wolf'], 'hptotal': ['number', 11], 'wounds': ['number', 0],
      'polymorphism_originator': ['string', ruven],
    }});
    link.handleMessage({'t': 'actors', 'actors': [ruven, wolf, form]});
    link.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text("Wolf (Ruven's form)"), findsWidgets);
    expect(find.text('Ruven is shapeshifted into this form'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Revert'));
    await tester.pump();
    expect(lastCmd(sent)['op'], 'off');
    expect(lastCmd(sent)['actor'], ruven);
  });

  testWidgets('a companion can be linked to a character and fill its summon stats', (tester) async {
    final (link, sent) = await makeLink(tree: druid());
    link.handleMessage({'t': 'characters', 'list': [{'path': ruven, 'name': 'Ruven', 'holders': []}],
                        'companions': [{'path': wolf, 'name': 'Wolf', 'holders': [], 'linked_to': ruven, 'linked_name': 'Ruven'}]});
    final wolfTree = Map<String, dynamic>.from(link.trees[wolf] as Map);
    wolfTree['summon'] = ['number', 1];
    wolfTree['summon_level'] = ['number', 0];
    link.handleMessage({'t': 'tree', 'path': wolf, 'v': wolfTree});
    await pumpHome(tester, link, const Size(1280, 900));
    await tester.tap(find.byType(DropdownButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wolf').last);
    await tester.pumpAndSettle();
    expect(find.text('Belongs to'), findsOneWidget);

    await tester.tap(find.widgetWithText(Tab, 'HP'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fill from Ruven'));
    await tester.pump();
    final sets = {for (final m in sent.where((m) => m['t'] == 'cmd' && m['cmd']['type'] == 'set_value'))
                    (m['cmd']['path'] as String).split('.').last: m['cmd']['value']};
    expect(sets, {'summon': 1, 'summon_level': 5, 'summon_mod': 3, 'summon_pb': 3, 'summon_attack': 6, 'summon_dc': 14});
  });
}
