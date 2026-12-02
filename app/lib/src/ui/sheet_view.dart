import 'package:flutter/material.dart';

import '../connection.dart';
import '../format.dart';
import '../tree.dart';
import 'drag.dart';
import 'edit_dialogs.dart';
import 'extra_widgets.dart';
import 'library_screen.dart';
import 'sheet_widgets.dart';

/// Everything a sheet widget needs: the connection, which actor, and its data.
class SheetCtx {
  SheetCtx(this.link, this.actor, this.tree);
  final TableLink link;
  final String actor;
  final Map<String, dynamic> tree;

  String abs(String rel) => joinPath(actor, rel);
  Object? node(String rel) => getNode(tree, rel);
  Object? val(String rel) => valueAt(tree, rel);
  num? number(String rel) => numAt(tree, rel);
  String text(String rel) => textAt(tree, rel);

  /// Edits a value through FGU, keeping its existing type.
  void set(String rel, Object value, {String? vtype, String? label}) {
    final type = vtype ?? (leafType(node(rel)).isNotEmpty ? leafType(node(rel)) : (value is num ? 'number' : 'string'));
    link.setValue(actor, abs(rel), type, value, label: label);
  }

  Future<void> editNumberAt(BuildContext context, String rel, String title) async {
    final v = await editNumber(context, title, number(rel));
    if (v != null) set(rel, v, vtype: 'number', label: title);
  }

  Future<void> editTextAt(BuildContext context, String rel, String title, {bool multiline = false}) async {
    final formatted = leafType(node(rel)) == 'formattedtext';
    final current = formatted ? formattedToPlain(text(rel)) : text(rel);
    final v = await editText(context, title, current, multiline: multiline || formatted);
    if (v == null) return;
    if (formatted) {
      set(rel, plainToFormatted(v), vtype: 'formattedtext', label: title);
    } else {
      set(rel, v, vtype: 'string', label: title);
    }
  }

  Map<String, dynamic> action(Map<String, dynamic> template, {String? nodeRel, String? key}) =>
      fillTemplate(template, {
        if (nodeRel != null) 'node': abs(nodeRel),
        'key': ?key,
      });
}

/// Renders a character with the layout pack the companion sent.
class SheetView extends StatelessWidget {
  const SheetView({super.key, required this.link, required this.actor});
  final TableLink link;
  final String actor;

