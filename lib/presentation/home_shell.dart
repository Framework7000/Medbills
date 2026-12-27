import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/app_user.dart';
import '../domain/models/bill_scan.dart';
import '../platform/device_features.dart';
import '../state/appearance.dart';
import '../state/providers.dart';
import 'accounts/purchase_payment_screen.dart';
import 'billing/billing_screen.dart';
import 'customers/customers_screen.dart';
import 'inventory/inventory_screen.dart';
import 'purchases/bill_scan_screen.dart' show BillReviewScreen;
import 'purchases/purchases_screen.dart';
import 'reports/reports_screen.dart';
import 'scan/scan_billing.dart' show PhoneStartup;
import 'scan/scan_screen.dart';
import 'sales/bill_history_screen.dart';
import 'sales/returns_screen.dart';
import 'scenery/art.dart';
import 'scenery/festive.dart';
import 'scenery/scenery.dart';
import 'scenery/top_bar.dart';
import 'settings/settings_screen.dart';
import 'theme.dart';
import 'widgets/brand_mark.dart';
import 'widgets/common.dart';
import 'widgets/motion.dart';
import 'widgets/sleeper.dart';

class _Destination {
  const _Destination(this.label, this.icon, this.selectedIcon, this.builder);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget Function() builder;
}

List<_Destination> _destinationsFor(UserRole role, {required bool udhaarEnabled}) => [
      _Destination('Billing', PhosphorIconsBold.cashRegister, PhosphorIconsFill.cashRegister, () => const BillingScreen()),
      _Destination('Scan', PhosphorIconsBold.scanSmiley, PhosphorIconsFill.scanSmiley, () => const ScanScreen()),
      _Destination('Stock', PhosphorIconsBold.package, PhosphorIconsFill.package, () => const InventoryScreen()),
      _Destination('Bills', PhosphorIconsBold.receipt, PhosphorIconsFill.receipt, () => const BillHistoryScreen()),
      // Off by default — the owner turns this on in Settings.
      if (udhaarEnabled)
        _Destination('Udhaar', PhosphorIconsBold.wallet, PhosphorIconsFill.wallet,
            () => const CustomersScreen()),
      if (role.canManageStock)
        _Destination('Purchases', PhosphorIconsBold.truck, PhosphorIconsFill.truck, () => const PurchasesScreen()),
      if (role.canManageStock)
        _Destination(paymentsLabel, PhosphorIconsBold.handCoins, PhosphorIconsFill.handCoins,
            () => const PurchasePaymentScreen()),
      // A customer brings medicines back: find the bill, return, done.
      if (role.canCancelSales)
        _Destination('Returns', PhosphorIconsBold.arrowUUpLeft, PhosphorIconsFill.arrowUUpLeft, () => const ReturnsScreen()),
      if (role.canViewReports)
        _Destination('Reports', PhosphorIconsBold.trendUp, PhosphorIconsFill.trendUp, () => const ReportsScreen()),
      _Destination('Settings', PhosphorIconsBold.gear, PhosphorIconsFill.gear, () => const SettingsScreen()),
    ];

const paymentsLabel = 'Purchase & Payment';

/// The section last open, kept above the app so a colour-theme change
/// (which rebuilds the app) comes back to the same place.
final homeTabProvider = StateProvider<int?>((ref) => null);

