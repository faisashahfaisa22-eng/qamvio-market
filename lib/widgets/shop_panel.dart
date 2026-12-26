import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ShopPanel extends StatefulWidget {
  const ShopPanel({super.key, required this.shopId});
  final String shopId;
  @override
  State<ShopPanel> createState() => _ShopPanelState();
}

class _ShopPanelState extends State<ShopPanel> {
  late Future<Map<String, dynamic>> info = load();

  Future<Map<String, dynamic>> load() async {
    final db = Supabase.instance.client;
    final shop = await db.from('shops').select('name,district,description,logo_url')
        .eq('id', widget.shopId).eq('status','approved').single();
    try {
      final comments = await db.from('reviews').select('rating,comment,created_at')
          .eq('shop_id', widget.shopId).eq('is_visible', true)
          .order('created_at', ascending: false).limit(50);
      return {...shop, 'reviews': comments};
    } catch (_) {
      return shop;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: info, builder: (context, snap) {
      if (snap.hasError) return TextButton(onPressed: () => setState(() => info = load()),
        child: const Text('د دوکان معلومات بیا راواخله'));
      if (!snap.hasData) return const LinearProgressIndicator();
      final data = snap.data!;
      final reviews = data['reviews'] as List?;
      final logo = data['logo_url']?.toString() ?? '';
      final about = data['description']?.toString().trim() ?? '';
      final rating = reviews == null ? 'نظرونه ونه لوستل شول' : reviews.isEmpty
          ? 'تر اوسه نظر نشته'
          : '★ ${(reviews.fold<num>(0, (sum, r) => sum + (r['rating'] as num)) / reviews.length).toStringAsFixed(1)} / 5  ·  وروستي ${reviews.length} نظرونه';
      return Card(child: ExpansionTile(
        leading: ClipOval(child: SizedBox.square(dimension: 44,
          child: logo.startsWith('https://') ? CachedNetworkImage(imageUrl: logo, fit: BoxFit.cover,
            memCacheWidth: 128, maxWidthDiskCache: 128,
            fadeInDuration: Duration.zero,
            placeholder: (_, __) => const Icon(Icons.storefront),
            errorWidget: (_, __, ___) => const Icon(Icons.storefront))
            : const Icon(Icons.storefront))),
        title: Row(children: [
          Expanded(child: Text(data['name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold))),
          Tooltip(message: 'د بازار له خوا تایید شوی دوکان', child: Icon(
            Icons.verified, size: 20, color: Theme.of(context).colorScheme.primary,
            semanticLabel: 'تایید شوی دوکان',
          )),
        ]),
        subtitle: Text("${data['district']}  ·  تایید شوی دوکان\n$rating"),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (about.isNotEmpty) Text(about),
          if (reviews != null) for (final r in reviews) ...[
            const Divider(),
            Text('★' * (r['rating'] as int), style: TextStyle(color: Theme.of(context).colorScheme.primary)),
            if (r['comment'] != null) Text(r['comment'].toString()),
          ],
        ],
      ));
    },
  );
}

class ReviewDialog extends StatefulWidget {
  const ReviewDialog({super.key, required this.submit});
  final Future<void> Function(int, String) submit;
  @override
  State<ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<ReviewDialog> {
  int score = 0;
  String comment = '';
  bool busy = false;
  String? error;
  Future<void> send() async {
    if (busy || score == 0) return;
    setState(() { busy = true; error = null; });
    try {
      await widget.submit(score, comment.trim());
      if (mounted) Navigator.pop(context, true);
    } on PostgrestException catch (e) {
      if (!mounted) return;
      if (e.code == '23505') {
        Navigator.pop(context, false);
      } else {
        setState(() => error = 'نظر ثبت نه شو. فرمایش وګوره او بیا هڅه وکړه.');
      }
    } catch (_) {
      if (mounted) setState(() => error = 'اړیکه وګوره او بیا هڅه وکړه.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      scrollable: true,
      title: const Text('دوکان ته ستوري ورکړه'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Wrap(children: [for (int i = 1; i <= 5; i++)
          IconButton(tooltip: '$i / 5', icon: Icon(i <= score ? Icons.star : Icons.star_border),
            color: Theme.of(context).colorScheme.primary,
            onPressed: busy ? null : () => setState(() => score = i))]),
        const Text('نظر دې نورو ته ښکاري. شخصي معلومات مه لیکه.'),
        TextField(maxLength: 500, maxLines: 3, enabled: !busy,
          decoration: const InputDecoration(labelText: 'نظر (اختیاري)'),
          onChanged: (v) => comment = v),
        if (error != null) Text(error!),
      ]),
      actions: [
        TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: const Text('بېرته')),
        FilledButton(onPressed: score == 0 || busy ? null : send, child: const Text('نظر ثبت کړه')),
      ],
    ),
  );
}
