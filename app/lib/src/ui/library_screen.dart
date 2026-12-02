import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../connection.dart';
import '../format.dart';
import '../tree.dart';
import 'formatted_text.dart';
import 'rules_screens.dart';

/// Read-only lookups of what the GM shares with players (shared records and
/// player-allowed modules): items, spells, classes, species, feats...
/// Items and spells can be added to one of this device's characters.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.link, this.actor});
  final TableLink link;

  /// The character shown when the library was opened (default for "Add").
  final String? actor;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  TableLink get link => widget.link;
  String? _type;
  String _query = '';
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Not during build: openLibrary notifies listeners.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) link.openLibrary();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<LibraryEntry> _visible(String type) {
    final q = _query.trim().toLowerCase();
    final list = [
      for (final e in link.library)
        if (e.type == type && (q.isEmpty || e.name.toLowerCase().contains(q) || e.sub.toLowerCase().contains(q))) e
    ];
    if (type == 'spell') {
      list.sort((a, b) {
        final l = (a.level ?? 0).compareTo(b.level ?? 0);
        return l != 0 ? l : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: link,
      builder: (context, _) {
        final types = link.libraryTypes ?? const <LibraryType>[];
        if (_type == null || !types.any((t) => t.type == _type)) {
          _type = types.isEmpty ? null : types.first.type;
        }
        return BackKeys(child: Scaffold(
          appBar: AppBar(
            title: const Text('Library'),
            actions: [
              IconButton(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh),
                onPressed: () => link.openLibrary(refresh: true),
              ),
            ],
          ),
          body: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                controller: _search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Search',
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(() {
                            _search.clear();
                            _query = '';
                          }),
                        ),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            if (types.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Row(children: [
                  for (final t in types)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(t.label),
                        selected: t.type == _type,
                        onSelected: (_) => setState(() => _type = t.type),
                      ),
                    ),
                ]),
              ),
            if (_query.isEmpty) HandoutList(link: link),
            if (link.libraryLoading && !link.libraryUnsupported) const LinearProgressIndicator(),
            Expanded(child: _list(context, types)),
          ]),
        ));
      },
    );
  }

  Widget _list(BuildContext context, List<LibraryType> types) {
    if (link.libraryUnsupported) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text("The TableLink companion on the GM's PC is too old for the library. Update it to the latest version.",
              textAlign: TextAlign.center),
        ),
      );
    }
    if (link.libraryTypes == null) {
      return const Center(child: Text('Loading the library...'));
    }
    if (types.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Nothing is shared yet.\n\nThe GM can share records with players in Fantasy Grounds, '
            'or allow players to open a module.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final entries = _visible(_type!);
    if (entries.isEmpty) return const Center(child: Text('No matches.'));
    return ListView.separated(
      itemCount: entries.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final e = entries[i];
        final details = [
          if (e.type == 'spell') e.level == null || e.level == 0 ? 'Cantrip' : 'Level ${e.level}',
          if (e.sub.isNotEmpty) e.sub,
          if (e.module.isNotEmpty) e.module,
        ].join(' · ');
        return ListTile(
          title: Text(e.name.isEmpty ? '(unnamed)' : e.name),
          subtitle: details.isEmpty ? null : Text(details),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => LibraryRecordScreen(link: link, entry: e, actor: widget.actor),
          )),
        );
      },
    );
  }
}

/// One library record, read-only, with "Add to character" for items/spells.
class LibraryRecordScreen extends StatelessWidget {
  const LibraryRecordScreen({super.key, required this.link, required this.entry, this.actor});
  final TableLink link;
  final LibraryEntry entry;
  final String? actor;

  bool get _addable =>
      (link.libraryTypes ?? const <LibraryType>[]).any((t) => t.type == entry.type && t.addable);

  List<String> get _characters => [for (final a in link.actors) if (a.startsWith('charsheet.')) a];

