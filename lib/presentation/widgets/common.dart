import 'dart:async' show TimeoutException;
import 'dart:math' as math;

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

/// The store's own word for what went wrong. It may come wrapped in another
/// error, as text (from inside a transaction, in a browser).
String? _codeOf(Object error) => error is FirebaseException
    ? error.code
    : RegExp(r'\[(?:cloud_firestore|firebase_\w+)/([\w-]+)\]').firstMatch(error.toString())?.group(1);

/// Turns any failure into a sentence a store employee can act on.
String friendlyError(Object error) {
  if (error is CheckoutException) return error.problems.join('\n');
  if (error is OperationException) return error.problems.join('\n');
  if (error is NotPermittedException) return error.message;
  if (error is AuthFailure) return error.message;
  if (error is TimeoutException) return 'This is taking too long. Check the internet and try again.';
  if (error is InsufficientStockException) {
    return error.available == 0 ? 'Out of stock.' : 'Only ${error.available} in stock.';
  }
  final code = _codeOf(error);
  if (code != null) {
    switch (code) {
      case 'permission-denied':
        return 'Your account isn\'t allowed to do that.';
      case 'unavailable':
        return 'Can\'t reach the server. Check the internet connection and try again.';
      case 'deadline-exceeded':
      case 'network-request-failed':
        return 'The internet is too slow right now. Please try again.';
      case 'resource-exhausted':
        return 'The database is over its limit for today. Try again after some time.';
      case 'aborted':
      case 'failed-precondition':
        return 'Someone else changed this at the same moment. Please try again.';
      default:
        return (error is FirebaseException ? error.message : null) ?? 'Server error ($code).';
    }
  }
  return error.toString().replaceFirst(RegExp(r'^(?:Error: )?(?:Dart exception: )?(?:Exception: )?'), '');
}

/// The store said no, so trying the same again will not help. After any other
/// error (no internet, no answer in time) it may even have been saved.
bool wasRefused(Object error) =>
    error is OperationException ||
    error is CheckoutException ||
    error is NotPermittedException ||
    _codeOf(error) == 'permission-denied';

/// Runs [save]; when the store can't be reached, offers to try again, so
/// nothing has to be typed a second time. [save] must save under one record
/// id, however often it runs. Null when it wasn't saved.
Future<T?> untilSaved<T>(BuildContext context, Future<T> Function() save) async {
  while (true) {
    try {
      return await save();
    } catch (e) {
      if (!context.mounted) return null;
      if (wasRefused(e)) {
        showMessage(context, friendlyError(e), error: true);
        return null;
      }
      final again =
          await confirmDialog(context, title: 'Not saved yet', message: friendlyError(e), confirmLabel: 'Try again');
      if (!again || !context.mounted) return null;
    }
  }
}

/// [action] ("Open bill") is a button on the message; it goes away by itself
/// all the same.
void showMessage(BuildContext context, String message, {bool error = false, String? action, VoidCallback? onAction}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? AppColors.danger : null,
      behavior: SnackBarBehavior.floating,
      margin: messageMargin(context),
      duration: Duration(seconds: error || action != null ? 6 : 3),
      persist: false,
      action: action == null ? null : SnackBarAction(label: action, onPressed: onAction ?? () {}),
    ));
}

/// Where a message comes up. On a wide screen it is a compact card at the
/// lower left: clear of the menu, and of the buttons that stand at the right
/// ("Complete sale"). On a phone it takes the width.
EdgeInsets? messageMargin(BuildContext context) {
  if (!context.isWide) return null;
  const left = 96.0, buttons = 376.0;
  final room = context.screenWidth - left;
  final width = room - buttons < 480 ? room - buttons : 480.0;
  return EdgeInsets.fromLTRB(left, 0, room - width, Space.l);
}

