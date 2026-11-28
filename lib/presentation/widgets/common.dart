import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/auth_service.dart';
import '../../data/pharmacy_repository.dart';
import '../../domain/models/schedule_type.dart';
import '../../domain/services/medicine_form.dart';
import '../../domain/services/billing_calculator.dart';
import '../../domain/services/checkout_engine.dart';
import '../../domain/services/fefo_selector.dart';
import '../../domain/services/stock_summary.dart';
import '../theme.dart';

/// Turns any failure into a sentence a store employee can act on.
String friendlyError(Object error) {
  if (error is CheckoutException) return error.problems.join('\n');
  if (error is OperationException) return error.problems.join('\n');
  if (error is NotPermittedException) return error.message;
  if (error is AuthFailure) return error.message;
  if (error is InsufficientStockException) {
    return error.available == 0 ? 'Out of stock.' : 'Only ${error.available} in stock.';
  }
  if (error is FirebaseException) {
    switch (error.code) {
      case 'permission-denied':
        return 'Your account isn\'t allowed to do that.';
      case 'unavailable':
        return 'Can\'t reach the server. Check the internet connection and try again.';
      case 'aborted':
      case 'failed-precondition':
        return 'Someone else changed this at the same moment. Please try again.';
      default:
        return error.message ?? 'Server error (${error.code}).';
    }
  }
  return error.toString().replaceFirst('Exception: ', '');
}

void showMessage(BuildContext context, String message, {bool error = false}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? AppColors.danger : null,
      duration: Duration(seconds: error ? 6 : 3),
    ));
}

/// Standard loading / error handling around an [AsyncValue].
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({super.key, required this.value, required this.builder});

  final AsyncValue<T> value;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) {
    return value.when(
      data: builder,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorPanel(message: friendlyError(e)),
    );
  }
}

class ErrorPanel extends StatelessWidget {
  const ErrorPanel({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(PhosphorIconsRegular.warningCircle, color: AppColors.danger, size: 40),
          const SizedBox(height: Space.m),
          Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
        ]),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action});

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.xl),
        // Fades and rises in gently, so an empty screen doesn't just blink.
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          builder: (context, t, child) => Opacity(
            opacity: t,
            child: Transform.translate(offset: Offset(0, 12 * (1 - t)), child: child),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.primaryContainer, AppColors.primaryContainer.withValues(alpha: 0.35)],
              ),
            ),
            child: Icon(icon, size: 40, color: AppColors.primary),
          ),
          const SizedBox(height: Space.l),
          Text(title, textAlign: TextAlign.center, style: text.titleMedium),
          if (message != null) ...[
            const SizedBox(height: Space.xs),
            Text(message!, textAlign: TextAlign.center, style: text.bodyMedium?.copyWith(color: AppColors.muted)),
          ],
          if (action != null) ...[const SizedBox(height: Space.l), action!],
        ]),
        ),
      ),
    );
  }
}

/// Small rounded label, e.g. "Rx", "Low", "Expired".
/// A section's title with a small icon in the brand colour, the same on
/// every screen ("Customer", "Payment", "Batch"…), with an optional action
/// at the end.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, required this.icon, this.trailing, this.bottom = Space.s});

  final String title;
  final IconData icon;
  final Widget? trailing;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Row(children: [
        Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(color: AppColors.primaryContainer, borderRadius: BorderRadius.circular(7)),
          child: Icon(icon, size: 16, color: AppColors.primary),
        ),
        const SizedBox(width: Space.s),
        Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
        ?trailing,
      ]),
    );
  }
}

/// A small tile showing what kind of medicine this is (tablet, syrup,
/// drops, injection, cream, inhaler, device), from its name and pack.
class MedicineIcon extends StatelessWidget {
  const MedicineIcon({super.key, required this.name, required this.packLabel, this.size = 36});

  final String name;
  final String packLabel;
  final double size;

  static (IconData, Color, Color) styleOf(MedicineForm form) => switch (form) {
        MedicineForm.tablet => (PhosphorIconsRegular.pill, AppColors.primary, AppColors.primaryContainer),
        MedicineForm.liquid => (PhosphorIconsRegular.flask, const Color(0xFF1F5A99), AppColors.infoContainer),
        MedicineForm.drops => (PhosphorIconsRegular.drop, const Color(0xFF0E7490), const Color(0xFFDDF3F7)),
        MedicineForm.injection => (PhosphorIconsRegular.syringe, AppColors.danger, AppColors.dangerContainer),
        MedicineForm.topical => (PhosphorIconsRegular.eyedropper, AppColors.warning, AppColors.warningContainer),
        MedicineForm.inhaler => (PhosphorIconsRegular.sprayBottle, const Color(0xFF5B3FA0), const Color(0xFFECE6F7)),
        MedicineForm.device => (PhosphorIconsRegular.bandaids, AppColors.muted, AppColors.infoContainer),
        MedicineForm.other => (PhosphorIconsRegular.firstAidKit, AppColors.muted, AppColors.infoContainer),
      };

