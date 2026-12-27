import 'package:flutter/material.dart';

class PhotoViewer extends StatefulWidget {
  const PhotoViewer({super.key, required this.urls, required this.initial,
    required this.name, this.imageBuilder});
  final List<String> urls;
  final int initial;
  final String name;
  final Widget Function(String)? imageBuilder;
  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> {
  final zoom = TransformationController();
  late int index = widget.initial;

  @override
  void dispose() {
    zoom.dispose();
    super.dispose();
  }

  void change(int delta) {
    zoom.value = Matrix4.identity();
    setState(() => index += delta);
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.urls[index];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black, foregroundColor: Colors.white,
        leading: const CloseButton(),
        title: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [IconButton(tooltip: 'اصلي اندازه', icon: const Icon(Icons.fit_screen),
          onPressed: () => zoom.value = Matrix4.identity())],
      ),
      body: SafeArea(child: Column(children: [
        Expanded(child: LayoutBuilder(builder: (context, size) =>
          GestureDetector(
            onDoubleTapDown: (tap) {
              if (zoom.value.getMaxScaleOnAxis() > 1.01) {
                zoom.value = Matrix4.identity();
              } else {
                final point = tap.localPosition;
                zoom.value = Matrix4.diagonal3Values(2.5, 2.5, 1)
                  ..setTranslationRaw(-1.5 * point.dx, -1.5 * point.dy, 0);
              }
            },
            onDoubleTap: () {},
            child: InteractiveViewer(
              transformationController: zoom, maxScale: 5,
              child: SizedBox(width: size.maxWidth, height: size.maxHeight,
                child: widget.imageBuilder?.call(url) ?? Image.network(url,
                  fit: BoxFit.contain, cacheWidth: 1440, semanticLabel: widget.name,
                  errorBuilder: (_, __, ___) => const Center(
                    child: Text('عکس خلاص نه شو', style: TextStyle(color: Colors.white))))),
            ),
          ))),
        const Text('د غټولو لپاره دوه ځله ټچ وکړه', style: TextStyle(color: Colors.white70)),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(tooltip: 'مخکینی عکس', color: Colors.white, disabledColor: Colors.white30,
            onPressed: index > 0 ? () => change(-1) : null, icon: const Icon(Icons.arrow_back)),
          Text('${index + 1} / ${widget.urls.length}', textDirection: TextDirection.ltr,
            style: const TextStyle(color: Colors.white)),
          IconButton(tooltip: 'بل عکس', color: Colors.white, disabledColor: Colors.white30,
            onPressed: index + 1 < widget.urls.length ? () => change(1) : null,
            icon: const Icon(Icons.arrow_forward)),
        ]),
      ])),
    );
  }
}