/// A part of a screen with its own place for messages: [showMessage] from
/// inside [child] comes up there, never over the button below it.
class MessageArea extends StatelessWidget {
  const MessageArea({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ScaffoldMessenger(
        child: Scaffold(backgroundColor: Colors.transparent, resizeToAvoidBottomInset: false, body: child),
      );
}

/// Asks for a day, up to today unless [last] says otherwise. It opens on
/// [current], or on the nearest day there is: a date misread from a bill can
/// lie outside the calendar.
Future<DateTime?> pickDay(BuildContext context, {DateTime? current, required DateTime first, DateTime? last, String? helpText}) {
  final end = last ?? DateTime.now();
  final day = current ?? end;
  return showDatePicker(
    context: context,
    firstDate: first,
    lastDate: end,
    initialDate: day.isBefore(first) ? first : (day.isAfter(end) ? end : day),
    helpText: helpText,
  );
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
      loading: () => const LoadingRows(),
      error: (e, _) => ErrorPanel(message: friendlyError(e)),
    );
  }
}

/// Where a list is about to appear: its rows in pale grey, still. They fade
/// in only after a moment, so a list that is ready at once never blinks.
class LoadingRows extends StatelessWidget {
  const LoadingRows({super.key});

  @override
  Widget build(BuildContext context) {
    final rows = Semantics(
      label: 'Loading',
      // Fills the space it is given; one row high where there is no limit
      // (inside a scrolling page).
      child: const LimitedBox(
        maxHeight: 72,
        maxWidth: 320,
        child: SizedBox.expand(child: ClipRect(child: CustomPaint(painter: _RowsPainter()))),
      ),
    );
    if (reduceMotion(context)) return rows;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: const Interval(0.35, 1, curve: Curves.easeOut),
      builder: (_, t, child) => Opacity(opacity: t, child: child),
      child: rows,
    );
  }
}

class _RowsPainter extends CustomPainter {
  const _RowsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const rowHeight = 72.0;
    void bar(double x, double y, double w, double h, double alpha) => canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(h / 2)),
        Paint()..color = AppColors.border.withValues(alpha: alpha));
    final n = math.min(6, math.max(1, (size.height / rowHeight).floor()));
    final width = math.max(0.0, size.width - Space.l * 2);
    for (var i = 0; i < n; i++) {
      final y = i * rowHeight;
      final alpha = 0.9 - i * 0.13; // fades away down the page
      bar(Space.l, y + 22, width * (i.isEven ? 0.42 : 0.34), 12, alpha);
      bar(Space.l, y + 44, width * (i.isEven ? 0.62 : 0.7), 9, alpha * 0.7);
      bar(Space.l + width - 64, y + 28, 64, 12, alpha);
    }
  }

  @override
  bool shouldRepaint(_RowsPainter old) => false;
}

/// Shown over figures read while the internet was away.
class OfflineNote extends StatelessWidget {
  const OfflineNote({super.key, required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Row(children: [
        const Icon(PhosphorIconsBold.wifiSlash, size: 16, color: AppColors.warning),
        const SizedBox(width: Space.s),
        Expanded(
          child: Text('No internet: some bills may be missing here.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.warning)),
        ),
        TextButton(onPressed: onRetry, child: const Text('Try again')),
      ]);
}

/// Under a search of the latest bills: look through all the older ones too.
class SearchOlderButton extends StatelessWidget {
  const SearchOlderButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(Space.m),
        child: Center(
          child: OutlinedButton(
              key: const ValueKey('search-older'), onPressed: onPressed, child: const Text('Search older bills')),
        ),
      );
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
          const Icon(PhosphorIconsBold.warningCircle, color: AppColors.danger, size: 40),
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
        child: FadeSlideIn(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 48, color: AppColors.primary.withValues(alpha: 0.75)),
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

/// In place of a main button's label while it works. The button is greyed
/// out then, so the ring is in the brand colour, not white on grey.
class ButtonSpinner extends StatelessWidget {
  const ButtonSpinner({super.key});

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary));
}

/// The arrow at the end of a row that opens something: small and quiet.
const rowArrow = Icon(PhosphorIconsBold.caretRight, size: 16, color: AppColors.muted);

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
        Icon(icon, size: 18, color: AppColors.primary),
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
        MedicineForm.tablet => (PhosphorIconsBold.pill, AppColors.primary, AppColors.primaryContainer),
        MedicineForm.liquid => (PhosphorIconsBold.flask, const Color(0xFF1F5A99), AppColors.infoContainer),
        MedicineForm.drops => (PhosphorIconsBold.drop, const Color(0xFF0E7490), const Color(0xFFDDF3F7)),
        MedicineForm.injection => (PhosphorIconsBold.syringe, AppColors.danger, AppColors.dangerContainer),
        MedicineForm.topical => (PhosphorIconsBold.eyedropper, AppColors.warning, AppColors.warningContainer),
        MedicineForm.inhaler => (PhosphorIconsBold.sprayBottle, const Color(0xFF5B3FA0), const Color(0xFFECE6F7)),
        MedicineForm.device => (PhosphorIconsBold.bandaids, AppColors.muted, AppColors.infoContainer),
        MedicineForm.other => (PhosphorIconsBold.firstAidKit, AppColors.muted, AppColors.infoContainer),
      };

  @override
  Widget build(BuildContext context) {
    final (icon, fg, _) = styleOf(medicineFormOf(name, packLabel));
    return SizedBox(width: size, height: size, child: Icon(icon, size: size * 0.62, color: fg));
  }
}

