import 'package:flutter/material.dart';

import '../connection.dart';
import 'library_screen.dart';

// ---------------------------------------------------------------- effects

/// Plain-English meanings of common FGU effect codes (CoreRPG family: 5E,
/// 3.5E/PF, Starfinder). Unknown codes are shown as they are.
const effectCodes = <String, String>{
  'ATK': 'to attack rolls',
  'DMG': 'to damage rolls',
  'AC': 'to armor class',
  'EAC': 'to Energy Armor Class',
  'KAC': 'to Kinetic Armor Class',
  'SAVE': 'to saving throws',
  'CHECK': 'to ability checks',
  'SKILL': 'to skill checks',
  'INIT': 'to initiative',
  'HEAL': 'to healing',
  'DMGO': 'ongoing damage at the start of each turn',
  'REGEN': 'regains hit points each turn (regeneration)',
  'FHEAL': 'regains hit points each turn (fast healing)',
  'RESIST': 'resistance: takes less damage of this type',
  'VULN': 'vulnerability: takes more damage of this type',
  'IMMUNE': 'immunity: takes no damage of this type, or ignores the condition',
  'ADVATK': 'advantage on attack rolls',
  'DISATK': 'disadvantage on attack rolls',
  'ADVSKILL': 'advantage on skill checks',
  'DISSKILL': 'disadvantage on skill checks',
  'ADVCHK': 'advantage on ability checks',
  'DISCHK': 'disadvantage on ability checks',
  'ADVSAV': 'advantage on saving throws',
  'DISSAV': 'disadvantage on saving throws',
  'ADVINIT': 'advantage on initiative',
  'DISINIT': 'disadvantage on initiative',
  'ADVDEATH': 'advantage on death saves',
  'DISDEATH': 'disadvantage on death saves',
  'GRANTADVATK': 'attacks against this creature have advantage',
  'GRANTDISATK': 'attacks against this creature have disadvantage',
  'CRIT': 'critical hits on a lower roll',
  'SPEED': 'to speed',
  'TEMPHP': 'temporary hit points',
  'STR': 'to Strength', 'DEX': 'to Dexterity', 'CON': 'to Constitution',
  'INT': 'to Intelligence', 'WIS': 'to Wisdom', 'CHA': 'to Charisma',
  'IF': 'only when this is true',
  'IFT': 'only when the target matches',
};

/// One part of an effect label: a code with a value ("ATK: 2"), a bare code
/// ("ADVATK"), or a name ("Prone", "Bless").
class EffectClause {
  EffectClause(this.text) {
    final m = RegExp(r'^([A-Z][A-Z0-9]*)\s*:\s*(.*)$').firstMatch(text);
    if (m != null) {
      code = m.group(1)!;
      value = m.group(2)!.trim();
    } else if (RegExp(r'^[A-Z][A-Z0-9]+$').hasMatch(text) && effectCodes.containsKey(text)) {
      code = text;
    }
  }
  final String text;
  String? code;
  String value = '';

  bool get isName => code == null;

  String get meaning {
    final c = code;
    if (c == null) return '';
    final m = effectCodes[c];
    if (m == null) return '';
    return value.isEmpty ? m : '$value $m';
  }
}

List<EffectClause> parseEffect(String label) => [
      for (final part in label.split(';'))
        if (part.trim().isNotEmpty) EffectClause(part.trim())
    ];

/// What an effect means: each named part looked up in the shared library
/// (a condition's rules entry), each code explained.
class EffectScreen extends StatefulWidget {
  const EffectScreen({super.key, required this.link, required this.label});
  final TableLink link;
  final String label;

  @override
  State<EffectScreen> createState() => _EffectScreenState();
}

