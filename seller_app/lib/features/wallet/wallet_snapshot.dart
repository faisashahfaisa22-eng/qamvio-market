/// Immutable wallet summary derived from the current wallet and ledger rows.
class WalletSnapshot {
  const WalletSnapshot({
    required this.balance,
    required this.reserved,
    required this.available,
    required this.payouts,
    required this.transactions,
  });

  factory WalletSnapshot.fromRows({
    required Map<String, dynamic>? balanceRow,
    required List<Map<String, dynamic>> payouts,
    required List<Map<String, dynamic>> transactions,
  }) {
    final balance = (balanceRow?['balance'] as num?)?.toInt() ?? 0;
    final reserved = payouts
        .where((payout) => payout['status'] == 'requested')
        .fold<int>(
          0,
          (sum, payout) => sum + ((payout['amount'] as num?)?.toInt() ?? 0),
        );

    return WalletSnapshot(
      balance: balance,
      reserved: reserved,
      available: balance - reserved,
      payouts: payouts,
      transactions: transactions,
    );
  }

  final int balance;
  final int reserved;
  final int available;
  final List<Map<String, dynamic>> payouts;
  final List<Map<String, dynamic>> transactions;
}

class LedgerSummary {
  const LedgerSummary(this.incoming, this.outgoing, this.count);

  factory LedgerSummary.fromRows(Iterable<Map<String, dynamic>> rows) {
    num incoming = 0, outgoing = 0;
    int count = 0;
    for (final row in rows) {
      final amount = row['amount'];
      if (amount is! num || !amount.isFinite) continue;
      if (amount < 0) {
        outgoing -= amount;
      } else {
        incoming += amount;
      }
      count++;
    }
    return LedgerSummary(incoming, outgoing, count);
  }

  final num incoming;
  final num outgoing;
  final int count;
  num get net => incoming - outgoing;
}