  Future<void> _add(BuildContext context) async {
    final chars = _characters;
    String? who = chars.contains(actor) ? actor : (chars.length == 1 ? chars.first : null);
    if (who == null || chars.length > 1) {
      who = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text('Add ${entry.name} to'),
          children: [
            for (final c in chars)
              SimpleDialogOption(onPressed: () => Navigator.pop(context, c), child: Text(link.nameOf(c))),
          ],
        ),
      );
      if (who == null) return;
    }
    String? group;
    if (entry.type == 'spell') {
      final groups = spellGroupsOf(link.trees[who]);
      if (groups.length > 1) {
        if (!context.mounted) return;
        group = await showDialog<String>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('Add to which spell list?'),
            children: [
              for (final g in groups)
                SimpleDialogOption(onPressed: () => Navigator.pop(context, g), child: Text(g)),
            ],
          ),
        );
        if (group == null) return;
      } else {
        group = groups.isEmpty ? 'Spells' : groups.first;
      }
    }
    link.addFromLibrary(who, entry, group: group);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Adding ${entry.name} to ${link.nameOf(who)}...')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: link,
      builder: (context, _) {
        final rec = link.libraryRecord(entry.path);
        final missing = rec == null && link.libraryRecords.containsKey(entry.path);
        final canAdd = _addable && _characters.isNotEmpty && !missing;
        return BackKeys(child: Scaffold(
          appBar: AppBar(title: Text(entry.name)),
          floatingActionButton: canAdd
              ? FloatingActionButton.extended(
                  onPressed: () => _add(context),
                  icon: const Icon(Icons.add),
                  label: Text(entry.type == 'spell' ? 'Add to my spells' : 'Add to inventory'),
                )
              : null,
          body: missing
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text("This isn't shared with players.\n\nThe GM can share it, or allow players to open its module.",
                        textAlign: TextAlign.center),
                  ),
                )
              : rec == null
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                      children: [
                        if (entry.module.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(entry.module, style: Theme.of(context).textTheme.labelMedium),
                          ),
                        ...RecordView.build(context, rec,
                            link: link,
                            basePath: entry.path,
                            onLink: (path, name) => openRecordLink(context, link, '', path, name)),
                      ],
                    ),
        ));
      },
    );
  }
}

/// Esc and the mouse's back button go back, like the ← in the title bar.
class BackKeys extends StatelessWidget {
  const BackKeys({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (e) {
        if (e.buttons & kBackMouseButton != 0) Navigator.maybePop(context);
      },
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.maybePop(context)},
        child: Focus(autofocus: true, child: child),
      ),
    );
  }
}

/// Opens a record a character sheet links to: one of the character's own
/// records (an inventory item a weapon links to) from the sheet data, or a
/// library record (race, class, feature...) from FGU.
void openRecordLink(BuildContext context, TableLink link, String actor, String path, String name) {
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => actor.isNotEmpty && isUnder(path, actor) && path != actor
        ? SheetRecordScreen(link: link, actor: actor, path: path, name: name)
        : LibraryRecordScreen(link: link, entry: LibraryEntry.link(path, name)),
  ));
}

/// A small button that opens a linked record (📖 for library records,
/// ⓘ for the character's own records).
class RecordLinkButton extends StatelessWidget {
  const RecordLinkButton({super.key, required this.link, required this.actor, required this.path, required this.name});
  final TableLink link;
  final String actor;
  final String path;
  final String name;

  @override
  Widget build(BuildContext context) {
    final own = isUnder(path, actor);
    return IconButton(
      visualDensity: VisualDensity.compact,
      tooltip: own ? 'Details: $name' : 'Read $name',
      icon: Icon(own ? Icons.info_outline : Icons.menu_book_outlined, size: 20),
      onPressed: () => openRecordLink(context, link, actor, path, name),
    );
  }
}

/// What a player may see of a record on their sheet: unidentified items show
/// only their unidentified name and notes; GM notes are never shown.
Map<String, dynamic> playerView(Map<String, dynamic> node) {
  if (isUnidentified(node)) {
    return {
      'name': ['string', playerNameOf(node)],
      if (textAt(node, 'nonid_notes').isNotEmpty) 'notes': ['formattedtext', textAt(node, 'nonid_notes')],
    };
  }
  return {
    for (final e in node.entries)
      if (!const {'gmnotes', 'nonid_name', 'nonid_notes'}.contains(e.key)) e.key: e.value,
  };
}

