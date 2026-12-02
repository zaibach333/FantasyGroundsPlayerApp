import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_test.dart' show ruven, ruvenTree, lastCmd, pumpHome;
import 'features_test.dart' show makeLink;

const sword = "item.id-00001@Player's Handbook";
const fireBolt = "spell.id-00001@Player's Handbook";
const ranger = "class.id-00001@Player's Handbook";

Map<String, dynamic> libraryMsg() => {
      't': 'library',
      'types': [
        {'type': 'item', 'label': 'Items', 'add': true},
        {'type': 'spell', 'label': 'Spells', 'add': true},
        {'type': 'class', 'label': 'Classes', 'add': false},
      ],
      'records': [
        {'p': sword, 't': 'item', 'n': 'Longsword', 'm': "Player's Handbook", 'sub': 'Weapon'},
        {'p': 'item.id-00002', 't': 'item', 'n': 'Bag of Holding', 'm': '', 'sub': 'Wondrous Item'},
        {'p': fireBolt, 't': 'spell', 'n': 'Fire Bolt', 'm': "Player's Handbook", 'lvl': 0},
        {'p': ranger, 't': 'class', 'n': 'Ranger', 'm': "Player's Handbook"},
      ],
    };

void main() {
  testWidgets('browse, search, read a record and add it', (tester) async {
    final (link, sent) = await makeLink(tree: {
      ...ruvenTree(),
      'powergroup': {
        'id-1': {'name': ['string', 'Ranger Spells'], 'castertype': ['string', 'memorization']},
      },
    });
    await pumpHome(tester, link, const Size(1280, 900));
    await tester.tap(find.byTooltip('Library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));   // page transition; the loading bar never settles
    expect(sent.last, {'t': 'library'});
    expect(find.text('Loading the library...'), findsOneWidget);

    link.handleMessage(libraryMsg());
    link.notifyListeners();
    await tester.pumpAndSettle();
    // Items first, sorted by name
    expect(find.text('Bag of Holding'), findsOneWidget);
    expect(find.text('Longsword'), findsOneWidget);
    expect(find.text('Fire Bolt'), findsNothing);

    await tester.enterText(find.byType(TextField), 'long');
    await tester.pumpAndSettle();
    expect(find.text('Bag of Holding'), findsNothing);

    await tester.tap(find.text('Longsword'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));   // spinner until the record arrives
    expect(sent.last, {'t': 'library_record', 'path': sword});
    link.handleMessage({'t': 'library_record', 'path': sword, 'v': {
      'name': ['string', 'Longsword'], 'damage': ['string', '1d8 slashing'],
      'description': ['formattedtext', '<p>A versatile blade.</p>'],
    }});
    link.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('1d8 slashing'), findsOneWidget);
    expect(find.text('A versatile blade.'), findsOneWidget);

    await tester.tap(find.text('Add to inventory'));
    await tester.pump();
    expect(lastCmd(sent), {'type': 'library_add', 'actor': ruven, 'source': sword});
  });

  testWidgets('spells go to the character\'s spell list; classes are read-only', (tester) async {
    final (link, sent) = await makeLink(tree: {
      ...ruvenTree(),
      'powergroup': {
        'id-1': {'name': ['string', 'Ranger Spells'], 'castertype': ['string', 'memorization']},
        'id-2': {'name': ['string', 'Class Features']},
      },
    });
    await pumpHome(tester, link, const Size(1280, 900));
    await tester.tap(find.byTooltip('Library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));   // page transition; the loading bar never settles
    link.handleMessage(libraryMsg());
    link.notifyListeners();
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ChoiceChip, 'Spells'));
    await tester.pumpAndSettle();
    expect(find.text("Cantrip · Player's Handbook"), findsOneWidget);
    await tester.tap(find.text('Fire Bolt'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));   // spinner until the record arrives
    link.handleMessage({'t': 'library_record', 'path': fireBolt, 'v': {'name': ['string', 'Fire Bolt']}});
    link.notifyListeners();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to my spells'));
    await tester.pump();
    expect(lastCmd(sent), {'type': 'library_add', 'actor': ruven, 'source': fireBolt, 'group': 'Ranger Spells'});

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Classes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ranger'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));   // spinner until the record arrives
    link.handleMessage({'t': 'library_record', 'path': ranger, 'v': {
      'name': ['string', 'Ranger'], 'hddie': ['string', 'd10'],
      'features': {
        'id-1': {'name': ['string', 'Favored Enemy'], 'level': ['number', 1], 'text': ['formattedtext', '<p>You always have Hunter\'s Mark prepared.</p>']},
      },
    }});
    link.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Favored Enemy'), findsOneWidget);
    expect(find.text('Level'), findsOneWidget);                       // a bordered table with a Level column
    expect(find.text("You always have Hunter's Mark prepared."), findsNothing);
    await tester.tap(find.text('Favored Enemy'));
    await tester.pumpAndSettle();
    expect(find.text("You always have Hunter's Mark prepared."), findsOneWidget);
    expect(find.text('d10'), findsOneWidget);                         // facts table (Hddie | d10)
    expect(find.text('Add to inventory'), findsNothing);
    expect(find.text('Add to my spells'), findsNothing);
  });

  testWidgets('an older companion without the library says so', (tester) async {
    final (link, sent) = await makeLink();
    await pumpHome(tester, link, const Size(1280, 900));
    await tester.tap(find.byTooltip('Library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    link.handleMessage({'t': 'error', 'error': 'unknown message: library'});
    link.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.textContaining('too old for the library'), findsOneWidget);
  });

  testWidgets('links on the sheet open the linked record; Esc goes back', (tester) async {
    const race = "race.id-00002@Player's Handbook";
    const alert = "feat.id-00001@Player's Handbook";
    final (link, sent) = await makeLink(tree: {
      ...ruvenTree(),
      'racelink': ['windowreference', ['reference_race', race]],
      'classes': {
        'id-00001': {'name': ['string', 'Ranger'], 'level': ['number', 3],
                     'shortcut': ['windowreference', ['reference_class', ranger]]},
      },
      'featlist': {
        'id-00001': {'name': ['string', 'Alert'], 'shortcut': ['windowreference', ['reference_feat', alert]]},
      },
      'weaponlist': {
        'id-00001': {'name': ['string', 'Longbow'], 'type': ['number', 1],
                     'shortcut': ['windowreference', ['item', '$ruven.inventorylist.id-00001']]},
      },
    });
    await pumpHome(tester, link, const Size(1280, 900));

    // Header: the race and class are links
    await tester.tap(find.text('Wood Elf'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(sent.last, {'t': 'library_record', 'path': race});
    link.handleMessage({'t': 'library_record', 'path': race, 'missing': true});
    link.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.textContaining("isn't shared with players"), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Wood Elf'), findsOneWidget);
    await tester.tap(find.text('Ranger 3'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(sent.last, {'t': 'library_record', 'path': ranger});
    await tester.pageBack();
    await tester.pumpAndSettle();

    // A feat row has a book button; a weapon's link into the inventory doesn't.
    await tester.tap(find.widgetWithText(Tab, 'Features'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Read Alert'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(sent.last, {'t': 'library_record', 'path': alert});
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Read Longbow'), findsNothing);
  });

  testWidgets('weapons open their inventory item; inventory shows details; unidentified stays hidden', (tester) async {
    final (link, sent) = await makeLink(tree: {
      ...ruvenTree(),
      'inventorylist': {
        'id-00001': {'name': ['string', 'Longbow'], 'type': ['string', 'Weapon'], 'count': ['number', 1],
                     'damage': ['string', '1d8 piercing'], 'gmnotes': ['string', 'cursed!']},
        'id-00002': {'name': ['string', 'Cloak of Elvenkind'], 'nonid_name': ['string', 'Grey cloak'],
                     'nonid_notes': ['formattedtext', '<p>A soft grey cloak.</p>'], 'isidentified': ['number', 0],
                     'count': ['number', 1]},
      },
      'weaponlist': {
        'id-00001': {'name': ['string', 'Longbow'], 'type': ['number', 1],
                     'shortcut': ['windowreference', ['item', '$ruven.inventorylist.id-00001']]},
      },
    });
    await pumpHome(tester, link, const Size(1280, 900));
    await tester.tap(find.widgetWithText(Tab, 'Actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Details: Longbow'));
    await tester.pumpAndSettle();
    expect(find.text('1d8 piercing'), findsOneWidget);
    expect(find.text('cursed!'), findsNothing);              // GM notes never shown
    // The sheet reloading (reconnect, FGU restart): wait, don't call it gone.
    final saved = link.trees.remove(ruven);
    link.notifyListeners();
    await tester.pump();
    expect(find.text('Loading the character sheet...'), findsOneWidget);
    link.trees[ruven] = saved;
    // Removed in FGU: say so, by name.
    link.handleMessage({'t': 'patch', 'ops': [{'op': 'del', 'path': '$ruven.inventorylist.id-00001'}]});
    link.notifyListeners();
    await tester.pump();
    expect(find.textContaining("Longbow isn't on Ruven's sheet any more"), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(Tab, 'Inventory'));
    await tester.pumpAndSettle();
    expect(find.text('Cloak of Elvenkind'), findsNothing);   // the sheet shows the unidentified name
    expect(find.text('Grey cloak'), findsOneWidget);
    await tester.tap(find.byTooltip('Details: Grey cloak'));
    await tester.pumpAndSettle();
    expect(find.text('A soft grey cloak.'), findsOneWidget);
    expect(find.text('Cloak of Elvenkind'), findsNothing);
  });
}
