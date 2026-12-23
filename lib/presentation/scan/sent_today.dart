import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../domain/services/sent_items.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// On the phone: what it sent today and how far each has come, so nobody
/// has to walk to the counter to see whether a scan arrived.
class SentToday extends ConsumerWidget {
  const SentToday({super.key, this.onOnePiece = false});

  /// With its heading on the sheet: over the picture of a place.
  final bool onOnePiece;

  static const _shown = 15;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sent = ref.watch(sentTodayProvider);
    if (sent.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    final heading = SectionHeader(
      'Sent today',
      icon: PhosphorIconsBold.paperPlaneTilt,
      trailing: Text('${sent.length}', style: text.bodyMedium?.copyWith(color: AppColors.muted)),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!onOnePiece) ...[const SizedBox(height: Space.s), heading],
      Card(
        child: Column(children: [
          if (onOnePiece) Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, 0), child: heading),
          for (final (i, item) in sent.take(_shown).indexed) ...[
            if (i > 0) const Divider(indent: Space.l, endIndent: Space.l),
            FadeSlideIn(key: ValueKey(item.id), index: i, child: _SentRow(item)),
          ],
        ]),
      ),
    ]);
  }
}

class _SentRow extends StatelessWidget {
  const _SentRow(this.item);
  final SentItem item;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.m),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.name, style: text.bodyLarge, maxLines: 2, overflow: TextOverflow.ellipsis),
            Text(
              facts([DateFormat('hh:mm a').format(item.at), if (item.supplierBill) 'Supplier bill']),
              style: text.bodySmall?.copyWith(color: AppColors.muted),
            ),
          ]),
        ),
        const SizedBox(width: Space.m),
        // "Waiting" turns into "On the bill" the moment the counter has it.
        FadeOnChange(
          trigger: item.state,
          child: Text(
            item.state.label,
            style: text.labelMedium?.copyWith(
              color: switch (item.state) {
                SentState.onBill || SentState.received => AppColors.accent,
                SentState.missed => AppColors.danger,
                SentState.toCheck => AppColors.warning,
                SentState.waiting || SentState.undone || SentState.dropped => AppColors.muted,
              },
            ),
          ),
        ),
      ]),
    );
  }
}