/// One of the character's own records (an inventory item...), read-only,
/// kept up to date as FGU changes it.
class SheetRecordScreen extends StatelessWidget {
  const SheetRecordScreen(
      {super.key, required this.link, required this.actor, required this.path, this.name = ''});
  final TableLink link;
  final String actor;
  final String path;
  final String name;   // shown until the record is there

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: link,
      builder: (context, _) {
        final tree = link.trees[actor];
        final node = getNode(tree, path.substring(actor.length + 1));
        final rec = node is Map<String, dynamic> ? playerView(node) : null;
        // No sheet data yet (reconnecting, or FGU resyncing): wait for it.
        final loading = tree == null || link.state != LinkState.connected;
        return BackKeys(
          child: Scaffold(
            appBar: AppBar(title: Text(rec != null ? playerNameOf(rec) : (name.isEmpty ? 'Details' : name))),
            body: rec == null
                ? Center(
                    child: loading
                        ? const Column(mainAxisSize: MainAxisSize.min, children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 12),
                            Text('Loading the character sheet...'),
                          ])
                        : Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                                "${name.isEmpty ? 'This' : name} isn't on ${link.nameOf(actor)}'s sheet any more. "
                                'It may have been removed or replaced in Fantasy Grounds.',
                                textAlign: TextAlign.center),
                          ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    children: RecordView.build(context, rec,
                        link: link,
                        basePath: path,
                        onLink: (p, name) => openRecordLink(context, link, actor, p, name)),
                  ),
          ),
        );
      },
    );
  }
}

/// The character's spellcasting power groups (5E `powergroup` with a caster type).
List<String> spellGroupsOf(Object? tree) {
  final out = <String>[];
  for (final g in childrenOf(getNode(tree, 'powergroup')).values) {
    final name = textAt(g, 'name');
    if (name.isNotEmpty && textAt(g, 'castertype').isNotEmpty && !out.contains(name)) out.add(name);
  }
  return out;
}

/// A generic, read-only view of any record: short fields as a grid, long
/// text as paragraphs, and named child records (class features, subclasses,
/// traits...) as expandable sections.
class RecordView {
  static const _skip = {'name', 'locked', 'isidentified', 'token', 'picture', 'version'};
  static const _textKeys = ['description', 'text', 'notes', 'desc', 'shortdescription'];

