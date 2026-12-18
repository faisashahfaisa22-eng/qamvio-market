import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Customer-only OTP display. Ownership and delivery state are enforced by RPC.
class BuyerDeliveryOtpCard extends StatefulWidget {
  const BuyerDeliveryOtpCard({
    super.key,
    required this.deliveryId,
    required this.deliveryStatus,
  });

  final String deliveryId;
  final String deliveryStatus;

  @override
  State<BuyerDeliveryOtpCard> createState() => _BuyerDeliveryOtpCardState();
}

class _BuyerDeliveryOtpCardState extends State<BuyerDeliveryOtpCard> {
  final _db = Supabase.instance.client;
  String? _otp;
  DateTime? _expiresAt;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadOtp();
  }

  Future<void> _loadOtp({bool regenerate = false}) async {
    if (_busy || widget.deliveryStatus != 'picked_up') return;
    setState(() { _busy = true; _error = null; });
    try {
      final response = await _db.rpc(
        regenerate ? 'qm_buyer_regenerate_delivery_otp' : 'qm_buyer_get_delivery_otp',
        params: {'p_delivery_id': widget.deliveryId},
      );
      final row = response is List && response.isNotEmpty ? response.first : response;
      if (row is! Map || row['otp'] == null) {
        throw StateError('OTP response was empty');
      }
      if (!mounted) return;
      setState(() {
        _otp = row['otp'].toString();
        _expiresAt = DateTime.tryParse(row['expires_at']?.toString() ?? '')?.toLocal();
      });
    } catch (_) {
      if (mounted) setState(() =>
          _error = 'OTP اوس نه ترلاسه کېږي. لږ وروسته بیا هڅه وکړئ.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.deliveryStatus != 'picked_up') return const SizedBox.shrink();
    return Card(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('د فرمایش د سپارلو پټ کوډ (OTP)',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text('دا کوډ ډرایور ته یوازې هغه وخت ورکړئ چې فرمایش مو ترلاسه کړ.'),
            const SizedBox(height: 12),
            if (_busy)
              const Center(child: CircularProgressIndicator())
            else if (_otp != null)
              SelectableText(_otp!, textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    letterSpacing: 8, fontWeight: FontWeight.w900))
            else
              Text(_error ?? 'د OTP ترلاسه کولو لپاره تڼۍ کېکاږئ.'),
            if (_expiresAt != null)
              Text('د اعتبار پای: ${_expiresAt!.toString()}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _loadOtp(regenerate: _otp != null),
              icon: const Icon(Icons.refresh),
              label: Text(_otp == null ? 'OTP ترلاسه کړه' : 'نوی OTP وغواړه'),
            ),
          ],
        ),
      ),
    );
  }
}