  @override
  Widget build(BuildContext context) {
    final (icon, fg, bg) = styleOf(medicineFormOf(name, packLabel));
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(size * 0.28)),
      child: Icon(icon, size: size * 0.55, color: fg),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, required this.foreground, required this.background, this.tooltip});

  final String label;
  final Color foreground;
  final Color background;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(4)),
      child: Text(label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: foreground, fontWeight: FontWeight.w600)),
    );
    return tooltip == null ? pill : Tooltip(message: tooltip!, child: pill);
  }
}

class ScheduleBadge extends StatelessWidget {
  const ScheduleBadge(this.schedule, {super.key});
  final ScheduleType schedule;

  @override
  Widget build(BuildContext context) {
    switch (schedule) {
      case ScheduleType.otc:
        return const SizedBox.shrink();
      case ScheduleType.scheduleH:
        return const Pill('Rx', foreground: AppColors.warning, background: AppColors.warningContainer,
            tooltip: 'Schedule H — sell only against a prescription');
      case ScheduleType.scheduleH1:
        return const Pill('H1', foreground: AppColors.danger, background: AppColors.dangerContainer,
            tooltip: 'Schedule H1 — prescription + register entry required');
      case ScheduleType.scheduleX:
        return const Pill('X', foreground: AppColors.danger, background: AppColors.dangerContainer,
            tooltip: 'Schedule X — prescription + register entry required');
      case ScheduleType.unknown:
        return const Pill('Unclassified', foreground: AppColors.muted, background: AppColors.infoContainer,
            tooltip: 'Set the drug schedule before selling');
    }
  }
}

class StockFlags extends StatelessWidget {
  const StockFlags(this.stock, {super.key});
  final StockSummary stock;

  @override
  Widget build(BuildContext context) {
    final flags = <Widget>[
      if (stock.isOutOfStock)
        const Pill('Out of stock', foreground: AppColors.danger, background: AppColors.dangerContainer)
      else if (stock.isLowStock)
        const Pill('Low', foreground: AppColors.warning, background: AppColors.warningContainer),
      if (stock.hasExpiringSoon)
        const Pill('Expiring', foreground: AppColors.warning, background: AppColors.warningContainer,
            tooltip: 'A batch expires within 90 days'),
      if (stock.hasExpiredStock)
        const Pill('Expired stock', foreground: AppColors.danger, background: AppColors.dangerContainer,
            tooltip: 'Remove expired strips from the shelf'),
    ];
    if (flags.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: Space.xs, runSpacing: Space.xs, children: flags);
  }
}

/// Labelled amount row used in bill summaries.
class AmountRow extends StatelessWidget {
  const AmountRow(this.label, this.value, {super.key, this.emphasis = false});
  final String label;
  final String value;
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final style = emphasis ? text.titleMedium : text.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        Expanded(child: Text(label, style: style?.copyWith(color: emphasis ? null : AppColors.muted))),
        const SizedBox(width: Space.s),
        Text(value, style: style, textAlign: TextAlign.right),
      ]),
    );
  }
}

/// A rupee amount that eases to a new value instead of jumping straight to
/// it — the running total on a counter where stock arrives live (scans,
/// remote sales) should visibly count, not just change.
class CountUpAmount extends StatelessWidget {
  const CountUpAmount(this.paise, {super.key, this.style, this.textAlign});
  final int paise;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: paise.toDouble()),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Text(formatRupees(value.round()), style: style, textAlign: textAlign),
    );
  }
}

Future<bool> confirmDialog(BuildContext context,
    {required String title, required String message, String confirmLabel = 'Confirm', bool danger = false}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Back')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: AppColors.danger) : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Constrains dialog content so it never exceeds the screen on a phone and
/// never stretches absurdly wide on a desktop.
class DialogBody extends StatelessWidget {
  const DialogBody({super.key, required this.child, this.maxWidth = 460});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth, minWidth: 280),
      child: SingleChildScrollView(child: child),
    );
  }
}

/// Opens [onDoubleClick] on a mouse double-click (the PC way to edit), without
/// slowing down ordinary taps on whatever is inside. Touch is left alone —
/// on a phone the same edit is a tap or a long-press elsewhere.
class DoubleClickArea extends StatefulWidget {
  const DoubleClickArea({super.key, required this.onDoubleClick, required this.child});
  final VoidCallback? onDoubleClick;
  final Widget child;

  @override
  State<DoubleClickArea> createState() => _DoubleClickAreaState();
}

class _DoubleClickAreaState extends State<DoubleClickArea> {
  Duration? _lastDown;
  Offset? _lastAt;

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          if (e.kind != PointerDeviceKind.mouse || widget.onDoubleClick == null) return;
          final last = _lastDown;
          final at = _lastAt;
          if (last != null && at != null && e.timeStamp - last < kDoubleTapTimeout && (e.position - at).distance < kDoubleTapSlop) {
            _lastDown = null;
            widget.onDoubleClick!();
          } else {
            _lastDown = e.timeStamp;
            _lastAt = e.position;
          }
        },
        child: widget.child,
      );
}