  static String _label(String key) {
    final words = key.replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}').replaceAll('_', ' ');
    return capitalize(words);
  }

  static String _plainValue(Object? node) {
    final v = leafValue(node);
    if (v is num) return plain(v);
    if (leafType(node) == 'formattedtext') return formattedToPlain('$v');
    return '${v ?? ''}';
  }

  /// [onLink]: opens a record that a `<linklist>` in the text points to.
  /// [basePath]: the record's own path, so relative links ("..features.x")
  /// can be resolved.
  static List<Widget> build(BuildContext context, Map<String, dynamic> rec,
      {int depth = 0, void Function(String path, String name)? onLink, String basePath = '', TableLink? link}) {
    // The record's picture (an NPC's token, an item's picture), at the top.
    final picture = [for (final k in const ['picture', 'token']) '${leafValue(rec[k]) ?? ''}'].firstWhere(
        (v) => v.isNotEmpty && v.contains('.'),
        orElse: () => '');
    final resolvedLink = onLink == null ? null : (String path, String name) => onLink(resolveRecordLink(path, basePath), name);
    final theme = Theme.of(context);
    final facts = <MapEntry<String, String>>[];
    final texts = <MapEntry<String, Object?>>[];   // key -> leaf (formatted text keeps its markup)
    final children = <MapEntry<String, Map<String, dynamic>>>[];
    final keys = rec.keys.toList()..sort();
    for (final k in keys) {
      if (_skip.contains(k)) continue;
      final v = rec[k];
      if (isLeaf(v)) {
        final type = leafType(v);
        if (type != 'string' && type != 'number' && type != 'formattedtext') continue;
        final s = _plainValue(v).trim();
        if (s.isEmpty || (type == 'number' && s == '0')) continue;
        if (type == 'formattedtext' || _textKeys.contains(k) || s.length > 80) {
          texts.add(MapEntry(k, v));
        } else {
          facts.add(MapEntry(k, s));
        }
      } else if (v is Map<String, dynamic>) {
        children.add(MapEntry(k, v));
      }
    }
    texts.sort((a, b) {
      int rank(String k) => _textKeys.contains(k) ? _textKeys.indexOf(k) : 99;
      return rank(a.key).compareTo(rank(b.key));
    });
    return [
      if (depth == 0 && link != null && picture.isNotEmpty)
        _RecordPicture(link: link, imageKey: picture, title: textAt(rec, 'name')),
      if (facts.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _FactGrid(facts: [for (final f in facts) (_label(f.key), f.value)]),
        ),
      for (final t in texts)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!_textKeys.contains(t.key)) Text(_label(t.key), style: theme.textTheme.labelMedium),
            if (leafType(t.value) == 'formattedtext')
              FormattedText('${leafValue(t.value) ?? ''}', onLink: resolvedLink)
            else
              SelectableText(_plainValue(t.value).trim()),
          ]),
        ),
      if (depth < 3)
        for (final c in children)
          ..._section(context, c.key, c.value, depth, onLink, basePath.isEmpty ? '' : _child(basePath, c.key)),
    ];
  }

  /// A child node: a list of named records (e.g. features), or a single group.
  /// "a.b@M" + "c" -> "a.b.c@M"
  static String _child(String path, String key) {
    final at = path.indexOf('@');
    return at < 0 ? '$path.$key' : '${path.substring(0, at)}.$key${path.substring(at)}';
  }

  static List<Widget> _section(BuildContext context, String key, Map<String, dynamic> node, int depth,
      void Function(String path, String name)? onLink, String nodePath) {
    final namedEntries = [
      for (final e in node.entries)
        if (e.value is Map<String, dynamic> && textAt(e.value, 'name').isNotEmpty) e
    ];
    final named = [for (final e in namedEntries) e.value as Map<String, dynamic>];
    final pathOf = {
      for (final e in namedEntries) identityHashCode(e.value): nodePath.isEmpty ? '' : _child(nodePath, e.key)
    };
    if (named.isEmpty) {
      final inner = build(context, node, depth: depth + 1, onLink: onLink, basePath: nodePath);
      if (inner.isEmpty) return const [];
      return [
        ExpansionTile(
          title: Text(_label(key)),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(left: 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: inner,
        ),
      ];
    }
    named.sort((a, b) {
      final l = (numAt(a, 'level') ?? 0).compareTo(numAt(b, 'level') ?? 0);
      return l != 0 ? l : textAt(a, 'name').compareTo(textAt(b, 'name'));
    });
    return [
      Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: Text(_label(key).toUpperCase(),
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                letterSpacing: 1.2, color: Theme.of(context).colorScheme.primary)),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _EntryTable(
          entries: named,
          details: (r) => build(context, r, depth: depth + 1, onLink: onLink, basePath: pathOf[identityHashCode(r)] ?? ''),
        ),
      ),
    ];
  }
}

/// Named entries (class features, traits...) as a bordered table like FGU's:
/// a Level column when entries have levels, then the name. Tap a row to show
/// its text under it, inside the table.
class _EntryTable extends StatefulWidget {
  const _EntryTable({required this.entries, required this.details});
  final List<Map<String, dynamic>> entries;
  final List<Widget> Function(Map<String, dynamic> entry) details;

  @override
  State<_EntryTable> createState() => _EntryTableState();
}

