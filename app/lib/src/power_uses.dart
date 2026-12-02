import 'tree.dart';

/// Limited-use powers (5E: Action Surge, Channel Divinity, Ki...), worked out
/// the way FGU's own power counter does it (5E `power_page.lua`):
///
/// - Powers in a spellcasting group (`castertype` set) use spell slots: no counter.
/// - A group with `uses` > 0 is a shared pool: every power in it spends from
///   the same pool, and each power's own `cast` counts what it spent.
/// - Otherwise a power with `prepared` > 0 has its own uses; `cast` = spent.
class PowerUses {
  const PowerUses(
      {required this.max, required this.spent, required this.ownSpent, required this.pooled, this.period = ''});

  /// Number of pips.
  final int max;

  /// Filled pips (for a pool: spent by all powers in the group).
  final int spent;

  /// This power's own `cast` value (the field we write).
  final int ownSpent;

  final bool pooled;

  /// FGU's `usesperiod`: "" long rest, enc, dual, once.
  final String period;

  int get left => (max - spent).clamp(0, max);

  /// The new `cast` value for this power after tapping pip [index] (1-based),
  /// or null if nothing changes. Tapping past the filled pips spends one,
  /// tapping a filled pip gives one back (FGU's counter does the same).
  int? tap(int index) {
    if (index > spent) {
      return spent < max ? ownSpent + 1 : null;
    }
    return ownSpent > 0 ? ownSpent - 1 : null;
  }
}

/// Field names, overridable from the layout pack's `uses` block.
class PowerUsesSpec {
  PowerUsesSpec(Map<String, dynamic>? spec)
      : groupsPath = '${spec?['groupsPath'] ?? 'powergroup'}',
        groupName = '${spec?['groupName'] ?? 'name'}',
        casterType = '${spec?['casterType'] ?? 'castertype'}',
        groupUses = '${spec?['groupUses'] ?? 'uses'}',
        group = '${spec?['group'] ?? 'group'}',
        max = '${spec?['max'] ?? 'prepared'}',
        spent = '${spec?['spent'] ?? 'cast'}',
        period = '${spec?['period'] ?? 'usesperiod'}';

  final String groupsPath, groupName, casterType, groupUses, group, max, spent, period;
}

class _Group {
  _Group(this.caster, this.uses, this.period);
  final bool caster;
  final int uses;
  final String period;
  int totalSpent = 0;
}

/// Works out the counters for every power under [powersNode].
/// Returns power key -> uses, only for powers that have a counter.
Map<String, PowerUses> powerUsesFor(Object? powersNode, Object? groupsNode, PowerUsesSpec s) {
  final groups = <String, _Group>{};
  for (final g in childrenOf(groupsNode).values) {
    if (g is! Map) continue;
    final name = textAt(g, s.groupName);
    // FGU uses the first group record with a given name.
    groups.putIfAbsent(name, () {
      final caster = name.isNotEmpty && textAt(g, s.casterType).isNotEmpty;
      return _Group(caster, (numAt(g, s.groupUses) ?? 0).toInt(), textAt(g, s.period));
    });
  }
  final powers = {for (final e in childrenOf(powersNode).entries) if (e.value is Map) e.key: e.value};
  for (final p in powers.values) {
    final g = groups[textAt(p, s.group)];
    if (g != null && !g.caster) g.totalSpent += (numAt(p, s.spent) ?? 0).toInt();
  }
  final out = <String, PowerUses>{};
  powers.forEach((key, p) {
    final g = groups[textAt(p, s.group)];
    if (g != null && g.caster) return;
    final prepared = (numAt(p, s.max) ?? 0).toInt();
    final own = (numAt(p, s.spent) ?? 0).toInt();
    if (g != null && g.uses > 0) {
      final max = prepared > 0 && prepared < g.uses ? prepared : g.uses;
      out[key] = PowerUses(max: max, spent: g.totalSpent.clamp(0, max), ownSpent: own, pooled: true, period: g.period);
    } else if (prepared > 0) {
      out[key] = PowerUses(max: prepared, spent: own.clamp(0, prepared), ownSpent: own, pooled: false, period: textAt(p, s.period));
    }
  });
  return out;
}

/// "Short rest", "Long rest"... for FGU's `usesperiod` values.
String usesPeriodLabel(String period) => switch (period) {
      'enc' => 'short rest',
      'dual' => '1 per short rest, all on long rest',
      'once' => 'does not recharge',
      _ => 'long rest',
    };
