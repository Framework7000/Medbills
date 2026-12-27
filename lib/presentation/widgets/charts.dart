import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../domain/services/billing_calculator.dart';
import '../theme.dart';
import 'common.dart';
import 'motion.dart';

/// Colours for chart slices and bars, distinct on white and for most
/// colour-blind eyes (with the legend always showing the amounts).
class ChartColors {
  static const cash = Color(0xFF1E8E5A);
  static const upi = Color(0xFF2F6FB3);
  static const card = Color(0xFF7B5CC4);
  static const udhaar = Color(0xFFD08A00);
  static const out = Color(0xFFC2453D);
  static const muted = Color(0xFFB8C2CB);
}

class ChartSlice {
  final String label;
  final int paise;
  final Color color;
  const ChartSlice(this.label, this.paise, this.color);
}

/// A ring chart with the total in the middle and a legend with amounts and
/// shares, so nothing has to be read off the picture.
class DonutChart extends StatefulWidget {
  const DonutChart({super.key, required this.slices, required this.centerLabel, this.centerValue, this.centerColor, this.size = 150});
  final List<ChartSlice> slices;
  final String centerLabel;
  /// Shown in the middle instead of the total (e.g. "+₹1,200").
  final String? centerValue;
  final Color? centerColor;
  final double size;

  @override
  State<DonutChart> createState() => _DonutChartState();
}

class _DonutChartState extends State<DonutChart> {
  /// Each part's share of the ring, by its label: as it was when the figures
  /// last changed, and as drawn now. The parts of another period glide on
  /// from where they are; the first ones grow from nothing.
  Map<String, double> _from = const {};
  Map<String, double> _drawn = const {};

  @override
  void didUpdateWidget(DonutChart old) {
    super.didUpdateWidget(old);
    if (_key(old) != _key(widget)) _from = _drawn;
  }

  static String _key(DonutChart w) => _figures([for (final s in w.slices) s.paise]);

  @override
  Widget build(BuildContext context) {
    final DonutChart(:slices, :centerLabel, :centerValue, :centerColor, :size) = widget;
    final text = Theme.of(context).textTheme;
    final total = slices.fold<int>(0, (s, x) => s + math.max(0, x.paise));
    final ring = SizedBox(
      width: size,
      height: size,
      child: ChartEntrance(
        trigger: _key(widget),
        builder: (t, child) {
          _drawn = {
            for (final s in slices)
              s.label: lerpDouble(_from[s.label] ?? 0, total == 0 ? 0 : math.max(0, s.paise) / total, t)!,
          };
          return CustomPaint(painter: _DonutPainter([for (final s in slices) (_drawn[s.label]!, s.color)]), child: child);
        },
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(size * 0.2),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              FittedBox(
                child: Text(centerValue ?? formatRupees(total),
                    style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: centerColor)),
              ),
              Text(centerLabel, style: text.labelSmall?.copyWith(color: AppColors.muted), textAlign: TextAlign.center),
            ]),
          ),
        ),
      ),
    );
    final legend = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      for (final s in slices)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 12, height: 12, decoration: BoxDecoration(color: s.color, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: Space.s),
            Text('${s.label}  ', style: text.bodyMedium),
            Text(formatRupees(s.paise), style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
            if (total > 0 && s.paise > 0)
              Text('  ${(s.paise * 100 / total).toStringAsFixed(0)}%', style: text.bodySmall?.copyWith(color: AppColors.muted)),
          ]),
        ),
    ]);
    return Wrap(
      spacing: Space.l,
      runSpacing: Space.m,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.center,
      children: [ring, legend],
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.parts);

  /// Each part's share of the ring (0–1) and its colour.
  final List<(double, Color)> parts;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.16;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final arc = (Offset.zero & size).deflate(stroke / 2);
    // A pale ring underneath, so it reads as a ring from the first moment.
    canvas.drawArc(arc, 0, math.pi * 2, false, paint..color = ChartColors.muted.withValues(alpha: 0.28));
    final shown = parts.where((p) => p.$1 > 0).toList();
    var start = -math.pi / 2;
    const gap = 0.025;
    for (final (share, color) in shown) {
      final sweep = math.pi * 2 * share;
      final part = shown.length > 1 ? math.max(0.0, sweep - gap) : sweep;
      canvas.drawArc(arc, start + (sweep - part) / 2, part, false, paint..color = color);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) => !listEquals(old.parts, parts);
}

/// The figures as one value that is equal when they are.
String _figures(Iterable<int> values) => values.join(',');

/// Draws a chart in once (0 → 1, eased) when it appears and whenever
/// [trigger] changes; at once when animations are off.
class ChartEntrance extends StatefulWidget {
  const ChartEntrance({super.key, required this.trigger, required this.builder, this.child});
  final Object trigger;
  final Widget Function(double t, Widget? child) builder;
  final Widget? child;

  @override
  State<ChartEntrance> createState() => _ChartEntranceState();
}

class _ChartEntranceState extends State<ChartEntrance> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final _eased = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
  bool _started = false;

  void _play() => reduceMotion(context) ? _controller.value = 1 : _controller.forward(from: 0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _play();
  }

  @override
  void didUpdateWidget(ChartEntrance old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger) _play();
  }

  @override
  void dispose() {
    _eased.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      AnimatedBuilder(animation: _eased, builder: (_, child) => widget.builder(_eased.value, child), child: widget.child);
}

class BarSeries {
  final String label;
  final Color color;
  final List<int> values; // paise, one per bar group
  const BarSeries(this.label, this.color, this.values);
}

