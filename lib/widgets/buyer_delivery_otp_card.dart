import 'dart:async';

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
  Timer? _expiryTimer;
  String? _otp;
  DateTime? _expiresAt;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadOtp();
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    super.dispose();
  }

  void _expire() {
    if (!mounted) return;
    setState(() {
      _otp = null;
      _expiresAt = null;
      _error = 'د کوډ وخت تېر شوی. نوی OTP وغواړئ.';
    });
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
      final expiry = DateTime.parse(row['expires_at'].toString()).toLocal();
      _expiryTimer?.cancel();
      final remaining = expiry.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        _expire();
        return;
      }
      setState(() {
        _otp = row['otp'].toString();
        _expiresAt = expiry;
        _error = null;
      });
      _expiryTimer = Timer(remaining, _expire);
    } catch (error) {
      if (!mounted) return;
      final message = error is PostgrestException ? error.message : '';
      setState(() {
        _error = switch (message) {
          'OTP is expired or no longer valid; request a new code' =>
            'پخوانی کوډ نور اعتبار نه لري. نوی OTP وغواړئ.',
          'Wait before requesting another OTP' =>
            'د دوو کوډونو ترمنځ لږ تر لږه ۶۰ ثانیې انتظار وکړئ.',
          'OTP regeneration limit reached' =>
            'د نوو کوډونو حد پوره شوی. له ملاتړ سره اړیکه ونیسئ.',
          _ => 'OTP اوس نه ترلاسه کېږي. لږ وروسته بیا هڅه وکړئ.',
        };
        if (regenerate && message != 'Wait before requesting another OTP' &&
            message != 'OTP regeneration limit reached') {
          _expiryTimer?.cancel();
          _otp = null;
          _expiresAt = null;
        }
      });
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
                    letterSpacing: 8, fontWeight: FontWeight.w900)),
            if (!_busy && _error != null) Text(_error!),
            if (_expiresAt != null)
              Text('د اعتبار پای: ${_expiresAt!.toString()}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            if (_otp == null)
              TextButton(
                onPressed: _busy ? null : () => _loadOtp(),
                child: const Text('اوسنی OTP بیا ترلاسه کړه'),
              ),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _loadOtp(regenerate: true),
              icon: const Icon(Icons.refresh),
              label: const Text('نوی OTP وغواړه'),
            ),
          ],
        ),
      ),
    );
  }
}
