import 'package:flutter/material.dart';

import '../connection.dart';
import '../format.dart';
import '../tree.dart';
import 'drag.dart';
import 'edit_dialogs.dart';
import 'sheet_view.dart';
import 'sheet_widgets.dart';

// ---------------------------------------------------------------- portraits

/// A character portrait or token from the GM's computer, or an initial.
class Portrait extends StatelessWidget {
  const Portrait({super.key, required this.link, required this.tokenKey, required this.name, this.size = 40});
  final TableLink link;
  final String tokenKey;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final img = link.image(tokenKey);
    final bytes = img?.bytes;
    return CircleAvatar(
      radius: size / 2,
      backgroundImage: bytes != null ? MemoryImage(bytes) : null,
      child: bytes == null ? Text(name.isEmpty ? '?' : name[0].toUpperCase()) : null,
    );
  }
}

// ---------------------------------------------------------------- physical dice

/// Type in physical dice results for a pending roll, one box per die.
Future<void> showDiceEntry(BuildContext context, TableLink link, RollPrompt p) async {
  final values = await showDialog<List<int>>(
    context: context,
    builder: (context) => _DiceEntryDialog(prompt: p),
  );
  if (values != null) link.fillPrompt(p, values);
}

class _DiceEntryDialog extends StatefulWidget {
  const _DiceEntryDialog({required this.prompt});
  final RollPrompt prompt;

  @override
  State<_DiceEntryDialog> createState() => _DiceEntryDialogState();
}

class _DiceEntryDialogState extends State<_DiceEntryDialog> {
  late final controllers = [for (final _ in widget.prompt.slots) TextEditingController()];
  String? error;

  int _sides(String die) => int.tryParse(die.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  void _submit() {
    final out = <int>[];
    for (var i = 0; i < controllers.length; i++) {
      final n = int.tryParse(controllers[i].text.trim());
      final sides = _sides(widget.prompt.slots[i]);
      if (n == null || n < 1 || (sides > 0 && n > sides)) {
        setState(() => error = 'Die ${i + 1} (${widget.prompt.slots[i]}) needs a number from 1 to $sides.');
        return;
      }
      out.add(n);
    }
    Navigator.pop(context, out);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.prompt;
    return AlertDialog(
      title: Text(p.desc.isEmpty ? 'Enter your dice' : cleanRollText(p.desc)),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (p.dice.isNotEmpty) Text('Roll ${p.dice}'),
          const SizedBox(height: 12),
          Wrap(spacing: 12, runSpacing: 12, children: [
            for (var i = 0; i < p.slots.length; i++)
              SizedBox(
                width: 84,
                child: TextField(
                  controller: controllers[i],
                  autofocus: i == 0,
                  keyboardType: TextInputType.number,
                  textInputAction: i == p.slots.length - 1 ? TextInputAction.done : TextInputAction.next,
                  onSubmitted: (_) => i == p.slots.length - 1 ? _submit() : null,
                  decoration: InputDecoration(labelText: p.slots[i], border: const OutlineInputBorder()),
                ),
              ),
          ]),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Later')),
        FilledButton(onPressed: _submit, child: const Text('Submit')),
      ],
    );
  }
}

// ---------------------------------------------------------------- party loot

class LootWidget extends StatelessWidget {
  const LootWidget({super.key, required this.ctx, required this.spec});
  final SheetCtx ctx;
  final Map<String, dynamic> spec;

  Future<void> _take(BuildContext context, LootItem item) async {
    var count = 1;
    if (item.count > 1) {
      final n = await editNumber(context, 'Take how many ${item.name}?', item.count,
          help: 'The party has ${item.count}.');
      if (n == null || n < 1) return;
      count = n.toInt().clamp(1, item.count);
    }
    ctx.link.takeItem(ctx.actor, item, count);
  }

  @override
  Widget build(BuildContext context) {
    final loot = ctx.link.loot;
    return Section(
      title: (spec['title'] as String?) ?? 'Party loot',
      child: loot.isEmpty
          ? Text('Nothing on the party sheet. Items the GM puts in the party inventory show up here.',
              style: Theme.of(context).textTheme.bodySmall)
          : Card(
              margin: EdgeInsets.zero,
              child: Column(children: [
                for (final item in loot)
                  ListTile(
                    leading: const Icon(Icons.inventory_2_outlined),
                    title: Text(item.name),
                    subtitle: item.type.isEmpty ? null : Text(item.type),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (item.count > 1) Text('×${item.count}  '),
                      FilledButton.tonal(onPressed: () => _take(context, item), child: const Text('Take')),
                    ]),
                  ),
              ]),
            ),
    );
  }
}

// ---------------------------------------------------------------- NPC companions