/// A small delete button: quiet grey, red only when pointed at or pressed.
final quietDelete = IconButton.styleFrom(
  hoverColor: AppColors.dangerContainer,
  highlightColor: AppColors.dangerContainer,
).copyWith(
  foregroundColor: WidgetStateProperty.resolveWith((states) =>
      states.contains(WidgetState.hovered) || states.contains(WidgetState.pressed) ? AppColors.danger : AppColors.muted),
);

/// Small rounded label, e.g. "Rx", "Low", "Expired".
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
  const CountUpAmount(this.paise, {super.key, this.style, this.textAlign, this.signed = false});
  final int paise;

  /// Show + or − in front (plus / minus of a period).
  final bool signed;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    String show(int p) => signed ? '${p >= 0 ? '+' : '−'}${formatRupees(p.abs())}' : formatRupees(p);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: paise.toDouble()),
      duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Text(show(value.round()), style: style, textAlign: textAlign),
    );
  }
}

/// A search box: what is typed filters at once, the small x empties it.
class SearchBox extends StatelessWidget {
  const SearchBox({super.key, required this.controller, required this.hint, required this.onChanged, this.autofocus = false});
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) => TextField(
          controller: controller,
          autofocus: autofocus,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass),
            suffixIcon: controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(PhosphorIconsBold.x),
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                    },
                  ),
          ),
          onChanged: onChanged,
        ),
      );
}

/// Small facts on one line ("Batch A1 · Exp 10/28 · ₹35.00"). When the line
/// is full it breaks between two facts, never inside one ("Exp" / "10/28").
String facts(Iterable<String?> parts) =>
    [for (final p in parts) if (p != null && p.isNotEmpty) p.replaceAll(' ', '\u00A0')].join('\u00A0· ');

/// [facts] with room to spare or not: when they need more lines, no line ends
/// in a dot, no fact is cut in two, and the lines come out about equally long.
/// (Not inside an IntrinsicHeight/IntrinsicWidth: it has to know its width.)
class FactsText extends StatelessWidget {
  const FactsText(this.parts, {super.key, this.style});
  final Iterable<String?> parts;
  final TextStyle? style;

  static const _dot = '\u00A0·\u00A0';

  @override
  Widget build(BuildContext context) {
    final words = [for (final p in parts) if (p != null && p.isNotEmpty) p.replaceAll(' ', '\u00A0')];
    final painter = TextPainter(textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context));
    final own = DefaultTextStyle.of(context).style.merge(style);
    double width(String s) => (painter
          ..text = TextSpan(text: s, style: own)
          ..layout())
        .width;
    final widths = [for (final w in words) width(w)];
    final dot = width(_dot);
    painter.dispose();
    return LayoutBuilder(
      builder: (context, box) => Text(
        [for (final line in breakFacts(widths, dot, box.maxWidth)) words.sublist(line.$1, line.$2).join(_dot)].join('\n'),
        style: style,
      ),
    );
  }

  /// Which facts go on which line, as (first, after the last): as few lines as
  /// fit in [room], and among those the ones whose longest line is shortest.
  static List<(int, int)> breakFacts(List<double> widths, double dot, double room) {
    final n = widths.length;
    if (n == 0) return const [];
    double line(int from, int to) =>
        widths.sublist(from, to).fold(0.0, (a, b) => a + b) + dot * (to - from - 1);
    // best[i]: lines and longest line for the facts from i on, and where the
    // first of those lines ends. A single fact always may stand alone.
    final best = List<(int, double, int)>.filled(n + 1, (0, 0, n));
    for (var i = n - 1; i >= 0; i--) {
      (int, double, int)? pick;
      for (var end = i + 1; end <= n; end++) {
        final w = line(i, end);
        if (w > room && end > i + 1) break;
        final rest = best[end];
        final longest = w > rest.$2 ? w : rest.$2;
        if (pick == null || rest.$1 + 1 < pick.$1 || (rest.$1 + 1 == pick.$1 && longest < pick.$2)) {
          pick = (rest.$1 + 1, longest, end);
        }
      }
      best[i] = pick!;
    }
    return [for (var i = 0; i < n; i = best[i].$3) (i, best[i].$3)];
  }
}

