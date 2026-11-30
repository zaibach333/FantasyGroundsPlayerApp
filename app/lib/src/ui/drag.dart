import 'package:flutter/material.dart';

import '../connection.dart';

/// What's being dragged from the sheet onto a combat tracker entry.
class ActionDrag {
  const ActionDrag({required this.actor, required this.action, required this.label});
  final String actor;
  final Map<String, dynamic> action;
  final String label;
}

/// Lets the home screen react while an action is being dragged (e.g. slide
/// the combat tracker up on a phone).
class DragStatus extends ChangeNotifier {
  ActionDrag? current;
  void start(ActionDrag d) {
    current = d;
    notifyListeners();
  }

  void end() {
    current = null;
    notifyListeners();
  }
}

class DragScope extends InheritedNotifier<DragStatus> {
  const DragScope({super.key, required DragStatus status, required super.child}) : super(notifier: status);
  static DragStatus? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<DragScope>()?.notifier;
}

/// A sheet control that performs an action when tapped and, if [drag] is
/// set, can be long-pressed and dragged onto a target in the combat tracker.
class ActionTarget extends StatelessWidget {
  const ActionTarget({
    super.key,
    required this.link,
    required this.actor,
    required this.action,
    required this.label,
    required this.child,
    this.drag = true,
  });

  final TableLink link;
  final String actor;
  final Map<String, dynamic> action;
  final String label;
  final Widget child;
  final bool drag;

  void _perform() => link.perform(actor, action, label);

  @override
  Widget build(BuildContext context) {
    final tappable = InkWell(onTap: _perform, borderRadius: BorderRadius.circular(8), child: child);
    if (!drag) return tappable;
    final data = ActionDrag(actor: actor, action: action, label: label);
    final status = DragScope.of(context);
    return LongPressDraggable<ActionDrag>(
      data: data,
      delay: const Duration(milliseconds: 250),
      hapticFeedbackOnStart: true,
      onDragStarted: () => status?.start(data),
      onDragEnd: (_) => status?.end(),
      onDraggableCanceled: (_, _) => status?.end(),
      feedback: Material(
        elevation: 8,
        borderRadius: BorderRadius.circular(20),
        color: Theme.of(context).colorScheme.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.gps_fixed, size: 18),
            const SizedBox(width: 6),
            Text(label, style: Theme.of(context).textTheme.labelLarge),
          ]),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: child),
      child: tappable,
    );
  }
}

/// A compact button used inside list rows (Attack, Damage, Cast...).
class ActionChipButton extends StatelessWidget {
  const ActionChipButton({
    super.key,
    required this.link,
    required this.actor,
    required this.action,
    required this.label,
    this.text,
    this.icon,
    this.drag = true,
  });

  final TableLink link;
  final String actor;
  final Map<String, dynamic> action;
  final String label;   // full label for status messages ("Longbow: Attack")
  final String? text;   // what the chip shows ("Attack"); defaults to the label
  final IconData? icon;
  final bool drag;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = text ?? label;
    // Long texts (big damage formulas) are cut short on the chip; the whole
    // text shows as a tooltip (hover on desktop, long-press on touch).
    return Tooltip(
      message: shown == label ? label : '$label\n$shown',
      waitDuration: const Duration(milliseconds: 400),
      child: ActionTarget(
        link: link,
        actor: actor,
        action: action,
        label: label,
        drag: drag,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 260),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 16, color: scheme.onSecondaryContainer), const SizedBox(width: 4)],
            Flexible(
              child: Text(shown,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  style: TextStyle(color: scheme.onSecondaryContainer, fontWeight: FontWeight.w600)),
            ),
          ]),
        ),
      ),
    );
  }
}

IconData iconNamed(String? name) => switch (name) {
      'swords' => Icons.sports_martial_arts,
      'target' => Icons.gps_fixed,
      'burst' => Icons.flare,
      'skills' => Icons.psychology,
      'person' => Icons.person,
      'backpack' => Icons.backpack,
      'star' => Icons.star,
      'notes' => Icons.notes,
      'dice' => Icons.casino,
      'magic' => Icons.auto_awesome,
      'heal' => Icons.healing,
      'effect' => Icons.bolt,
      'shield' => Icons.shield,
      _ => Icons.circle_outlined,
    };