class _EffectScreenState extends State<EffectScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.link.libraryTypes == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.link.openLibrary();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final link = widget.link;
    final clauses = parseEffect(widget.label);
    final names = [for (final c in clauses) if (c.isName) c.text];
    final codes = [for (final c in clauses) if (!c.isName) c];
    final title = names.isNotEmpty ? names.first : widget.label;
    return ListenableBuilder(
      listenable: link,
      builder: (context, _) {
        final theme = Theme.of(context);
        return BackKeys(
          child: Scaffold(
            appBar: AppBar(title: Text(title)),
            body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
              Text(widget.label, style: theme.textTheme.bodySmall),
              const SizedBox(height: 12),
              if (codes.isNotEmpty)
                Card(
                  margin: const EdgeInsets.only(bottom: 16),
                  child: Column(children: [
                    for (final c in codes)
                      ListTile(
                        dense: true,
                        title: Text(c.text, style: const TextStyle(fontFamily: 'monospace')),
                        subtitle: Text(c.meaning.isEmpty ? 'An effect code Fantasy Grounds applies automatically.' : c.meaning),
                      ),
                  ]),
                ),
              for (final n in names) ..._rules(context, n),
            ]),
          ),
        );
      },
    );
  }

  List<Widget> _rules(BuildContext context, String name) {
    final link = widget.link;
    final theme = Theme.of(context);
    final header = Text(name.toUpperCase(),
        style: theme.textTheme.labelLarge?.copyWith(letterSpacing: 1.2, color: theme.colorScheme.primary));
    if (link.libraryUnsupported) return [header, const Text('The companion is too old for the library.')];
    if (link.libraryTypes == null) return [header, const LinearProgressIndicator()];
    final entry = findLibraryEntry(link, name);
    if (entry == null) {
      return [
        header,
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 16),
          child: Text('No shared rules for $name.', style: theme.textTheme.bodySmall),
        ),
      ];
    }
    final rec = link.libraryRecord(entry.path);
    return [
      header,
      const SizedBox(height: 6),
      if (rec == null && link.libraryRecords.containsKey(entry.path))
        Text("$name isn't shared with players.", style: theme.textTheme.bodySmall)
      else if (rec == null)
        const LinearProgressIndicator()
      else
        ...RecordView.build(context, rec,
            link: link,
            basePath: entry.path, onLink: (path, n) => openRecordLink(context, link, '', path, n)),
      const SizedBox(height: 16),
    ];
  }
}

/// A shared library record with this name (any type; conditions first).
LibraryEntry? findLibraryEntry(TableLink link, String name, {List<String> prefer = const ['condition']}) {
  final want = name.toLowerCase().trim();
  final matches = [for (final e in link.library) if (e.name.toLowerCase().trim() == want) e];
  if (matches.isEmpty) return null;
  matches.sort((a, b) {
    int rank(LibraryEntry e) => prefer.contains(e.type) ? prefer.indexOf(e.type) : 99;
    return rank(a).compareTo(rank(b));
  });
  return matches.first;
}

void openEffect(BuildContext context, TableLink link, String label) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => EffectScreen(link: link, label: label)));
}

// ---------------------------------------------------------------- handouts

/// Opens a handout: a shared picture full screen, or a shared record.
void openHandout(BuildContext context, TableLink link, Handout h) {
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => h.picture.isNotEmpty
        ? PictureScreen(link: link, title: h.name, imageKey: h.picture)
        : LibraryRecordScreen(link: link, entry: LibraryEntry.link(h.path, h.name)),
  ));
}

/// A shared picture, zoomable.
class PictureScreen extends StatelessWidget {
  const PictureScreen({super.key, required this.link, required this.title, required this.imageKey});
  final TableLink link;
  final String title;
  final String imageKey;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: link,
      builder: (context, _) {
        final img = link.image(imageKey);
        return BackKeys(
          child: Scaffold(
            appBar: AppBar(title: Text(title)),
            body: img == null
                ? const Center(child: CircularProgressIndicator())
                : img.bytes == null
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text("This picture can't be loaded here (it may be in a protected module). "
                              'Look at it on the GM\'s screen.', textAlign: TextAlign.center),
                        ),
                      )
                    : InteractiveViewer(
                        maxScale: 8,
                        child: Center(child: Image.memory(img.bytes!, fit: BoxFit.contain)),
                      ),
          ),
        );
      },
    );
  }
}

/// Recent handouts, newest first (shown at the top of the Library).
class HandoutList extends StatelessWidget {
  const HandoutList({super.key, required this.link});
  final TableLink link;

  @override
  Widget build(BuildContext context) {
    final list = link.handouts.reversed.toList();
    if (list.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Text('SHARED BY THE GM',
            style: theme.textTheme.labelLarge?.copyWith(letterSpacing: 1.2, color: theme.colorScheme.primary)),
      ),
      for (final h in list.take(5))
        ListTile(
          dense: true,
          leading: Icon(h.picture.isNotEmpty ? Icons.image_outlined : Icons.description_outlined),
          title: Text(h.name),
          onTap: () => openHandout(context, link, h),
        ),
      const Divider(height: 1),
    ]);
  }
}
