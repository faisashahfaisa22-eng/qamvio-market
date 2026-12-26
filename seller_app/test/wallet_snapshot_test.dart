import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_seller/features/wallet/wallet_snapshot.dart';

void main() {
  test('ledger separates credits, debits and missing amounts', () {
    final totals = LedgerSummary.fromRows([
      {'amount': 250.5}, {'amount': -300}, {'amount': null}, {'amount': 0},
    ]);
    expect(totals.incoming, 250.5);
    expect(totals.outgoing, 300);
    expect(totals.net, -49.5);
    expect(totals.count, 3);
    expect(LedgerSummary.fromRows([]).net, 0);
  });
  group('WalletSnapshot.fromRows', () {
    test('reserves only requested payouts and calculates available balance', () {
      final snapshot = WalletSnapshot.fromRows(
        balanceRow: {'balance': 1000},
        payouts: [
          {'status': 'requested', 'amount': 200},
          {'status': 'requested', 'amount': 150},
          {'status': 'paid', 'amount': 300},
          {'status': 'rejected', 'amount': 100},
        ],
        transactions: [
          {'type': 'sale', 'amount': 500},
        ],
      );

      expect(snapshot.balance, 1000);
      expect(snapshot.reserved, 350);
      expect(snapshot.available, 650);
      expect(snapshot.payouts, hasLength(4));
      expect(snapshot.transactions, hasLength(1));
    });

    test('returns a zero snapshot for an empty wallet', () {
      final snapshot = WalletSnapshot.fromRows(
        balanceRow: null,
        payouts: const [],
        transactions: const [],
      );

      expect(snapshot.balance, 0);
      expect(snapshot.reserved, 0);
      expect(snapshot.available, 0);
      expect(snapshot.payouts, isEmpty);
      expect(snapshot.transactions, isEmpty);
    });

    test('defaults a missing balance to zero', () {
      final snapshot = WalletSnapshot.fromRows(
        balanceRow: null,
        payouts: [
          {'status': 'requested', 'amount': 75},
        ],
        transactions: const [],
      );

      expect(snapshot.balance, 0);
      expect(snapshot.reserved, 75);
      expect(snapshot.available, -75);
    });

    test('treats missing payout amounts as zero', () {
      final snapshot = WalletSnapshot.fromRows(
        balanceRow: {'balance': 500},
        payouts: [
          {'status': 'requested'},
          {'status': 'paid', 'amount': 90},
        ],
        transactions: const [],
      );

      expect(snapshot.reserved, 0);
      expect(snapshot.available, 500);
    });

    test('does not reserve completed or rejected payouts', () {
      final snapshot = WalletSnapshot.fromRows(
        balanceRow: {'balance': 900},
        payouts: [
          {'status': 'paid', 'amount': 400},
          {'status': 'rejected', 'amount': 300},
        ],
        transactions: const [],
      );

      expect(snapshot.balance, 900);
      expect(snapshot.reserved, 0);
      expect(snapshot.available, 900);
    });

    test('converts numeric amounts to whole AFN values', () {
      final snapshot = WalletSnapshot.fromRows(
        balanceRow: {'balance': 1250.9},
        payouts: [
          {'status': 'requested', 'amount': 250.8},
        ],
        transactions: const [],
      );

      expect(snapshot.balance, 1250);
      expect(snapshot.reserved, 250);
      expect(snapshot.available, 1000);
    });
  });
}
