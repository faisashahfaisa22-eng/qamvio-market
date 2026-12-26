import 'package:flutter/material.dart';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';
import 'package:image_picker/image_picker.dart';

List<String> searchTerms(Iterable<String> labels) {
  const local = {
    'shoe': ['بوټ', 'کفش'], 'shoes': ['بوټ', 'کفش'],
    'bag': ['بکس', 'کیف'], 'watch': ['ساعت'],
    'mobile phone': ['موبایل'],
    'fruit': ['مېوه', 'میوه'], 'apple': ['مڼه', 'سیب'],
    'clothing': ['کالي', 'لباس'], 'shirt': ['کمیس', 'پیراهن'],
    'book': ['کتاب'], 'bicycle': ['بایسکل'],
    'computer': ['کمپیوټر', 'کامپیوتر'], 'chair': ['څوکۍ', 'چوکی'],
  };
  final terms = <String>{};
  for (final raw in labels) {
    final label = raw.trim().toLowerCase();
    if (label.isEmpty) continue;
    terms.addAll(local[label] ?? const <String>[]);
    terms.add(label);
  }
  return terms.toList();
}

Future<String?> searchByPhoto(BuildContext context) async {
  final photo = await ImagePicker().pickImage(source: ImageSource.gallery,
    maxWidth: 960, maxHeight: 960, requestFullMetadata: false);
  if (photo == null || !context.mounted) return null;
  final model = ImageLabeler(options: ImageLabelerOptions(confidenceThreshold: 0.55));
  late final List<String> terms;
  try {
    final labels = await model.processImage(InputImage.fromFilePath(photo.path));
    labels.sort((a,b) => b.confidence.compareTo(a.confidence));
    terms = searchTerms(labels.take(6).map((label) => label.label));
  } finally {
    await model.close();
  }
  if (!context.mounted) return null;
  return showModalBottomSheet<String>(context: context, showDragHandle: true,
    builder: (sheet) => SafeArea(child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(terms.isEmpty ? 'توکی ونه پېژندل شو. بل انځور غوره کړئ.' : 'د لټون لپاره یوه کلمه وټاکئ'),
        Wrap(spacing: 8, children: [
          for (final term in terms)
            ActionChip(label: Text(term), onPressed: () => Navigator.pop(sheet, term)),
        ]),
      ]),
    )));
}