/// An NPC's traits and actions (5E text blocks), with a chip for every roll
/// FGU found in the text: "+4 to hit", "7 (2d4 + 2) piercing damage"...
class NpcPowersWidget extends StatelessWidget {
  const NpcPowersWidget({super.key, required this.ctx, required this.spec});
  final SheetCtx ctx;
  final Map<String, dynamic> spec;

  IconData _icon(String type) => switch (type) {
        'attack' => Icons.gps_fixed,
        'damage' => Icons.flare,
        'heal' => Icons.healing,
        'powersave' => Icons.shield,
        'effect' => Icons.bolt,
        _ => Icons.casino,
      };

  @override
  Widget build(BuildContext context) {
    final lists = [for (final l in (spec['lists'] as List? ?? const [])) if (l is Map) l];
    final parsed = ctx.link.actorActions[ctx.actor] ?? const {};
    final sections = <Widget>[];
    for (final l in lists) {
      final path = '${l['path']}';
      final items = childrenOf(ctx.node(path)).entries.where((e) => e.value is Map).toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      if (items.isEmpty) continue;
      sections.add(Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: Text('${l['title']}', style: Theme.of(context).textTheme.titleSmall),
      ));
      sections.add(Card(
        margin: EdgeInsets.zero,
        child: Column(children: [
          for (final e in items)
            _npcPower(context, '$path.${e.key}', e.value, parsed[ctx.abs('$path.${e.key}')] ?? const []),
        ]),
      ));
    }
    if (sections.isEmpty) return const SizedBox.shrink();
    return Section(
      title: spec['title'] as String?,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: sections),
    );
  }

  Widget _npcPower(BuildContext context, String rel, Object? power, List<Map<String, dynamic>> actions) {
    final name = textAt(power, 'name');
    final desc = formattedToPlain(textAt(power, 'desc'));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        if (desc.isNotEmpty) Text(desc, style: Theme.of(context).textTheme.bodySmall),
        if (actions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (var i = 0; i < actions.length; i++)
                ActionChipButton(
                  link: ctx.link,
                  actor: ctx.actor,
                  action: {'kind': 'npcpower', 'node': ctx.abs(rel), 'index': i + 1},
                  label: '$name: ${actions[i]['label'] ?? actions[i]['type']}',
                  text: '${(actions[i]['label'] ?? '').toString().isEmpty ? capitalize('${actions[i]['type']}') : actions[i]['label']}',
                  icon: _icon('${actions[i]['type']}'),
                ),
            ]),
          ),
      ]),
    );
  }
}

/// Skills written as text ("Perception +3, Stealth +4"), each rollable.
class SkillStringWidget extends StatelessWidget {
  const SkillStringWidget({super.key, required this.ctx, required this.spec});
  final SheetCtx ctx;
  final Map<String, dynamic> spec;

  static final _skill = RegExp(r"([A-Za-z][A-Za-z ']*?)\s*([+-]\s*\d+)");

