import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:nuskha_pms/data/local_pharmacy_repository.dart';
import 'package:nuskha_pms/data/pharmacy_repository.dart';
import 'package:nuskha_pms/domain/models/app_user.dart';
import 'package:nuskha_pms/domain/models/sale_invoice.dart';
import 'package:nuskha_pms/domain/models/sale_return.dart';
import 'package:nuskha_pms/domain/services/checkout_engine.dart';
import 'package:nuskha_pms/domain/services/stock_receipt.dart';

import 'fixtures.dart';

const testOwner = Actor(uid: 'u', name: 'Yash', role: UserRole.owner);
const testUser = AppUser(uid: 'u', name: 'Yash', email: '', storeId: storeId, role: UserRole.owner);

/// A store whose answers can get lost on the way back, as when the internet
/// drops: the work is done, but this device hears of an error.
class LossyRepository extends LocalPharmacyRepository {
  LossyRepository() : super(storeId: storeId, actor: testOwner, seedDemoData: false);

  /// How many of the next answers get lost.
  int lostSales = 0, lostReturns = 0, lostReceipts = 0;

  /// Open while this device can't hear whether a bill is on record.
  Completer<void>? offline;

  Never _lost() => throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');

  @override
  Future<SaleInvoice> checkout(CheckoutRequest request) async {
    final sale = await super.checkout(request);
    if (lostSales-- > 0) _lost();
    lostSales = 0;
    return sale;
  }

  @override
  Future<SaleReturn> returnMedicines({
    required List<ReturnLine> lines,
    required RefundMode refundMode,
    String saleId = '',
    String invoiceNumber = '',
    String customerName = '',
    String reason = '',
    String? id,
  }) async {
    final done = await super.returnMedicines(
        lines: lines,
        refundMode: refundMode,
        saleId: saleId,
        invoiceNumber: invoiceNumber,
        customerName: customerName,
        reason: reason,
        id: id);
    if (lostReturns-- > 0) _lost();
    lostReturns = 0;
    return done;
  }

  @override
  Future<bool> receiveStock(StockReceipt receipt) async {
    final ok = await super.receiveStock(receipt);
    if (lostReceipts-- > 0) _lost();
    lostReceipts = 0;
    return ok;
  }

  @override
  Stream<SaleInvoice?> watchSale(String saleId) async* {
    await offline?.future;
    yield* super.watchSale(saleId);
  }
}
