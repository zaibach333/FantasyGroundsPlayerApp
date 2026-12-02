import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tablelink_player/src/ui/rules_screens.dart';

import 'app_test.dart' show ruven, ctView, pumpHome;
import 'features_test.dart' show makeLink;

/// Records HapticFeedback calls (they go over the platform channel).
List<String> captureHaptics(WidgetTester tester) {
  final calls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') calls.add('${call.arguments ?? 'vibrate'}');
    return null;
  });
  return calls;
}

Map<String, dynamic> ctWithActive(String name, {int round = 2}) {
  final v = jsonDecode(jsonEncode(ctView())) as Map<String, dynamic>;
  v['round'] = round;
  for (final e in v['entries'] as List) {
    e['active'] = e['name'] == name;
  }
  return v;
}

void main() {
  test('effect labels are split into names and explained codes', () {
    final c = parseEffect('Bless; ATK: 1d4; SAVE: 1d4; ADVATK; Prone; FOO: 3');
    expect([for (final x in c) if (x.isName) x.text], ['Bless', 'Prone']);
    expect(c[1].meaning, '1d4 to attack rolls');
    expect(c[3].meaning, 'advantage on attack rolls');
    expect(c[5].code, 'FOO');
    expect(c[5].meaning, '');                       // unknown code: shown as is
  });

  testWidgets('a light tick when a roll is sent', (tester) async {
    final haptics = captureHaptics(tester);
    final (link, sent) = await makeLink();
    await pumpHome(tester, link, const Size(1280, 900));
    await tester.tap(find.widgetWithText(Tab, 'Skills'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stealth').first);
    await tester.pump();
    expect(sent.last['cmd']['type'], 'perform');
    expect(haptics, ['HapticFeedbackType.lightImpact']);
    // Turned off from the menu: no more ticks.
    link.setVibrate(false);
    link.perform(ruven, {'kind': 'skill'}, 'Stealth');
    expect(haptics.length, 1);
  });

  testWidgets("your turn: banner, buzz, and the sheet switches to that character", (tester) async {
    final haptics = captureHaptics(tester);
    final (link, sent) = await makeLink();
    link.handleMessage({'t': 'ct', 'v': ctWithActive('Goblin')});
    await pumpHome(tester, link, const Size(1280, 900));
    expect(find.textContaining("it's your turn"), findsNothing);

    link.handleMessage({'t': 'ct', 'v': ctWithActive('Ruven')});
    link.notifyListeners();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text("Ruven, it's your turn!"), findsOneWidget);
    expect(haptics.first, 'vibrate');               // a longer buzz than the roll tick
    expect(haptics.where((h) => h == 'HapticFeedbackType.heavyImpact').length, 2);

    // The same CT update again (e.g. HP changed) is not a new turn.
    haptics.clear();
    link.handleMessage({'t': 'ct', 'v': ctWithActive('Ruven')});
    await tester.pump(const Duration(milliseconds: 500));
    expect(haptics, isEmpty);
    // Ruven again next round is.
    link.handleMessage({'t': 'ct', 'v': ctWithActive('Ruven', round: 3)});
    await tester.pump(const Duration(milliseconds: 500));
    expect(haptics, isNotEmpty);
    await tester.pump(const Duration(seconds: 9));   // the banner goes away by itself
  });

  testWidgets('handouts: a notice to open it, and a list in the library', (tester) async {
    final (link, sent) = await makeLink();
    await pumpHome(tester, link, const Size(1280, 900));
    link.handleMessage({'t': 'handout', 'path': 'encounter.id-00001', 'name': 'A Letter from the Mayor',
                        'rtype': 'story', 'picture': ''});
    await tester.pumpAndSettle();
    expect(find.text('New handout: A Letter from the Mayor'), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(sent.last, {'t': 'library_record', 'path': 'encounter.id-00001'});
    link.handleMessage({'t': 'library_record', 'path': 'encounter.id-00001', 'v': {
      'name': ['string', 'A Letter from the Mayor'],
      'text': ['formattedtext', '<p>Brave adventurers, our village needs your help.</p>'],
    }});
    link.notifyListeners();
    await tester.pump();
    expect(find.text('Brave adventurers, our village needs your help.'), findsOneWidget);
    await tester.pageBack();
    await tester.pump(const Duration(seconds: 11));

    await tester.tap(find.byTooltip('Library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('SHARED BY THE GM'), findsOneWidget);
    expect(find.text('A Letter from the Mayor'), findsOneWidget);
  });

  testWidgets('tapping an effect in the combat tracker explains it', (tester) async {
    final (link, sent) = await makeLink();
    await pumpHome(tester, link, const Size(1280, 900));
    await tester.tap(find.text('Prone'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(sent.last, {'t': 'library'});
    link.handleMessage({'t': 'library', 'types': [{'type': 'condition', 'label': 'Conditions', 'add': false}],
                        'records': [{'p': 'condition.id-00003@PHB', 't': 'condition', 'n': 'Prone', 'm': 'PHB'}]});
    link.notifyListeners();
    await tester.pump();
    expect(sent.last, {'t': 'library_record', 'path': 'condition.id-00003@PHB'});
    link.handleMessage({'t': 'library_record', 'path': 'condition.id-00003@PHB', 'v': {
      'name': ['string', 'Prone'], 'text': ['formattedtext', '<p>Your only movement option is to crawl.</p>'],
    }});
    link.notifyListeners();
    await tester.pump();
    expect(find.text('Your only movement option is to crawl.'), findsOneWidget);
  });
}