  @override
  Widget build(BuildContext context) {
    final text = ctx.text('${spec['path']}');
    final skills = [
      for (final m in _skill.allMatches(text))
        (name: m.group(1)!.trim(), bonus: int.parse(m.group(2)!.replaceAll(' ', '')))
    ];
    if (skills.isEmpty) return const SizedBox.shrink();
    return Section(
      title: spec['title'] as String?,
      child: Wrap(spacing: 6, runSpacing: 6, children: [
        for (final s in skills)
          ActionChipButton(
            link: ctx.link,
            actor: ctx.actor,
            action: {'kind': 'npcskill', 'skill': s.name, 'bonus': s.bonus},
            label: s.name,
            text: '${s.name} ${signed(s.bonus)}',
            drag: false,
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- auto layouts

/// Finds the usual CoreRPG-family lists in any ruleset's record and offers the
/// rolls FGU says it can do: weapons (attack/damage), powers and spells with
/// actions, plus any dice fields. Used by the generic layout and as a building
/// block for ruleset packs.
class AutoActionsWidget extends StatelessWidget {
  const AutoActionsWidget({super.key, required this.ctx, required this.spec});
  final SheetCtx ctx;
  final Map<String, dynamic> spec;

  static String _name(Object? node) {
    for (final k in const ['name', 'label', 'title']) {
      final t = textAt(node, k);
      if (t.isNotEmpty) return t;
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final link = ctx.link;
    final out = <Widget>[];
    final only = spec['only'] as String?;
    bool want(String section) => only == null || only == section;

    // Weapons: a weapon list, or (Traveller-style) inventory items whose type is a weapon.
    var weaponPath = 'weaponlist';
    Object? weaponFilter;
    var weapons = childrenOf(ctx.node(weaponPath)).entries.where((e) => e.value is Map).toList();
    if (weapons.isEmpty) {
      weaponPath = 'inventorylist';
      weaponFilter = const {'field': 'type', 'contains': 'weapon'};
      weapons = childrenOf(ctx.node(weaponPath)).entries
          .where((e) => e.value is Map && matchesFilter(e.value, weaponFilter))
          .toList();
    }
    if (want('weapons') && weapons.isNotEmpty && (link.supports('attack') || link.supports('damage'))) {
      out.add(buildSheetWidget(ctx, {
        'type': 'list',
        'title': 'Weapons',
        'path': weaponPath,
        'filter': ?weaponFilter,
        'sort': 'name',
        'row': {
          'title': 'name',
          'subtitle': 'properties',
          'buttons': [
            if (link.supports('attack')) {'label': 'Attack', 'icon': 'target', 'action': {'kind': 'attack', 'node': '{node}'}},
            if (link.supports('damage')) {'label': 'Damage', 'icon': 'burst', 'action': {'kind': 'damage', 'node': '{node}'}},
          ],
        },
      }));
    }

    // Traveller-style "Misc Actions" (named skill/heal/tactics rolls)
    if (want('misc') && childrenOf(ctx.node('miscactions')).isNotEmpty && link.supports('miscaction')) {
      out.add(buildSheetWidget(ctx, {
        'type': 'list',
        'title': 'Misc actions',
        'path': 'miscactions',
        'sort': 'name',
        'row': {
          'title': 'name',
          'subtitle': 'action',
          'value': 'total',
          'format': 'signed',
          'tap': {'kind': 'miscaction', 'node': '{node}'},
        },
      }));
    }

    // CoreRPG-style powers (powers.*.actions.*)
    if (want('powers') && childrenOf(ctx.node('powers')).isNotEmpty) {
      out.add(buildSheetWidget(ctx, {
        'type': 'powers',
        'title': 'Powers & Abilities',
        'path': 'powers',
        'group': 'group',
        'name': 'name',
        'level': 'level',
        'summary': 'shortdescription',
        'description': 'description',
        'actions': 'actions',
        'actionOrder': 'order',
        'actionKind': 'power',
        if (link.supports('cast')) 'cast': {'slotsPath': 'powermeta', 'patterns': ['spellslots{n}', 'pactmagicslots{n}']},
      }));
    }

    // 3.5E-style spell lists (spellset.*.levels.*.spells.*.actions.*)
    final spellRows = <Widget>[];
    childrenOf(ctx.node('spellset')).forEach((setKey, set) {
      final setName = _name(set);
      childrenOf(getNode(set, 'levels')).forEach((levelKey, level) {
        childrenOf(getNode(level, 'spells')).forEach((spellKey, spell) {
          final actions = childrenOf(getNode(spell, 'actions')).entries.where((e) => e.value is Map).toList()
            ..sort((a, b) => (numAt(a.value, 'order') ?? 0).compareTo(numAt(b.value, 'order') ?? 0));
          if (actions.isEmpty) return;
          final rel = 'spellset.$setKey.levels.$levelKey.spells.$spellKey';
          final name = _name(spell);
          spellRows.add(ListTile(
            title: Text(name),
            subtitle: Text([if (setName.isNotEmpty) setName, levelKey.replaceAll('level', 'Level ')].join(' · ')),
            isThreeLine: false,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            trailing: null,
          ));
          spellRows.add(Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final a in actions)
                ActionChipButton(
                  link: link,
                  actor: ctx.actor,
                  action: {'kind': 'spell', 'node': ctx.abs('$rel.actions.${a.key}')},
                  label: '$name: ${capitalize(textAt(a.value, 'type'))}',
                  text: _actionText(a.value),
                ),
            ]),
          ));
        });
      });
    });
    if (want('spells') && spellRows.isNotEmpty && link.supports('spell')) {
      out.add(Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Section(title: 'Spells', child: Card(margin: EdgeInsets.zero, child: Column(children: spellRows))),
      ));
    }

    if (out.isEmpty && only == null) {
      out.add(Text('No weapons, powers or spells found on this character. Rolls stored as dice appear in All data.',
          style: Theme.of(context).textTheme.bodySmall));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
  }

  static String _actionText(Object? a) {
    final type = textAt(a, 'type');
    final label = textAt(a, 'label').split(';').first.replaceAll(RegExp(r'^[\$#\s]+'), '').trim();
    final t = capitalize(type.isEmpty ? 'use' : type);
    return type == 'effect' && label.isNotEmpty ? 'Effect: $label' : t;
  }
}

/// Ability checks, saves, skills and initiative for any CoreRPG-family record.
class AutoSkillsWidget extends StatelessWidget {
  const AutoSkillsWidget({super.key, required this.ctx, required this.spec});
  final SheetCtx ctx;
  final Map<String, dynamic> spec;

  static const _abilityOrder = ['strength', 'dexterity', 'constitution', 'intelligence', 'wisdom', 'charisma'];

  @override
  Widget build(BuildContext context) {
    final link = ctx.link;
    final out = <Widget>[];
    final only = spec['only'] as String?;
    bool want(String section) => only == null || only == section;

    // Abilities: any abilities.<name> with a score or bonus.
    final abilities = childrenOf(ctx.node('abilities')).entries
        .where((e) => e.value is Map && (numAt(e.value, 'score') != null || numAt(e.value, 'bonus') != null))
        .map((e) => e.key)
        .toList()
      ..sort((a, b) {
        final ia = _abilityOrder.indexOf(a), ib = _abilityOrder.indexOf(b);
        return (ia < 0 ? 99 : ia).compareTo(ib < 0 ? 99 : ib);
      });
    if (want('abilities') && abilities.isNotEmpty) {
      out.add(buildSheetWidget(ctx, {
        'type': 'abilities',
        'title': 'Abilities',
        'items': [for (final a in abilities) {'key': a, 'label': a.length > 3 ? a.substring(0, 3).toUpperCase() : a.toUpperCase()}],
        'score': 'abilities.{key}.score',
        'bonus': 'abilities.{key}.bonus',
        if (abilities.any((a) => numAt(ctx.node('abilities.$a'), 'save') != null)) 'save': 'abilities.{key}.save',
        if (link.supports('check')) 'checkAction': {'kind': 'check', 'stat': '{key}'},
        if (link.supports('save') && abilities.any((a) => numAt(ctx.node('abilities.$a'), 'save') != null))
          'saveAction': {'kind': 'save', 'stat': '{key}'},
      }));
    }

    // Traveller-style characteristics: attributes.strength with attributes.str_mod.
    final attrs = childrenOf(ctx.node('attributes'));
    final characteristics = [
      for (final e in attrs.entries)
        if (leafType(e.value) == 'number' && e.key.length > 3 && attrs.containsKey('${e.key.substring(0, 3)}_mod'))
          e.key
    ];
    if (want('abilities') && abilities.isEmpty && characteristics.isNotEmpty) {
      out.add(Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Section(
          title: 'Characteristics',
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in characteristics)
              ActionChipButton(
                link: link,
                actor: ctx.actor,
                action: {'kind': 'check', 'stat': c},
                label: capitalize(c),
                text: '${c.substring(0, 3).toUpperCase()} ${plain(numAt(attrs[c], ''))} '
                    '(${signed(numAt(attrs['${c.substring(0, 3)}_mod'], ''))})',
                drag: false,
              ),
          ]),
        ),
      ));
    }