/// "5%", "2.5%": a rate without a needless ".0".
String percentText(double rate) => '${rate == rate.roundToDouble() ? rate.toStringAsFixed(0) : rate.toStringAsFixed(1)}%';

/// A tick that draws itself once inside a filled disc: "saved".
class DrawnTick extends StatelessWidget {
  const DrawnTick({super.key, required this.size, required this.color, this.tick});
  final double size;

  /// The disc; [tick] is the line on it (the theme's colour if not given).
  final Color color;
  final Color? tick;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Saved',
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 560),
          builder: (_, t, _) =>
              CustomPaint(size: Size.square(size), painter: _TickPainter(t, color, tick ?? AppColors.primary)),
        ),
      );
}

class _TickPainter extends CustomPainter {
  const _TickPainter(this.t, this.disc, this.tick);
  final double t;
  final Color disc;
  final Color tick;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final grow = Curves.easeOutCubic.transform((t / 0.5).clamp(0.0, 1.0));
    canvas.drawCircle(size.center(Offset.zero), s / 2 * (0.7 + 0.3 * grow), Paint()..color = disc.withValues(alpha: disc.a * grow));
    final drawn = Curves.easeInOutCubic.transform(((t - 0.3) / 0.7).clamp(0.0, 1.0));
    if (drawn <= 0) return;
    final path = Path()
      ..moveTo(s * 0.29, s * 0.52)
      ..lineTo(s * 0.44, s * 0.67)
      ..lineTo(s * 0.72, s * 0.36);
    final line = path.computeMetrics().first;
    canvas.drawPath(
      line.extractPath(0, line.length * drawn),
      Paint()
        ..color = tick
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.095
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.t != t || old.disc != disc || old.tick != tick;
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

/// Whether motion is turned down (the phone's "remove animations" setting).
bool reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// A list item easing in: a short fade and an 8 px rise. The first few rows
/// of a list follow one another by [index]; later rows (scrolled to) and
/// anything past [index] 10 appear at once, so long lists never feel slow.
class FadeSlideIn extends StatelessWidget {
  const FadeSlideIn({super.key, required this.child, this.index = 0});
  final Widget child;
  final int index;

  static const _base = 240, _step = 40;

  @override
  Widget build(BuildContext context) {
    if (index > 10 || reduceMotion(context)) return child;
    final total = _base + index * _step;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(index * _step / total, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * 8), child: child),
      ),
    );
  }
}

/// Text that changes with a quick roll: the old value slides out, the new
/// one in (a quantity, a count). Same text: nothing moves.
class RollingText extends StatelessWidget {
  const RollingText(this.text, {super.key, this.style, this.textAlign});
  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.35), end: Offset.zero).animate(animation),
          child: child,
        ),
      ),
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.center, children: [...previous, ?current]),
      child: Text(text, key: ValueKey(text), style: style, textAlign: textAlign),
    );
  }
}

/// Fades its child in again, with a slight rise, whenever [trigger]
/// changes — for switching between tabs without losing their state.
class FadeOnChange extends StatefulWidget {
  const FadeOnChange({super.key, required this.trigger, required this.child});
  final Object trigger;
  final Widget child;

  @override
  State<FadeOnChange> createState() => _FadeOnChangeState();
}

class _FadeOnChangeState extends State<FadeOnChange> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 220), value: 1);
  late final _curve = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);

  @override
  void didUpdateWidget(FadeOnChange old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger && !reduceMotion(context)) _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _curve,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.012), end: Offset.zero).animate(_curve),
          child: widget.child,
        ),
      );
}
