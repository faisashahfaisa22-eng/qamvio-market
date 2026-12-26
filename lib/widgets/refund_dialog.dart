part of '../main.dart';

int refundableAmount(int subtotal, List<Product> requests) {
  var remaining = subtotal;
  for (final row in requests) {
    if (row['status'] == 'rejected') continue;
    final value = row['amount'];
    if (value is! int || value <= 0) return 0;
    remaining -= value;
  }
  return remaining > 0 ? remaining : 0;
}

class _RefundDialog extends StatefulWidget {
  const _RefundDialog(this.order);
  final Product order;
  @override
  State<_RefundDialog> createState() => _RefundDialogState();
}

class _RefundDialogState extends State<_RefundDialog> {
  final amount = TextEditingController();
  final reason = TextEditingController();
  bool sending = false;
  String? error;
  late final Future<List<Product>> requests = load();

  Future<List<Product>> load() async {
    final rows = await supabase.from('refunds').select('amount,status')
        .eq('order_id', widget.order['id'].toString())
        .order('requested_at', ascending: false).limit(100);
    return rows;
  }

  @override
  void dispose() {
    amount.dispose();
    reason.dispose();
    super.dispose();
  }

  Future<void> send(int maximum) async {
    if (sending) return;
    final value = int.tryParse(amount.text.trim(), radix: 10);
    final note = reason.text.trim();
    if (value == null || value < 1 || value > maximum || note.isEmpty) {
      setState(() => error = 'سم مبلغ او د شکایت دلیل ولیکئ.');
      return;
    }
    setState(() { sending = true; error = null; });
    try {
      await supabase.rpc('qm_buyer_request_refund', params: {
        'p_order_id': widget.order['id'], 'p_amount': value, 'p_reason': note,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      // A lost response may follow a successful write. Re-read before retrying.
      if (mounted) Navigator.pop(context, false);
    }
  }

  String label(dynamic status) => switch (status) {
    'approved' => 'منل شوې', 'rejected' => 'رد شوې',
    'processed' => 'پروسس شوې', _ => 'تر ارزونې لاندې',
  };

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !sending,
    child: AlertDialog(
      scrollable: true,
      title: const Text('شکایت او د پیسو بېرته غوښتنه'),
      content: FutureBuilder<List<Product>>(future: requests, builder: (_, state) {
        if (state.hasError) return const Text('غوښتنې ونه لوستل شوې. بیا هڅه وکړئ.');
        if (!state.hasData) return const LinearProgressIndicator();
        final rows = state.data!;
        final max = rows.length >= 100 || widget.order['payment_status'] != 'paid'
            ? 0 : refundableAmount(widget.order['subtotal'] as int? ?? 0, rows);
        return Column(mainAxisSize: MainAxisSize.min, children: [
          for (final r in rows) Text('${r['amount']} AFN • ${label(r['status'])}'),
          if (max > 0) ...[
            Text('تر $max افغانیو پورې. د رسولو فیس پکې نشته. غوښتنه به اداره ارزوي.'),
            TextField(controller: amount, enabled: !sending,
              keyboardType: TextInputType.number, maxLength: 15,
              decoration: const InputDecoration(labelText: 'مبلغ (AFN)')),
            TextField(controller: reason, enabled: !sending,
              maxLength: 500, maxLines: 3,
              decoration: const InputDecoration(labelText: 'د توکي ستونزه یا د ستنولو دلیل')),
            if (error != null) Text(error!),
            FilledButton(onPressed: sending ? null : () => send(max),
              child: Text(sending ? 'لېږل کېږي...' : 'غوښتنه ولېږئ')),
          ] else const Text('نوې غوښتنه اوس ممکنه نه ده.'),
        ]);
      }),
      actions: [TextButton(onPressed: sending ? null : () => Navigator.pop(context),
        child: const Text('بندول'))],
    ),
  );
}
