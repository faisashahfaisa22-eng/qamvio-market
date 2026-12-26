part of '../main.dart';

class _Rewards extends StatefulWidget {
  const _Rewards();
  @override
  State<_Rewards> createState() => _RewardsState();
}

class _RewardsState extends State<_Rewards> {
  final code = TextEditingController();
  late Future<Product> data = read();
  bool pending = false;

  Future<Product> read([String? input]) async {
    final response = await supabase.rpc('qm_buyer_rewards', params: {'p_code': input});
    return Map<String, dynamic>.from(response as Map);
  }

  Future<void> apply() async {
    if (pending || code.text.trim().isEmpty) return;
    setState(() => pending = true);
    try {
      final next = await read(code.text.trim());
      if (mounted) setState(() => data = Future.value(next));
    } catch (_) {
      if (!mounted) return;
      setState(() => data = read());
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('د بلنې کوډ ونه تایید شو. حالت وګورئ.')));
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('امتیازونه او بلنې')),
    body: FutureBuilder<Product>(future: data, builder: (_, state) {
      if (state.hasError) return Center(child: TextButton(
        onPressed: () => setState(() => data = read()), child: const Text('بیا هڅه وکړئ')));
      if (!state.hasData) return const Center(child: CircularProgressIndicator());
      final r = state.data!;
      final points = (r['orders'] as int) + (r['referrals'] as int);
      return ListView(padding: const EdgeInsets.all(20), children: [
        Text('$points امتیازونه', style: Theme.of(context).textTheme.headlineMedium),
        Text('سپارل شوي فرمایشونه  ${r['orders']} • بریالۍ بلنې  ${r['referrals']}'),
        const SizedBox(height: 12),
        const Text('هر ورکړل شوی او سپارل شوی فرمایش یو امتیاز لري. د بلل شوي کس د لومړي بریالي پېر لپاره یو امتیاز ترلاسه کوئ. بېرته ورکړې نه شمېرل کېږي. امتیازونه نغدي ارزښت نه لري.'),
        const Divider(height: 32),
        const Text('ستاسې د بلنې کوډ'),
        SelectableText(r['code'].toString(), textDirection: TextDirection.ltr),
        OutlinedButton.icon(icon: const Icon(Icons.copy), label: const Text('کوډ کاپي کړئ'),
          onPressed: () => Clipboard.setData(ClipboardData(text: r['code'].toString()))),
        if (r['eligible'] == true) ...[
          TextField(controller: code, maxLength: 36, enabled: !pending,
            decoration: const InputDecoration(labelText: 'د ملګري کوډ', helperText: 'یوازې یو ځل، تر لومړي فرمایش مخکې')),
          FilledButton(onPressed: pending ? null : apply, child: const Text('بلنه ومنئ')),
        ],
      ]);
    }),
  );
}