/// Bottom-bar slots on a phone; the rest live behind "More".
const _phonePrimaryCount = 4;

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  // A phone is the shop's scanner: it opens on Scan. Computers open on Billing.
  late int _index = ref.read(homeTabProvider) ?? (DeviceFeatures.isPhone && PhoneStartup.scannerFirst ? 1 : 0);

  /// The sections opened so far. The others are not built yet: the app opens
  /// sooner, and what nobody looks at has nothing to do.
  final _opened = <String>{};

  Widget _section(int i, _Destination d) {
    final open = i == _index;
    if (open) _opened.add(d.label);
    if (!_opened.contains(d.label)) return const SizedBox();
    return Sleeper(awake: open, child: OpenSection(open: open, child: TickerMode(enabled: open, child: d.builder())));
  }

  void _select(int i) {
    // Where a message takes the whole width it would lie over the button of
    // the next section.
    if (i != _index && !context.isWide) ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
    setState(() => _index = i);
    ref.read(homeTabProvider.notifier).state = i;
  }

  /// Supplier bills already known when this computer opened, plus those
  /// announced since — so each new one from a phone is announced once.
  Set<String>? _seenBillScans;

  void _announceNewBills(List<BillScan>? scans) {
    if (scans == null) return;
    final seen = _seenBillScans;
    if (seen == null) {
      _seenBillScans = {for (final s in scans) s.id};
      return;
    }
    final now = DateTime.now();
    for (final s in scans) {
      if (!seen.add(s.id) || s.status != BillScanStatus.draft || now.difference(s.createdAt).inMinutes.abs() > 10) {
        continue;
      }
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        duration: const Duration(seconds: 10),
        persist: false, // it may not lie over the counter until someone answers it
        behavior: SnackBarBehavior.floating,
        margin: messageMargin(context),
        content: Text('New supplier bill${s.createdByName.isEmpty ? '' : ' from ${s.createdByName}'}'
            '${s.draft.invoiceNumber.isEmpty ? '' : ' · ${s.draft.invoiceNumber}'}'),
        action: SnackBarAction(
          label: 'Review',
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BillReviewScreen(scanId: s.id))),
        ),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    // A page elsewhere can lead back to a section ("Bill again" → Billing).
    ref.listen(homeTabProvider, (_, tab) {
      if (tab != null && tab != _index) setState(() => _index = tab);
    });
    final user = ref.watch(currentUserProvider)!;
    final udhaarEnabled = ref.watch(storeProvider).valueOrNull?.udhaarEnabled ?? false;
    final destinations = _destinationsFor(user.role, udhaarEnabled: udhaarEnabled);
    // The counter computer hears about a supplier bill photographed on a
    // phone the moment it is saved, with a button to review it.
    if (!DeviceFeatures.isPhone && user.role.canManageStock) {
      ref.listen<AsyncValue<List<BillScan>>>(billScansProvider, (_, next) => _announceNewBills(next.valueOrNull));
      // Bills that were already there when this computer opened are known,
      // not new.
      if (_seenBillScans == null) _announceNewBills(ref.read(billScansProvider).valueOrNull);
    }
    if (_index >= destinations.length) _index = 0;

    // Low/out-of-stock count, shown as a badge on Stock so it needs no
    // separate "check your notifications" step.
    final stockAlerts = ref.watch(stockAlertsProvider);
    // Supplier bills due within 3 days or late, on Purchase & Payment.
    final toPay = user.role.canManageStock
        ? ref.watch(supplierLedgerProvider).valueOrNull?.remindersAt(DateTime.now()).length ?? 0
        : 0;
    Widget icon(_Destination d, IconData icon) {
      final count = d.label == 'Stock' ? stockAlerts : (d.label == paymentsLabel ? toPay : 0);
      return count > 0
          ? Badge(
              label: Text('$count'),
              backgroundColor: d.label == paymentsLabel ? AppColors.warning : null,
              child: Icon(icon),
            )
          : Icon(icon);
    }

    if (context.usesRail) {
      // A theme with a place runs its picture along the top of the whole
      // window: the rail's end of it here, the rest behind the screen's title.
      final place = ref.watch(placeProvider);
      final head = place == null ? 0.0 : kToolbarHeight;
      final onPage = const {'Billing', 'Scan'}.contains(destinations[_index].label);
      final room = context.screenWidth - MediaQuery.paddingOf(context).horizontal;
      return Scaffold(
        // On a phone held sideways the clock stands on the page itself.
        body: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.dark,
          child: SafeArea(
            // Built the same way in every theme: changing it must not start
            // the screens anew, with what is typed on them.
            child: Row(children: [
              // As wide as its longest word (more with large text), and its
              // head with it.
              Stack(clipBehavior: Clip.none, children: [
                // A short window (resized small, or a laptop split-view) must
                // never overflow the rail — scroll it instead of clipping,
                // below its head.
                Padding(
                  padding: EdgeInsets.only(top: head),
                  child: SingleChildScrollView(
                    child: SizedBox(
                      // Header plus about 80 px per destination (icon,
                      // two-line label room, spacing), or the full window if
                      // taller.
                      height: math.max(
                        MediaQuery.sizeOf(context).height - head,
                        (place == null ? 160.0 : 128.0) + destinations.length * 80,
                      ),
                      child: Builder(
                        builder: (context) => NavigationRail(
                          selectedIndex: _index,
                          labelType: NavigationRailLabelType.all,
                          leading: _RailHeader(user: user, onPicture: place != null),
                          onDestinationSelected: _select,
                          destinations: [
                            for (final d in destinations)
                              NavigationRailDestination(
                                icon: icon(d, d.icon),
                                selectedIcon: icon(d, d.selectedIcon),
                                label: Text(d.label == paymentsLabel ? 'Payments' : d.label),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (place != null)
                  // A little under the screen beside it, so no seam shows.
                  Positioned(left: 0, right: -_RailTop.under, top: 0, height: head, child: _RailTop(place: place, onPage: onPage)),
              ]),
              Padding(
                padding: EdgeInsets.only(top: place == null ? 0 : head + (onPage ? 0 : SceneStrip.overhang)),
                child: const VerticalDivider(width: 1),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => SceneWindow(
                    left: room - box.maxWidth,
                    width: context.screenWidth,
                    // Each section keeps its place and state.
                    child: IndexedStack(
                      index: _index,
                      children: [for (final (i, d) in destinations.indexed) _section(i, d)],
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      );
    }

    final primary = destinations.take(_phonePrimaryCount).toList();
    final more = destinations.skip(_phonePrimaryCount).toList();
    final selected = _index < primary.length ? _index : primary.length;
    return Scaffold(
      body: IndexedStack(
        index: selected,
        children: [
          for (final (i, d) in primary.indexed) _section(i, d),
          _MorePage(user: user, destinations: more, icon: icon),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: _select,
        destinations: [
          for (final d in primary)
            NavigationDestination(icon: icon(d, d.icon), selectedIcon: icon(d, d.selectedIcon), label: d.label),
          // Payments that are due live under More: its icon says so too.
          NavigationDestination(
            icon: Badge(isLabelVisible: toPay > 0, smallSize: 8, backgroundColor: AppColors.warning, child: const Icon(PhosphorIconsBold.list)),
            selectedIcon: const Icon(PhosphorIconsBold.listDashes),
            label: 'More',
          ),
        ],
      ),
    );
  }
}

/// The rail's end of the picture, with the shop's sign on it.
class _RailTop extends StatelessWidget {
  const _RailTop({required this.place, required this.onPage});
  final Place place;

  /// Whether the open screen stands in the place as a whole (see ScenePage).
  final bool onPage;

  /// How far it goes on below the screen beside it.
  static const under = 3.0;

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    return SceneWindow(
      left: 0,
      width: window.width,
      child: LayoutBuilder(builder: (context, box) {
        // Where the screen begins: after the rail and the line beside it.
        final screen = box.maxWidth - under + 1;
        return Stack(fit: StackFit.expand, children: [
          if (onPage)
            Scenery(
              place: place,
              width: window.width,
              // The same quiet sky as behind the words of the screen.
              frame: (_) => SceneSpec.page(window, left: screen, words: window.height * 0.3),
            )
          else
            SceneStrip(place: place, edge: AppColors.surface, words: false),
          if (place == Place.christmas) Positioned(left: 0, right: 0, top: 0, child: FairyLights(hook: screen, busy: true)),
          const Padding(padding: EdgeInsets.only(right: under), child: Center(child: ShopSign())),
        ]);
      }),
    );
  }
}

class _RailHeader extends ConsumerWidget {
  const _RailHeader({required this.user, this.onPicture = false});
  final AppUser user;

  /// The shop's sign stands on the picture above.
  final bool onPicture;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cloud = ref.watch(cloudModeProvider);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.m),
      child: SizedBox(
        width: 88,
        child: Column(children: [
          if (!onPicture) BrandMark(color: AppColors.primary, size: 34),
          const SizedBox(height: Space.xs),
          Text(user.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
              style: text.labelSmall),
          Text(user.role.label, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: text.labelSmall?.copyWith(color: AppColors.muted)),
          const SizedBox(height: Space.xs),
          Tooltip(
            message: cloud ? 'Synced with every device of this store' : 'Demo data on this device only',
            child: Icon(cloud ? PhosphorIconsBold.cloudCheck : PhosphorIconsBold.cloudSlash,
                size: 16, color: cloud ? AppColors.accent : AppColors.muted),
          ),
        ]),
      ),
    );
  }
}

class _MorePage extends ConsumerWidget {
  const _MorePage({required this.user, required this.destinations, required this.icon});
  final AppUser user;
  final List<_Destination> destinations;

  /// The icon of a section, with its count when something needs attention.
  final Widget Function(_Destination d, IconData icon) icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final cloud = ref.watch(cloudModeProvider);
    final shop = ref.watch(storeProvider).valueOrNull?.name ?? 'MedBills';
    return Scaffold(
      appBar: const TopBar(title: Text('More')),
      body: PageBody(child: ListView(
        padding: const EdgeInsets.all(Space.l),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xs, Space.xs, Space.xs, Space.l),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(shop, style: text.titleLarge, maxLines: 2, overflow: TextOverflow.ellipsis),
                  Text('${user.name} · ${user.role.label}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodyMedium?.copyWith(color: AppColors.muted)),
                ]),
              ),
              Icon(cloud ? PhosphorIconsBold.cloudCheck : PhosphorIconsBold.cloudSlash,
                  size: 20, color: cloud ? AppColors.accent : AppColors.muted),
            ]),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              for (final (i, d) in destinations.indexed) ...[
                if (i > 0) const Divider(indent: 56),
                ListTile(
                  minTileHeight: 60,
                  leading: IconTheme.merge(data: IconThemeData(color: AppColors.primary), child: icon(d, d.icon)),
                  title: Text(d.label),
                  trailing: rowArrow,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => d.builder())),
                ),
              ],
            ]),
          ),
        ],
      )),
    );
  }
}