    // Separate saves (3.5E family: saves.fortitude.total...)
    final saves = childrenOf(ctx.node('saves')).entries.where((e) => numAt(e.value, 'total') != null).toList();
    if (want('saves') && saves.isNotEmpty && link.supports('save')) {
      out.add(Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Section(
          title: 'Saves',
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final s in saves)
              ActionChipButton(
                link: link,
                actor: ctx.actor,
                action: {'kind': 'save', 'stat': s.key},
                label: '${capitalize(s.key)} save',
                text: '${capitalize(s.key)} ${signed(numAt(s.value, 'total'))}',
                drag: false,
              ),
          ]),
        ),
      ));
    }

    // Initiative
    final init = ctx.number('initiative.total') ?? ctx.number('initiative');
    if (want('init') && init != null && link.supports('init')) {
      out.add(Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Align(
          alignment: Alignment.centerLeft,
          child: ActionChipButton(
            link: link,
            actor: ctx.actor,
            action: const {'kind': 'init'},
            label: 'Initiative',
            text: 'Initiative ${signed(init)}',
            drag: false,
          ),
        ),
      ));
    }

    // Skills: skilllist entries named by "name" or "label".
    final skills = childrenOf(ctx.node('skilllist'));
    if (want('skills') && skills.isNotEmpty) {
      final titleKey = skills.values.any((v) => textAt(v, 'name').isNotEmpty) ? 'name' : 'label';
      out.add(buildSheetWidget(ctx, {
        'type': 'list',
        'title': 'Skills',
        'path': 'skilllist',
        'sort': titleKey,
        'row': {
          'title': titleKey,
          'subtitle': 'stat',
          'value': 'total',
          'format': 'signed',
          if (link.supports('skill')) 'tap': {'kind': 'skill', 'node': '{node}'},
        },
      }));
    }

    if (out.isEmpty && only == null) {
      out.add(Text('No abilities or skills found on this character.', style: Theme.of(context).textTheme.bodySmall));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
  }
}
