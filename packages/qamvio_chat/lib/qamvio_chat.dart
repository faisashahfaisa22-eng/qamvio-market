import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef _Row = Map<String, dynamic>;

Future<dynamic> _call(String op, [_Row args = const {}]) async =>
    await Supabase.instance.client.rpc('qm_product_chat', params: {'op': op, ...args});

void _error(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('چټ ته لاسرسی ونه شو. بیا هڅه وکړئ.')));
}

class ContactSeller extends StatefulWidget {
  const ContactSeller({super.key, required this.product});
  final String product;
  @override
  State<ContactSeller> createState() => _ContactSellerState();
}

class _ContactSellerState extends State<ContactSeller> {
  bool busy = false;
  Future<void> open() async {
    setState(() => busy = true);
    try {
      final room = await _call('open', {'target': widget.product}) as String;
      if (mounted) {
        await Navigator.push(context, MaterialPageRoute<void>(
          builder: (_) => _Chat(room: room)));
      }
    } catch (_) {
      if (mounted) _error(context);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: busy ? null : open, icon: const Icon(Icons.chat_outlined),
    label: const Text('له دوکاندار سره خبرې'));
}

// Poll only on the visible route while the app is in the foreground.
abstract class _Refresh<T extends StatefulWidget> extends State<T> {
  late final Timer timer;
  bool loading = false;
  bool failed = false;
  int get seconds;
  Future<void> fetch();
  bool get visible => mounted && ModalRoute.of(context)?.isCurrent == true &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => refresh());
    timer = Timer.periodic(Duration(seconds: seconds), (_) => refresh());
  }

  Future<void> refresh() async {
    if (!visible || loading) return;
    loading = true;
    try {
      await fetch();
      failed = false;
    } catch (_) {
      failed = true;
    } finally {
      loading = false;
      if (mounted) setState(() {});
    }
  }

  Widget get waiting => Center(child: failed
      ? TextButton(onPressed: refresh, child: const Text('چټ پرانیستل نه شو، بیا هڅه وکړئ'))
      : const CircularProgressIndicator());

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }
}

class ChatInboxButton extends StatefulWidget {
  const ChatInboxButton({super.key, this.seller = false});
  final bool seller;
  @override
  State<ChatInboxButton> createState() => _ButtonState();
}

class _ButtonState extends _Refresh<ChatInboxButton> {
  bool unread = false;
  @override
  int get seconds => 30;
  @override
  Future<void> fetch() async {
    unread = await _call('badge', {'as_seller': widget.seller}) == true;
  }
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'پیغامونه',
    icon: Badge(isLabelVisible: unread, child: const Icon(Icons.forum_outlined)),
    onPressed: () async {
      await Navigator.push(context, MaterialPageRoute<void>(
        builder: (_) => _Inbox(seller: widget.seller)));
      await refresh();
    });
}

class _Inbox extends StatefulWidget {
  const _Inbox({required this.seller});
  final bool seller;
  @override
  State<_Inbox> createState() => _InboxState();
}

class _InboxState extends _Refresh<_Inbox> {
  List<_Row>? rows;
  @override
  int get seconds => 10;
  @override
  Future<void> fetch() async {
    rows = (await _call('inbox', {'as_seller': widget.seller}) as List).cast<_Row>();
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('پیغامونه')),
    body: rows == null || failed ? waiting : rows!.isEmpty
      ? const Center(child: Text('تر اوسه پیغام نشته'))
      : RefreshIndicator(onRefresh: refresh, child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: rows!.length, itemBuilder: (_, i) {
            final row = rows![i];
            return ListTile(
              leading: Badge(isLabelVisible: row['unread'] == true,
                child: const Icon(Icons.chat_outlined)),
              title: Text("${row['peer']} · ${row['name']}"),
              subtitle: Text(row['preview'] == '' ? '📷 انځور' : row['preview'],
                maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () async {
                await Navigator.push(context, MaterialPageRoute<void>(
                  builder: (_) => _Chat(room: row['id'])));
                await refresh();
              });
          })));
}

class _Chat extends StatefulWidget {
  const _Chat({required this.room});
  final String room;
  @override
  State<_Chat> createState() => _ChatState();
}

class _ChatState extends _Refresh<_Chat> {
  final draft = TextEditingController();
  final scroll = ScrollController();
  _Row? info;
  final messages = <int, _Row>{};
  bool more = true;
  bool sending = false;
  int? displayed;
  @override
  int get seconds => 5;

  @override
  Future<void> fetch() => load(false);