/// Side-by-side bars per day (or month), e.g. sales against money paid out.
/// Tap a group to see its exact amounts.
class GroupedBarChart extends StatefulWidget {
  const GroupedBarChart({super.key, required this.labels, required this.series, this.height = 180});
  final List<String> labels;
  final List<BarSeries> series;
  final double height;

  @override
  State<GroupedBarChart> createState() => _GroupedBarChartState();
}

class _GroupedBarChartState extends State<GroupedBarChart> {
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final n = widget.labels.length;
    final maxV = [for (final s in widget.series) ...s.values].fold<int>(0, math.max);
    final sel = _selected;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: Space.l, children: [
        for (final s in widget.series)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 12, height: 12, decoration: BoxDecoration(color: s.color, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: Space.xs),
            Text(s.label, style: text.bodySmall),
          ]),
      ]),
      const SizedBox(height: Space.s),
      SizedBox(
        height: widget.height,
        child: LayoutBuilder(builder: (context, c) {
          final groupW = n == 0 ? 0.0 : c.maxWidth / n;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) {
              if (groupW <= 0) return;
              final i = (d.localPosition.dx / groupW).floor().clamp(0, n - 1);
              setState(() => _selected = _selected == i ? null : i);
            },
            child: ChartEntrance(
              trigger: _figures([for (final s in widget.series) ...s.values]),
              builder: (t, _) => CustomPaint(
                size: Size(c.maxWidth, widget.height),
                painter: _BarsPainter(widget.series, n, maxV, sel, t),
              ),
            ),
          );
        }),
      ),
      const SizedBox(height: Space.xs),
      Row(children: [
        for (var i = 0; i < n; i++)
          Expanded(
            child: Text(
              n <= 16 || i % ((n / 10).ceil()) == 0 ? widget.labels[i] : '',
              textAlign: TextAlign.center,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.visible,
              style: text.labelSmall?.copyWith(color: i == sel ? AppColors.primary : AppColors.muted),
            ),
          ),
      ]),
      if (sel != null && sel < n) ...[
        const SizedBox(height: Space.s),
        Text(
          '${widget.labels[sel]}: ${[for (final s in widget.series) '${s.label} ${formatRupees(s.values[sel])}'].join(' · ')}',
          style: text.bodyMedium,
        ),
      ],
    ]);
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.series, this.n, this.maxV, this.selected, this.t);
  final List<BarSeries> series;
  final int n;
  final int maxV;
  final int? selected;

  /// How far the bars have risen, 0–1.
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = AppColors.border
      ..strokeWidth = 1;
    for (var k = 0; k <= 4; k++) {
      final y = size.height * k / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    if (n == 0 || maxV <= 0) return;
    final groupW = size.width / n;
    final inner = groupW * 0.78;
    final barW = inner / series.length;
    for (var i = 0; i < n; i++) {
      if (selected == i) {
        canvas.drawRect(Rect.fromLTWH(i * groupW, 0, groupW, size.height),
            Paint()..color = AppColors.primaryContainer.withValues(alpha: 0.6));
      }
      for (var j = 0; j < series.length; j++) {
        final v = series[j].values[i];
        if (v <= 0) continue;
        // One day after another, from the left.
        final rise = n == 1 ? t : ((t * 1.4) - 0.4 * i / (n - 1)).clamp(0.0, 1.0);
        final h = size.height * v / maxV * rise;
        if (h <= 0) continue;
        final x = i * groupW + (groupW - inner) / 2 + j * barW;
        canvas.drawRRect(
          RRect.fromRectAndCorners(Rect.fromLTWH(x + 0.5, size.height - h, math.max(1, barW - 1), h),
              topLeft: const Radius.circular(3), topRight: const Radius.circular(3)),
          Paint()..color = series[j].color,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.t != t ||
      old.n != n ||
      old.selected != selected ||
      _figures([for (final s in old.series) ...s.values]) != _figures([for (final s in series) ...s.values]);
}

/// One big figure with a label, for the top of a statement.
class StatTile extends StatelessWidget {
  const StatTile(
      {super.key, required this.label, required this.paise, this.color, this.caption, this.signed = false, this.onTap, this.icon});
  final String label;
  /// A small icon next to the label, in the figure's colour.
  final IconData? icon;
  final int paise;
  final Color? color;
  final String? caption;
  final bool signed; // show + / − in green / red
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final c = signed ? (paise >= 0 ? AppColors.accent : AppColors.danger) : color ?? AppColors.primary;
    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Space.m),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: c),
                const SizedBox(width: Space.xs),
              ],
              Expanded(
                child: Text(label,
                    style: text.labelMedium?.copyWith(color: AppColors.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ]),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: CountUpAmount(paise,
                  signed: signed, style: text.titleLarge?.copyWith(color: c, fontWeight: FontWeight.w700)),
            ),
            if (caption != null)
              Text(caption!, style: text.bodySmall?.copyWith(color: AppColors.muted), maxLines: 2, overflow: TextOverflow.ellipsis),
          ]),
        ),
      ),
    );
  }
}

/// Lays tiles out 2 per row on a phone, 4 on a wide screen.
class StatGrid extends StatelessWidget {
  const StatGrid({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth >= 900 ? 4 : (c.maxWidth >= 560 ? 3 : 2);
      // Tiles side by side are equally high, and come in one after the other.
      return Arrivals(child: Column(children: [
        for (var i = 0; i < children.length; i += cols) ...[
          if (i > 0) const SizedBox(height: Space.m),
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var j = i; j < i + cols; j++) ...[
                if (j > i) const SizedBox(width: Space.m),
                Expanded(child: j < children.length ? Arrive(turn: j, around: 6, child: children[j]) : const SizedBox()),
              ],
            ]),
          ),
        ],
      ]));
    });
  }
}
