import 'package:flutter/material.dart';

import '../connection.dart';
import '../format.dart';
import '../tree.dart';
import 'library_screen.dart';
import 'sheet_view.dart';

/// "How is this number made?" for a skill, save, AC, initiative...:
/// the parts FGU stores, added up, plus the shared rules record with the
/// same name (a skill's library entry), if there is one.
///
/// Packs describe the parts in `details` (see docs/layout-packs.md); without
/// a pack entry the CoreRPG-family field names below are used.
class StatDetails {
  StatDetails(this.spec);
  final Map<String, dynamic> spec;

  /// Additive fields used by CoreRPG-family rulesets (3.5E, PF, Starfinder, 5E...).
  static const defaultParts = [
    {'label': 'Base', 'path': 'base'},
    {'label': 'Ranks', 'path': 'ranks'},
    {'ability': 'stat'},
    {'ability': 'statname'},
    {'ability': 'ability'},
    {'label': 'Armor', 'path': 'armor'},
    {'label': 'Shield', 'path': 'shield'},
    {'label': 'Natural armor', 'path': 'naturalarmor'},
    {'label': 'Deflection', 'path': 'deflection'},
    {'label': 'Dodge', 'path': 'dodge'},
    {'label': 'Size', 'path': 'size'},
    {'label': 'Enhancement', 'path': 'enhancementmod'},
    {'label': 'Insight', 'path': 'insightmod'},
    {'label': 'Luck', 'path': 'luckmod'},
    {'label': 'Divine', 'path': 'divinemod'},
    {'label': 'Misc', 'path': 'misc'},
    {'label': 'Misc', 'path': 'miscmod'},
    {'label': 'Temporary', 'path': 'temporary'},
  ];

  /// The pack's details entry for a node (`match` is a path pattern with `*`).
  static Map<String, dynamic>? forPath(Map<String, dynamic> pack, String rel) {
    for (final d in (pack['details'] as List? ?? const [])) {
      if (d is! Map<String, dynamic>) continue;
      final m = '${d['match']}';
      final re = RegExp('^${RegExp.escape(m).replaceAll(r'\*', r'[^.]+')}\$');
      if (re.hasMatch(rel)) return d;
    }
    return null;
  }

  /// True if there's anything to show: a total with parts, or a rules lookup.
  static bool hasDetails(SheetCtx ctx, String rel, Map<String, dynamic>? spec) {
    if (spec != null) return true;
    final node = ctx.node(rel);
    return node is Map && numAt(node, 'total') != null && breakdown(ctx, rel, const {}).$2.isNotEmpty;
  }

  /// (total, [(label, value)], other): the stored parts that aren't zero, and
  /// what's left to reach the total (bonuses FGU adds itself: class skills,
  /// armor check penalty, effects...).
  static (num?, List<(String, num)>, num) breakdown(SheetCtx ctx, String rel, Map<String, dynamic> spec) {
    final node = ctx.node(rel);
    // The total can live elsewhere: Starfinder keeps AC parts in ac.sources.eac
    // and the total in ac.totals.eac ("totalPath": "ac.totals.{name}").
    final name = rel.split('.').last;
    final total = spec['totalPath'] != null
        ? ctx.number('${spec['totalPath']}'.replaceAll('{name}', name))
        : numAt(node, '${spec['total'] ?? 'total'}');
    final parts = <(String, num)>[];
    final seenAbility = <String>{};
    final partSpecs = (spec['parts'] as List?) ?? defaultParts;
    for (final p in partSpecs) {
      if (p is! Map) continue;
      if (p['ability'] != null) {
        final key = textAt(node, '${p['ability']}').toLowerCase();
        if (key.isEmpty || !seenAbility.add(key)) continue;
        final bonusPath = '${spec['abilityBonus'] ?? 'abilities.{key}.bonus'}'.replaceAll('{key}', key);
        final v = ctx.number(bonusPath);
        if (v != null && v != 0) parts.add((capitalize(key), v));
        continue;
      }
      // "value": a constant (AC 10); "abs": a path from the character's root.
      var v = p['value'] is num
          ? p['value'] as num
          : (p['abs'] != null ? ctx.number('${p['abs']}') : numAt(node, '${p['path']}'));
      if (v == null) continue;
      if (p['times'] != null) v = v * (ctx.number('${p['times']}') ?? 0);   // e.g. 5E proficiency × prof bonus
      if (p['negate'] == true) v = -v;
      if (v != 0) parts.add(('${p['label'] ?? p['path']}', v));
    }
    final sum = parts.fold<num>(0, (a, b) => a + b.$2) + ((spec['add'] as num?) ?? 0);
    final other = total == null ? 0 : total - sum;
    return (total, parts, other);
  }
}

/// The details page: the breakdown, then the shared rules record.
class StatDetailScreen extends StatefulWidget {
  const StatDetailScreen(
      {super.key, required this.link, required this.actor, required this.rel, required this.title, this.spec});
  final TableLink link;
  final String actor;
  final String rel;
  final String title;
  final Map<String, dynamic>? spec;

