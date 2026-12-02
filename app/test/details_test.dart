import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tablelink_player/src/tree.dart';
import 'package:tablelink_player/src/ui/formatted_text.dart';
import 'package:tablelink_player/src/ui/library_screen.dart';
import 'package:tablelink_player/src/connection.dart';

import 'app_test.dart' show ruven, ruvenTree, pumpHome;
import 'features_test.dart' show makeLink;

const table = '<p>Intro <b>bold</b> text.</p>'
    '<table><tr><td colspan="2"><b>Skill DCs</b></td></tr>'
    '<tr><td>Task</td><td>DC</td></tr>'
    '<tr><td>Easy</td><td>10</td></tr>'
    '<tr><td>Hard</td><td>20</td></tr></table>'
    '<list><li>First</li><li>Second</li></list>'
    '<linklist><link class="reference_classfeature" recordname="class.id-00001.features.id-00002@PHB">Favored Enemy</link></linklist>';

void main() {
  test('parser copes with nesting, attributes and entities', () {
    final root = parseFormatted('<p>A &amp; B</p><table><tr><td colspan="2">x</td></tr></table><p>unclosed <b>bold');
    expect(root.children.map((n) => n.tag), ['p', 'table', 'p']);
    expect(root.children.first.allText, 'A & B');
    final td = root.children[1].children.first.children.first;
    expect(td.attrs['colspan'], '2');
    expect(root.children.last.allText, 'unclosed bold');
    expect(parseFormatted('plain text').children.single.allText, 'plain text');
  });

  testWidgets('tables are drawn with borders; links can be followed', (tester) async {
    String? opened;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: FormattedText(table, onLink: (p, n) => opened = p))),
    ));
    expect(find.byType(Table), findsOneWidget);
    final t = tester.widget<Table>(find.byType(Table));
    expect(t.border?.verticalInside.style, BorderStyle.solid);
    expect(t.children.length, 3);                    // Task/DC, Easy, Hard (the spanning title is its own box)
    expect(find.text('Skill DCs'), findsOneWidget);
    expect(find.text('Hard'), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
    await tester.tap(find.text('Favored Enemy'));
    expect(opened, 'class.id-00001.features.id-00002@PHB');
  });

  testWidgets('a skill shows how its total is made, and the shared rules', (tester) async {
    final (link, sent) = await makeLink(tree: {
      ...ruvenTree(),
      'profbonus': ['number', 2],
      'abilities': {'wisdom': {'score': ['number', 14], 'bonus': ['number', 2]}},
      'skilllist': {
        'id-00001': {'name': ['string', 'Perception'], 'stat': ['string', 'wisdom'], 'prof': ['number', 1],
                     'misc': ['number', 1], 'total': ['number', 6]},
      },
    });
    await pumpHome(tester, link, const Size(1280, 900));
    await tester.tap(find.widgetWithText(Tab, 'Skills'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('How Perception is worked out'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(sent.last, {'t': 'library'});              // looking up the rules
    expect(find.widgetWithText(ListTile, 'Wisdom'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Proficiency'), findsOneWidget);  // prof 1 x prof bonus 2
    expect(find.widgetWithText(ListTile, 'Other'), findsOneWidget);        // 6 - (2 + 2 + 1) = +1
    link.handleMessage({'t': 'library', 'types': [{'type': 'skill', 'label': 'Skills', 'add': false}],
                        'records': [{'p': 'skill.id-00001@PHB', 't': 'skill', 'n': 'Perception', 'm': 'PHB'}]});
    link.notifyListeners();
    await tester.pump();
    expect(sent.last, {'t': 'library_record', 'path': 'skill.id-00001@PHB'});
    link.handleMessage({'t': 'library_record', 'path': 'skill.id-00001@PHB', 'v': {
      'name': ['string', 'Perception'], 'text': ['formattedtext', '<p>Notice things.</p>'],
    }});
    link.notifyListeners();
    await tester.pump();
    expect(find.text('Notice things.'), findsOneWidget);
    expect(ruven, isNotEmpty);
  });

  test('relative links resolve against the record the text is in', () {
    const envoy = 'reference.class.envoy@Starfinder Core Rulebook';
    expect(resolveRecordLink('..features.trueexpertise_ex_20@Starfinder Core Rulebook', envoy),
        'reference.class.envoy.features.trueexpertise_ex_20@Starfinder Core Rulebook');
    expect(resolveRecordLink('...other.id-1', 'class.id-00001.features.id-2'), 'class.id-00001.features.other.id-1');
    expect(resolveRecordLink('..features.x', 'class.id-00001@PHB'), 'class.id-00001.features.x@PHB');   // module from the base
    const absolute = 'reference.classfeature.cautiousexpertise3@Starfinder Core Rulebook';
    expect(resolveRecordLink(absolute, envoy), absolute);
  });

  testWidgets('a relative link in a library record opens the right record', (tester) async {
    const envoy = 'reference.class.envoy@Starfinder Core Rulebook';
    final (link, sent) = await makeLink();
    link.handleMessage({'t': 'library_record', 'path': envoy, 'v': {
      'name': ['string', 'Envoy'],
      'text': ['formattedtext', '<linklist><link class="class_feature" '
          'recordname="..features.trueexpertise_ex_20@Starfinder Core Rulebook">True Expertise (Ex)</link></linklist>'],
    }});
    await tester.pumpWidget(MaterialApp(
      home: LibraryRecordScreen(link: link, entry: LibraryEntry.link(envoy, 'Envoy')),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('True Expertise (Ex)'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(sent.last, {'t': 'library_record',
                       'path': 'reference.class.envoy.features.trueexpertise_ex_20@Starfinder Core Rulebook'});
    expect(find.textContaining("isn't on"), findsNothing);
  });
}

