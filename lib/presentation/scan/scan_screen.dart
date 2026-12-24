import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/services/billing_calculator.dart';
import '../../platform/device_features.dart';
import '../../state/appearance.dart';
import '../../state/providers.dart';
import '../scenery/festive.dart';
import '../scenery/scene_page.dart';
import '../scenery/top_bar.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'barcode_scanner_screen.dart';
import 'scan_billing.dart';
import 'sent_today.dart';
import 'smart_camera.dart';

/// Everything that starts with a scan, in one place. On the phone this is a
/// main tab: the phone is the store's scanner — into its own bill or a
/// counter's, reading packs, and photographing supplier bills.
class ScanScreen extends ConsumerStatefulWidget {
  const ScanScreen({super.key});

  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen> {
  final _code = TextEditingController();
  ScanFeedback? _feedback;

  /// Once per app start: a phone goes straight into the camera.
  static bool _openedOnStart = false;

  @override
  void initState() {
    super.initState();
    if (!_openedOnStart && smartCameraAvailable && ref.read(autoOpenSmartScanProvider)) {
      _openedOnStart = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) openSmartScanner(context, ref);
      });
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submitCode() async {
    final raw = _code.text.trim();
    if (raw.isEmpty) return;
    final feedback = await handleScannedCode(context, ref, raw, toCounter: false);
    if (!mounted) return;
    setState(() {
      _feedback = feedback;
      _code.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final cart = ref.watch(cartProvider);
    final target = ref.watch(scanTargetProvider);
    final phone = DeviceFeatures.isPhone;
    final inPlace = ref.watch(placeProvider) != null;
    // Over the picture of a place nothing dark is written straight on it.
    Widget line(Widget words) =>
        inPlace ? Card(child: Padding(padding: const EdgeInsets.all(Space.m), child: words)) : words;
    final mode = phone ? ref.watch(scanModeProvider) : ScanMode.selling;

    Widget action({
      required IconData icon,
      required String title,
      required String subtitle,
      VoidCallback? onTap,
      Widget? extra,
    }) {
      return Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(Space.l),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(icon, size: 30, color: onTap == null && extra == null ? AppColors.muted : AppColors.primary),
                const SizedBox(width: Space.m),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: text.titleMedium?.copyWith(color: onTap == null && extra == null ? AppColors.muted : null)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: text.bodySmall?.copyWith(color: AppColors.muted)),
                  ]),
                ),
                if (onTap != null) rowArrow,
              ]),
              if (extra != null) ...[const SizedBox(height: Space.m), extra],
            ]),
          ),
        ),
      );
    }

    final cards = <Widget>[
      if (DeviceFeatures.cameraScanning)
        action(
          icon: PhosphorIconsBold.scanSmiley,
          title: 'Smart Scan',
          subtitle: mode == ScanMode.receiving
              ? 'Photograph each pack — they build into one bill to review.'
              : target == null
                  ? 'Barcode adds it; camera reads a pack or a bill.'
                  : 'Scans go to ${target.name}\'s bill.',
          onTap: () => openSmartScanner(context, ref),
          extra: const SmartScanHeader(),
        ),
      if (!phone)
        action(
          icon: PhosphorIconsBold.barcode,
          title: 'USB / Bluetooth scanner',
          subtitle: 'Scan or type a code, then Enter — goes onto the Billing bill.',
          extra: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: _code,
              decoration: const InputDecoration(hintText: 'Barcode', prefixIcon: Icon(PhosphorIconsBold.qrCode)),
              onSubmitted: (_) => _submitCode(),
            ),
            if (_feedback != null) ...[
              const SizedBox(height: Space.s),
              Text(_feedback!.message,
                  style: text.bodyMedium?.copyWith(color: _feedback!.ok ? AppColors.accent : AppColors.danger)),
              if (_feedback!.onAction != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(onPressed: _feedback!.onAction, child: Text(_feedback!.actionLabel ?? 'Fix')),
                ),
            ],
          ]),
        ),
      if (!DeviceFeatures.cameraScanning)
        action(
          icon: PhosphorIconsBold.fileText,
          title: 'Read a medicine pack',
          subtitle: 'Works on the phone.',
          onTap: null,
        ),
      if (!phone)
        line(Text(
          'To use the phone as this counter\'s scanner: Billing → Scan (F3) → "Use a phone as the scanner".',
          style: text.bodySmall?.copyWith(color: AppColors.muted),
        )),
    ];
    final bar = inPlace ? MediaQuery.paddingOf(context).top + kToolbarHeight : 0.0;
    final sent = phone && inPlace ? ref.watch(sentTodayProvider.select((s) => s.length)) : 0;

    return Scaffold(
      extendBodyBehindAppBar: inPlace,
      appBar: TopBar(
        onPage: true,
        title: const Text('Scan'),
        actions: inPlace ? const [SunNote(), SizedBox(width: Space.l)] : null,
      ),
      body: ScenePage(
        inset: MediaQuery.paddingOf(context).top,
        words: bar + (phone ? 190 : 330),
        covered: phone && sent > 0 ? bar + 250 + sent * 65 : null,
        child: Padding(
          padding: EdgeInsets.only(top: bar),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: EdgeInsets.fromLTRB(Space.l, inPlace ? Space.s : Space.l, Space.l, Space.l),
                children: [
                  if (!cart.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.m),
                      child: line(Text(
                        'Bill on this device: ${cart.lines.length} line${cart.lines.length == 1 ? '' : 's'} · '
                        '${formatRupees(cart.summary.payablePaise)} — open Billing to complete it.',
                        style: text.bodyMedium,
                      )),
                    ),
                  const Padding(padding: EdgeInsets.only(bottom: Space.m), child: NotDeliveredScans()),
                  for (final (i, c) in cards.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.m),
                      child: i == 0 ? SnowCapped(inset: 11, child: c) : c,
                    ),
                  if (phone) SentToday(onOnePiece: inPlace),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