  @override
  Widget build(BuildContext context) {
    final tree = link.trees[actor];
    if (tree is! Map<String, dynamic>) {
      return const Center(child: CircularProgressIndicator());
    }
    // Companions (combat tracker creatures) use the pack's "npc" layout.
    var pack = link.pack;
    if (actor.startsWith('combattracker.')) {
      pack = (pack['npc'] as Map<String, dynamic>?) ??
          (link.genericPack?['npc'] as Map<String, dynamic>?) ??
          pack;
    }
    final tabs = [for (final t in (pack['tabs'] as List? ?? const [])) if (t is Map<String, dynamic>) t];
    final ctx = SheetCtx(link, actor, tree);
    if (tabs.isEmpty) {
      return ListView(padding: const EdgeInsets.all(12), children: [TreeWidget(ctx: ctx, spec: const {})]);
    }
    return DefaultTabController(
      key: ValueKey('${pack['id'] ?? pack['name']}:$actor:${tabs.length}'),
      length: tabs.length,
      child: Column(children: [
        _Header(ctx: ctx, spec: (pack['header'] as Map<String, dynamic>?) ?? const {}),
        if (actor.startsWith('combattracker.')) CreatureBanner(link: link, actor: actor),
        TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            for (final t in tabs) Tab(icon: Icon(iconNamed(t['icon'] as String?), size: 20), text: '${t['title']}'),
          ],
        ),
        Expanded(
          child: TabBarView(children: [
            for (final t in tabs)
              ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
                children: [
                  for (final w in (t['widgets'] as List? ?? const []))
                    if (w is Map<String, dynamic>) buildSheetWidget(ctx, w),
                ],
              ),
          ]),
        ),
      ]),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.ctx, required this.spec});
  final SheetCtx ctx;
  final Map<String, dynamic> spec;

  /// The subtitle parts ("Human", "Ranger 3"...), each with the library
  /// record it links to, if any: for a field, its `link` from the pack or a
  /// sibling named `<field>link` (CoreRPG's racelink, themelink...); for a
  /// list entry, its `shortcut`/`link`.
  List<(String, String?, String)> _subtitle() {
    final parts = <(String, String?, String)>[];
    for (final s in (spec['subtitle'] as List? ?? const [])) {
      if (s is! Map) continue;
      final path = '${s['path']}';
      if (s['list'] != null) {
        for (final item in childrenOf(ctx.node(path)).values) {
          final name = textAt(item, '${s['list']}');
          final suffix = s['suffix'] != null ? textAt(item, '${s['suffix']}') : '';
          if (name.isNotEmpty) parts.add((suffix.isEmpty ? name : '$name $suffix', recordLinkOf(item, ctx.actor), name));
        }
      } else {
        final t = ctx.text(path);
        if (t.isNotEmpty) {
          parts.add((t, recordLinkTarget(ctx.node('${s['link'] ?? '${path}link'}'), ctx.actor), t));
        }
      }
    }
    return parts;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stats = [for (final s in (spec['stats'] as List? ?? const [])) if (s is Map<String, dynamic>) s];
    final sub = _subtitle();
    final linkStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.primary,
      decoration: TextDecoration.underline,
      decorationColor: theme.colorScheme.primary,
    );
    return Container(
      width: double.infinity,
      color: theme.colorScheme.surfaceContainer,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(right: 12, top: 2),
          child: Portrait(
            link: ctx.link,
            tokenKey: ctx.link.tokens[ctx.actor] ?? ctx.text('${spec['token'] ?? 'token'}'),
            name: ctx.text('${spec['name'] ?? 'name'}'),
            size: 56,
          ),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (sub.isNotEmpty)
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                for (var i = 0; i < sub.length; i++) ...[
                  if (i > 0) Text(' · ', style: theme.textTheme.bodyMedium),
                  if (sub[i].$2 == null)
                    Text(sub[i].$1, style: theme.textTheme.bodyMedium)
                  else
                    Tooltip(
                      message: 'Read ${sub[i].$3}',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(4),
                        onTap: () => openRecordLink(context, ctx.link, ctx.actor, sub[i].$2!, sub[i].$3),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(sub[i].$1, style: linkStyle),
                          const SizedBox(width: 2),
                          Icon(Icons.menu_book_outlined, size: 14, color: theme.colorScheme.primary),
                        ]),
                      ),
                    ),
                ],
              ]),
            if (stats.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final s in stats) HeaderStat(ctx: ctx, spec: s)]),
            ],
          ]),
        ),
      ]),
    );
  }
}


/// Under a creature's header: for a shapeshifted form, whose form it is and a
/// Revert button; for a companion, which character it belongs to.
class CreatureBanner extends StatelessWidget {
  const CreatureBanner({super.key, required this.link, required this.actor});
  final TableLink link;
  final String actor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final owner = link.formOf(actor);
    if (owner.isNotEmpty) {
      return Container(
        width: double.infinity,
        color: scheme.tertiaryContainer,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(children: [
          Icon(Icons.pets, size: 18, color: scheme.onTertiaryContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text('${link.nameOf(owner)} is shapeshifted into this form',
                style: TextStyle(color: scheme.onTertiaryContainer, fontWeight: FontWeight.w600)),
          ),
          if (link.actors.contains(owner))
            FilledButton.tonal(onPressed: () => link.shapeshift(owner, on: false), child: const Text('Revert')),
        ]),
      );
    }
    final info = link.companionInfo(actor);
    if (info == null) return const SizedBox.shrink();
    final mine = [for (final a in link.actors) if (a.startsWith('charsheet.')) a];
    return Container(
      width: double.infinity,
      color: scheme.surfaceContainerLow,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Row(children: [
        const Icon(Icons.link, size: 18),
        const SizedBox(width: 8),
        const Text('Belongs to'),
        const SizedBox(width: 8),
        DropdownButton<String>(
          value: info.linkedTo.isEmpty || mine.contains(info.linkedTo) ? info.linkedTo : null,
          hint: Text(info.linkedName.isEmpty ? 'Nobody' : info.linkedName),
          underline: const SizedBox.shrink(),
          items: [
            const DropdownMenuItem(value: '', child: Text('Nobody')),
            for (final a in mine) DropdownMenuItem(value: a, child: Text(link.nameOf(a))),
          ],
          onChanged: (v) => link.linkCompanion(actor, v ?? ''),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text('Comes with that character in every fight',
              style: Theme.of(context).textTheme.bodySmall, overflow: TextOverflow.ellipsis),
        ),
      ]),
    );
  }
}