class _EntryTableState extends State<_EntryTable> {
  final Set<int> _open = {};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final side = BorderSide(color: scheme.outline);
    final withLevels = widget.entries.any((r) => (numAt(r, 'level') ?? 0) > 0);
    Widget cell(Widget child, {double? width, bool header = false}) => Container(
          width: width,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(color: header ? scheme.surfaceContainerHighest : null),
          child: child,
        );
    final rows = <Widget>[
      if (withLevels)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            cell(Text('Level', style: theme.textTheme.labelMedium), width: 56, header: true),
            VerticalDivider(width: 1, thickness: 1, color: scheme.outline),
            Expanded(child: cell(Text('Name', style: theme.textTheme.labelMedium), header: true)),
          ]),
        ),
    ];
    for (var i = 0; i < widget.entries.length; i++) {
      final r = widget.entries[i];
      final open = _open.contains(i);
      final level = numAt(r, 'level') ?? 0;
      rows.add(InkWell(
        onTap: () => setState(() => open ? _open.remove(i) : _open.add(i)),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (withLevels) ...[
              cell(Text(level > 0 ? plain(level) : '', textAlign: TextAlign.center), width: 56),
              VerticalDivider(width: 1, thickness: 1, color: scheme.outline),
            ],
            Expanded(
              child: cell(Row(children: [
                Expanded(child: Text(textAt(r, 'name'), style: const TextStyle(fontWeight: FontWeight.w600))),
                Icon(open ? Icons.expand_less : Icons.expand_more, size: 20, color: scheme.onSurfaceVariant),
              ])),
            ),
          ]),
        ),
      ));
      if (open) {
        final inner = widget.details(r);
        rows.add(Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          decoration: BoxDecoration(border: Border(top: side), color: scheme.surfaceContainerLow),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: inner.isEmpty ? [const Text('No details.'), const SizedBox(height: 8)] : inner,
          ),
        ));
      }
    }
    return Container(
      decoration: BoxDecoration(border: Border.fromBorderSide(side)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: scheme.outline),
          rows[i],
        ],
      ]),
    );
  }
}

/// Short facts (HP, BAB, Fort...) in a bordered grid: each cell has its
/// label above its value, so nothing floats loose.
class _FactGrid extends StatelessWidget {
  const _FactGrid({required this.facts});
  final List<(String, String)> facts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(builder: (context, box) {
      final cols = box.maxWidth >= 700 ? 4 : (box.maxWidth >= 420 ? 3 : 2);
      final rows = <TableRow>[];
      for (var i = 0; i < facts.length; i += cols) {
        rows.add(TableRow(children: [
          for (var j = i; j < i + cols; j++)
            j < facts.length
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(facts[j].$1, style: theme.textTheme.labelSmall),
                      SelectableText(facts[j].$2, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ]),
                  )
                : const SizedBox.shrink(),
        ]));
      }
      return Table(
        border: TableBorder.all(color: theme.colorScheme.outline),
        defaultVerticalAlignment: TableCellVerticalAlignment.top,
        children: rows,
      );
    });
  }
}

/// A record's picture: fetched through the companion; tap for full screen.
class _RecordPicture extends StatelessWidget {
  const _RecordPicture({required this.link, required this.imageKey, required this.title});
  final TableLink link;
  final String imageKey;
  final String title;

  @override
  Widget build(BuildContext context) {
    final img = link.image(imageKey);
    final bytes = img?.bytes;
    if (img != null && bytes == null) return const SizedBox.shrink();   // not available (e.g. protected module)
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: InkWell(
          onTap: bytes == null
              ? null
              : () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => PictureScreen(link: link, title: title, imageKey: imageKey),
                  )),
          child: Container(
            constraints: const BoxConstraints(maxHeight: 220, maxWidth: 320, minWidth: 64, minHeight: 64),
            decoration: BoxDecoration(border: Border.all(color: scheme.outline)),
            child: bytes == null
                ? const SizedBox(width: 64, height: 64, child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
                : Image.memory(bytes, fit: BoxFit.contain),
          ),
        ),
      ),
    );
  }
}