  @override
  State<StatDetailScreen> createState() => _StatDetailScreenState();
}

class _StatDetailScreenState extends State<StatDetailScreen> {
  Map<String, dynamic> get spec => widget.spec ?? const {};

  /// The library type to look the name up in, or null for no rules lookup.
  String? get rulesType {
    final r = spec['rules'];
    if (r == false) return null;
    if (r is Map && r['type'] != null) return '${r['type']}';
    return widget.rel.startsWith('skilllist.') ? 'skill' : null;
  }

  @override
  void initState() {
    super.initState();
    if (rulesType != null && widget.link.libraryTypes == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.link.openLibrary();
      });
    }
  }

  /// The library record for this name: exact match first, then without a
  /// "(...)" part ("Profession (Pilot)" -> "Profession").
  LibraryEntry? _rulesEntry() {
    final type = rulesType;
    if (type == null) return null;
    String norm(String s) => s.toLowerCase().trim();
    final name = norm(widget.title);
    final base = norm(widget.title.replaceAll(RegExp(r'\s*\(.*\)\s*$'), ''));
    final candidates = [for (final e in widget.link.library) if (e.type == type) e];
    for (final want in [name, base]) {
      for (final e in candidates) {
        if (norm(e.name) == want) return e;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final link = widget.link;
    return ListenableBuilder(
      listenable: link,
      builder: (context, _) {
        final tree = link.trees[widget.actor];
        if (tree is! Map<String, dynamic>) return const SizedBox.shrink();
        final ctx = SheetCtx(link, widget.actor, tree);
        final (total, parts, other) = StatDetails.breakdown(ctx, widget.rel, spec);
        final theme = Theme.of(context);
        final rules = _rulesEntry();
        final rec = rules == null ? null : link.libraryRecord(rules.path);
        return BackKeys(
          child: Scaffold(
            appBar: AppBar(title: Text(widget.title)),
            body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
              if (total != null) ...[
                Text(signed(total), style: theme.textTheme.displaySmall),
                const SizedBox(height: 8),
                Card(
                  margin: EdgeInsets.zero,
                  child: Column(children: [
                    for (final p in parts)
                      ListTile(dense: true, title: Text(p.$1), trailing: Text(signed(p.$2), style: theme.textTheme.titleMedium)),
                    if (other != 0)
                      ListTile(
                        dense: true,
                        title: const Text('Other'),
                        subtitle: Text(spec['otherHint'] as String? ??
                            'Bonuses Fantasy Grounds works out itself (class skills, armor penalties, effects...)'),
                        trailing: Text(signed(other), style: theme.textTheme.titleMedium),
                      ),
                    const Divider(height: 1),
                    ListTile(
                      dense: true,
                      title: const Text('Total', style: TextStyle(fontWeight: FontWeight.bold)),
                      trailing: Text(signed(total), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                    ),
                  ]),
                ),
                const SizedBox(height: 16),
              ],
              if (rulesType != null) ...[
                Text('RULES', style: theme.textTheme.labelLarge?.copyWith(letterSpacing: 1.2, color: theme.colorScheme.primary)),
                const SizedBox(height: 6),
                if (link.libraryUnsupported)
                  const Text('The companion is too old for the library.')
                else if (link.libraryTypes == null)
                  const LinearProgressIndicator()
                else if (rules == null)
                  Text('No shared rules for ${widget.title}. The GM can share them, or allow players to open the rules module.',
                      style: theme.textTheme.bodySmall)
                else if (rec == null && link.libraryRecords.containsKey(rules.path))
                  Text("${rules.name} isn't shared with players.", style: theme.textTheme.bodySmall)
                else if (rec == null)
                  const LinearProgressIndicator()
                else ...[
                  if (rules.module.isNotEmpty) Text(rules.module, style: theme.textTheme.labelMedium),
                  ...RecordView.build(context, rec,
                      link: link,
                      basePath: rules.path,
                      onLink: (path, name) => openRecordLink(context, link, '', path, name)),
                ],
              ],
            ]),
          ),
        );
      },
    );
  }
}

/// Opens the details page for the number at [rel] on the actor's sheet.
void openStatDetails(BuildContext context, SheetCtx ctx, String rel, String title) {
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => StatDetailScreen(
      link: ctx.link,
      actor: ctx.actor,
      rel: rel,
      title: title,
      spec: StatDetails.forPath(ctx.link.pack, rel),
    ),
  ));
}

/// A small ⓘ button for a stat's details.
class StatInfoButton extends StatelessWidget {
  const StatInfoButton({super.key, required this.ctx, required this.rel, required this.title});
  final SheetCtx ctx;
  final String rel;
  final String title;

  @override
  Widget build(BuildContext context) => IconButton(
        visualDensity: VisualDensity.compact,
        tooltip: 'How $title is worked out',
        icon: const Icon(Icons.info_outline, size: 20),
        onPressed: () => openStatDetails(context, ctx, rel, title),
      );
}