  Future<void> load(bool older) async {
    final data = await _call(older ? 'older' : 'read', {
      'target': widget.room,
      'cursor_id': older ? messages.keys.reduce((a,b) => a < b ? a : b) : displayed,
    }) as _Row;
    if (!visible) return;
    final page = (data['messages'] as List).cast<_Row>();
    if (older || messages.isEmpty) more = page.length == 50;
    info = data;
    for (final m in page) {
      messages[m['id'] as int] = m;
    }
    if (!older && page.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (visible && scroll.hasClients && scroll.offset < 40) {
          displayed = page.first['id'] as int;
        }
      });
    }
  }

  Future<void> previous() async {
    if (loading) return;
    loading = true;
    try {
      await load(true);
    } catch (_) {
      if (mounted) _error(context);
    } finally {
      loading = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> send(bool photo) async {
    final body = draft.text.trim();
    if (sending || (!photo && body.isEmpty)) return;
    setState(() => sending = true);
    try {
      String? path;
      if (photo) {
        final file = await ImagePicker().pickImage(source: ImageSource.gallery,
            maxWidth: 1600, maxHeight: 1600, imageQuality: 82);
        if (!mounted || file == null) return;
        final ext = file.name.split('.').last.toLowerCase();
        if (!['jpeg','jpg','png','webp'].contains(ext) || await file.length() > 4194304) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('JPG، PNG یا WebP انځور غوره کړئ، تر ۴ MB پورې')));
          }
          return;
        }
        final client = Supabase.instance.client;
        path = '${widget.room}/${client.auth.currentUser!.id}/${DateTime.now().microsecondsSinceEpoch}.$ext';
        await client.storage.from('chat-pictures').uploadBinary(path, await file.readAsBytes(),
          fileOptions: FileOptions(contentType: 'image/${ext == "jpg" ? "jpeg" : ext}'));
      }
      await _call('send', {'target': widget.room, 'msg': body, 'picture': path});
      if (!mounted) return;
      draft.clear();
      if (scroll.hasClients) scroll.jumpTo(0);
      await refresh();
    } catch (_) {
      if (mounted) _error(context);
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = info;
    final ids = messages.keys.toList()..sort((a,b) => b.compareTo(a));
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(data?['peer'] ?? 'پیغامونه'),
        actions: [if (!failed && data?['online'] == true) const Padding(
          padding: EdgeInsets.all(12), child: Text('آنلاین'))]),
      body: data == null || failed ? waiting : SafeArea(child: Column(children: [
        ListTile(
          leading: data['image'] == null ? null : Image.network(data['image'],
            width: 52, height: 52, fit: BoxFit.cover,
            errorBuilder: (_, e, s) => const Icon(Icons.shopping_bag_outlined)),
          title: Text(data['name'], maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text("${data['price']} AFN")),
        const Divider(height: 1),
        Expanded(child: ListView.builder(
          controller: scroll, reverse: true, padding: const EdgeInsets.all(12),
          itemCount: ids.length + (more && ids.isNotEmpty ? 1 : 0),
          itemBuilder: (_, index) {
            if (index == ids.length) {
              return TextButton(onPressed: previous, child: const Text('پخواني پیغامونه'));
            }
            final m = messages[ids[index]]!;
            final mine = m['mine'] == true;
            final time = TimeOfDay.fromDateTime(DateTime.parse(m['sent_at']).toLocal());
            return Align(key: ValueKey(ids[index]),
              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .77),
                padding: const EdgeInsets.all(12), margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(16),
                  color: mine ? colors.primaryContainer : colors.surfaceContainerHighest),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (m['photo'] != null) _Photo(key: ValueKey(m['photo']), path: m['photo']),
                    if (m['body'] != '') Text(m['body']),
                    Text('${time.format(context)} ${mine ? (m["seen"] ? "✓✓ لیدل شوی" : "✓") : ""}',
                      style: Theme.of(context).textTheme.labelSmall),
                  ])));
          })),
        Row(children: [
          IconButton(onPressed: sending ? null : () => send(true),
            tooltip: 'انځور لېږل', icon: const Icon(Icons.photo_outlined)),
          Expanded(child: TextField(controller: draft, enabled: !sending,
            minLines: 1, maxLines: 4, maxLength: 2000,
            decoration: const InputDecoration(hintText: 'پیغام ولیکئ', counterText: ''))),
          IconButton(onPressed: sending ? null : () => send(false),
            tooltip: 'لېږل', icon: const Icon(Icons.send)),
        ]),
      ])));
  }
}

class _Photo extends StatefulWidget {
  const _Photo({super.key, required this.path});
  final String path;
  @override
  State<_Photo> createState() => _PhotoState();
}

class _PhotoState extends State<_Photo> {
  Future<Uint8List> download() => Supabase.instance.client.storage
      .from('chat-pictures').download(widget.path);
  late Future<Uint8List> bytes = download();
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: bytes, builder: (_, snapshot) {
      if (snapshot.hasError) {
        return IconButton(onPressed: () => setState(() => bytes = download()),
          icon: const Icon(Icons.refresh));
      }
      if (!snapshot.hasData) return const LinearProgressIndicator();
      return GestureDetector(
        onTap: () => showDialog<void>(context: context, builder: (_) => Dialog(
          child: InteractiveViewer(child: Image.memory(snapshot.data!)))),
        child: Image.memory(snapshot.data!, height: 176, cacheWidth: 540,
          errorBuilder: (_, e, s) => const Icon(Icons.broken_image)));
    });
}
