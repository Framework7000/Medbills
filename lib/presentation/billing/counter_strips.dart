import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../domain/services/billing_calculator.dart';
import '../../state/counter_bills.dart';
import '../scenery/scene_page.dart' as scene;
import '../theme.dart';
import '../widgets/common.dart';

/// "2:15 PM", "yesterday, 8:40 PM", "18 Dec, 8:40 PM".
String whenText(DateTime at, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final days = DateTime(today.year, today.month, today.day).difference(DateTime(at.year, at.month, at.day)).inDays;
  final time = DateFormat('h:mm a').format(at);
  return switch (days) {
    0 => time,
    1 => 'yesterday, $time',
    _ => '${DateFormat('d MMM').format(at)}, $time',
  };
}

/// The bills on hold, one tap from the counter: who, and how much.
class HeldBillsStrip extends StatelessWidget {
  const HeldBillsStrip({super.key, required this.bills, required this.onOpen, required this.onRemove, this.onSky = false});

  /// Whether it stands on the picture of a place.
  final bool onSky;
  final List<HeldBill> bills;
  final ValueChanged<HeldBill> onOpen;
  final ValueChanged<HeldBill> onRemove;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      key: const ValueKey('held-bills'),
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(context.isWide ? Space.l : Space.m, Space.xs, Space.m, Space.s),
      child: Row(children: [
        Icon(PhosphorIconsBold.pause, size: 16, color: onSky ? Colors.white : AppColors.muted),
        const SizedBox(width: Space.xs),
        Text('On hold', style: text.labelMedium?.merge(onSky ? scene.onSky : const TextStyle(color: AppColors.muted))),
        const SizedBox(width: Space.s),
        for (final b in bills)
          Padding(
            key: ValueKey('held-${b.id}'),
            padding: const EdgeInsets.only(right: Space.s),
            child: FadeSlideIn(
              child: InputChip(
                label: Text.rich(TextSpan(children: [
                  TextSpan(text: b.label.length > 26 ? '${b.label.substring(0, 25)}…' : b.label),
                  TextSpan(
                      text: '  ${formatRupees(b.cart.toPayPaise)}',
                      style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600)),
                ])),
                tooltip: 'On hold since ${whenText(b.at)}. Tap to bill it.',
                onPressed: () => onOpen(b),
                onDeleted: () => onRemove(b),
                deleteIcon: const Icon(PhosphorIconsBold.x, size: 14),
                deleteIconColor: AppColors.muted,
                deleteButtonTooltipMessage: 'Remove',
                backgroundColor: AppColors.surface,
              ),
            ),
          ),
      ]),
    );
  }
}

/// Over a bill that was on the counter when MedBills closed: since when.
class BroughtBackStrip extends StatelessWidget {
  const BroughtBackStrip({super.key, required this.at, this.onSky = false});
  final DateTime at;

  /// Whether it stands on the picture of a place.
  final bool onSky;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, 0),
      child: Row(children: [
        Icon(PhosphorIconsBold.clockCounterClockwise, size: 16, color: onSky ? Colors.white : AppColors.muted),
        const SizedBox(width: Space.xs),
        Expanded(
          child: Text('Unfinished bill from ${whenText(at)}',
              key: const ValueKey('brought-back'),
              style: text.bodySmall?.merge(onSky ? scene.onSky : const TextStyle(color: AppColors.muted))),
        ),
      ]),
    );
  }
}
