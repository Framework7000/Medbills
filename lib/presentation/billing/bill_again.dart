import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../domain/models/sale_invoice.dart';
import '../../domain/services/billing_calculator.dart';
import '../../domain/services/known_customer.dart';
import '../../domain/services/sell_again.dart';
import '../../state/providers.dart';
import '../home_shell.dart' show homeTabProvider;
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';

/// Starts a new bill with the medicines of [sale], from today's stock at
/// today's price. A bill already on the counter goes on hold first.
void billAgain(BuildContext context, WidgetRef ref, SaleInvoice sale) {
  final plan = _plan(context, ref, sale);
  if (plan == null) return;
  final cart = ref.read(cartProvider.notifier);
  if (cart.saving) {
    showMessage(context, 'A bill is being saved. Try again in a moment.');
    return;
  }
  final waiting = cart.hasAnything;
  if (waiting) ref.read(heldBillsProvider.notifier).hold(cart.takeOff());
  cart
    ..clear()
    ..setCustomer(name: sale.customerName == SaleInvoice.walkIn ? '' : sale.customerName, phone: sale.customerPhone);
  _add(ref, plan);
  ref.read(homeTabProvider.notifier).state = 0;
  _say(context, plan, first: waiting ? 'The bill you were making is on hold.' : null);
  Navigator.of(context).popUntil((route) => route.isFirst);
}

SellAgain? _plan(BuildContext context, WidgetRef ref, SaleInvoice sale) {
  final index = ref.read(stockIndexProvider).valueOrNull;
  if (index == null) {
    showMessage(context, 'The stock is still loading. Try again in a moment.');
    return null;
  }
  final plan = SellAgain.plan(sale, index);
  if (plan.items.isEmpty) {
    showMessage(context, plan.notes.isEmpty ? 'Everything on that bill was returned.' : plan.notes.join('\n'), error: true);
    return null;
  }
  return plan;
}

void _add(WidgetRef ref, SellAgain plan) {
  final cart = ref.read(cartProvider.notifier);
  for (final item in plan.items) {
    try {
      cart.addMedicine(item.stock.medicine, item.stock.batches, item.units);
    } catch (_) {
      // Less is free than when it was planned (it is on this bill already).
    }
  }
}

void _say(BuildContext context, SellAgain plan, {String? first}) {
  final lines = [?first, ...plan.notes];
  if (lines.isNotEmpty) showMessage(context, lines.join('\n'), error: plan.notes.isNotEmpty);
}

/// Under the mobile number: a customer billed before. Their name is filled
/// in if none was typed, and the last bill's medicines are one tap away.
class KnownCustomerHint extends ConsumerStatefulWidget {
  const KnownCustomerHint({super.key, required this.mobile});
  final String mobile;

  @override
  ConsumerState<KnownCustomerHint> createState() => _KnownCustomerHintState();
}

class _KnownCustomerHintState extends ConsumerState<KnownCustomerHint> {
  /// The number whose name was filled in. Once only: a name that was rubbed
  /// out must not come back while another is being typed.
  String? _filled;

  @override
  Widget build(BuildContext context) {
    final number = KnownCustomer.mobileOf(widget.mobile);
    final known = number == null ? null : ref.watch(knownCustomerProvider(number));
    if (number == null) _filled = null;
    if (known != null && _filled != number) {
      _filled = number;
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _fillName(number!, known) : null);
    }
    return Reveal(show: known != null, child: known == null ? const SizedBox() : _hint(context, known));
  }

  void _fillName(String number, KnownCustomer known) {
    final cart = ref.read(cartProvider);
    // Only while that number is still there, and never over a typed name.
    if (known.name.isEmpty || cart.customerName.trim().isNotEmpty || KnownCustomer.mobileOf(cart.customerPhone) != number) {
      return;
    }
    ref.read(cartProvider.notifier).setCustomer(name: known.name);
  }

  Widget _hint(BuildContext context, KnownCustomer known) {
    final text = Theme.of(context).textTheme;
    final last = known.lastBill;
    final sameYear = last.createdAt.year == DateTime.now().year;
    return Padding(
      padding: const EdgeInsets.only(top: Space.xs, left: Space.m),
      child: Row(children: [
        Expanded(
          child: Text(
            facts([
              'Last bill ${DateFormat(sameYear ? 'd MMM' : 'd MMM yyyy').format(last.createdAt)}',
              formatRupees(last.payablePaise),
            ]),
            key: const ValueKey('known-customer'),
            style: text.bodySmall?.copyWith(color: AppColors.muted),
          ),
        ),
        TextButton(
          key: const ValueKey('same-again'),
          onPressed: () {
            final plan = _plan(context, ref, last);
            if (plan == null) return;
            _add(ref, plan);
            _say(context, plan);
          },
          child: const Text('Add same medicines'),
        ),
      ]),
    );
  }
}
