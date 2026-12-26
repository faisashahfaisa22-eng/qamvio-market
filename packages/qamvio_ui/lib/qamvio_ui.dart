export 'qamvio_about.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_update.dart';

enum InkPalette {
  jade('زمردي', Color(0xff006850), Color(0xff003f38), Color(0xff86f6cf)),
  ocean('آبي', Color(0xff2053a6), Color(0xff102a57), Color(0xffa4ddff)),
  plum('ارغواني', Color(0xff733c93), Color(0xff381949), Color(0xffffc4ef));

  const InkPalette(this.label, this.seed, this.deep, this.light);
  final String label;
  final Color seed, deep, light;
}

ThemeData marketTheme(InkPalette palette, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: palette.seed, brightness: brightness)
      .copyWith(primary: dark ? palette.light : palette.seed,
        onPrimary: dark ? palette.deep : Colors.white,
        surface: dark ? const Color(0xff192326) : Colors.white);
  final bg = dark ? const Color(0xff0e1619) : const Color(0xfff4f6f8);
  final border = BorderSide(color: scheme.outlineVariant.withValues(alpha: .58));
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(15));
  final field = OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: border);
  return base.copyWith(
    scaffoldBackgroundColor: bg,
    textTheme: base.textTheme.copyWith(
      titleLarge: base.textTheme.titleLarge!.copyWith(fontSize: 20, fontWeight: FontWeight.w800),
      titleMedium: base.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700),
      bodyMedium: base.textTheme.bodyMedium!.copyWith(height: 1.55),
    ),
    appBarTheme: AppBarThemeData(
      centerTitle: false, backgroundColor: bg, foregroundColor: scheme.onSurface,
      elevation: 0, scrolledUnderElevation: 1, surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(color: scheme.onSurface, fontSize: 19, fontWeight: FontWeight.w800),
    ),
    cardTheme: CardThemeData(
      margin: const EdgeInsets.symmetric(vertical: 6),
      elevation: 0, color: scheme.surface, surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(21), side: border),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true, fillColor: scheme.surface, prefixIconColor: scheme.primary,
      border: field, enabledBorder: field,
      focusedBorder: field.copyWith(borderSide: BorderSide(color: scheme.primary, width: 2)),
      contentPadding: const EdgeInsets.symmetric(vertical: 17, horizontal: 16),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      minimumSize: const Size(48, 48), shape: shape,
      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
    )),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      minimumSize: const Size(48, 48), shape: shape)),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: scheme.surface, selectedColor: scheme.primaryContainer,
      shape: const StadiumBorder(), side: border),
    navigationBarTheme: NavigationBarThemeData(
      height: 72, elevation: 0, backgroundColor: scheme.surface,
      indicatorColor: scheme.primaryContainer,
      labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
      labelTextStyle: WidgetStatePropertyAll(TextStyle(fontWeight: FontWeight.w700,
          fontSize: 11, color: scheme.onSurface)),
    ),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: shape),
    dividerTheme: DividerThemeData(color: border.color, thickness: 1),
  );
}

class MarketFrame extends StatefulWidget {
  const MarketFrame({super.key, required this.title, required this.home, this.scaffoldMessengerKey, this.updateAppId});
  final String title;
  final Widget home;
  final GlobalKey<ScaffoldMessengerState>? scaffoldMessengerKey;
  final String? updateAppId;
  @override
  State<MarketFrame> createState() => _MarketFrameState();
}

class _MarketFrameState extends State<MarketFrame> {
  ThemeMode mode = ThemeMode.system;
  InkPalette palette = InkPalette.jade;
  bool changed = false;

  @override
  void initState() {
    super.initState();
    restore();
  }

  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || changed) return;
      setState(() {
        mode = ThemeMode.values.firstWhere((m) => m.name == prefs.getString('appearance.mode'),
            orElse: () => ThemeMode.system);
        palette = InkPalette.values.firstWhere((c) => c.name == prefs.getString('appearance.palette'),
            orElse: () => InkPalette.jade);
      });
    } catch (_) {
      // Appearance preferences must never interrupt sign-in.
    }
  }

  Future<void> update(ThemeMode next, InkPalette color) async {
    setState(() { changed = true; mode = next; palette = color; });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('appearance.mode', mode.name);
      await prefs.setString('appearance.palette', palette.name);
    } catch (_) {
      // Keep this session's selection if local storage is unavailable.
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: widget.title, debugShowCheckedModeBanner: false,
    scaffoldMessengerKey: widget.scaffoldMessengerKey,
    theme: marketTheme(palette, Brightness.light),
    darkTheme: marketTheme(palette, Brightness.dark), themeMode: mode,
    builder: (context, child) => Directionality(
      textDirection: TextDirection.rtl,
      child: child ?? const SizedBox.shrink(),
    ),
    home: widget.updateAppId == null
        ? widget.home
        : AppUpdateGate(appId: widget.updateAppId!, child: widget.home),
  );
}

class AppearanceButton extends StatelessWidget {
  const AppearanceButton({super.key});
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'رنګ او بڼه', icon: const Icon(Icons.palette_outlined),
    onPressed: () {
      final frame = context.findAncestorStateOfType<_MarketFrameState>()!;
      showModalBottomSheet<void>(
        context: context, showDragHandle: true, useSafeArea: true,
        builder: (ctx) => StatefulBuilder(builder: (ctx, refresh) {
          const modes = [
            (ThemeMode.system, Icons.brightness_auto_outlined, 'د موبایل له مخې'),
            (ThemeMode.light, Icons.light_mode_outlined, 'ورځ'),
            (ThemeMode.dark, Icons.dark_mode_outlined, 'شپه'),
          ];
          return SafeArea(child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('رنګ او بڼه', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 14),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final m in modes) ChoiceChip(
                  avatar: Icon(m.$2, size: 18), showCheckmark: false,
                  label: Text(m.$3), selected: frame.mode == m.$1,
                  onSelected: (_) { frame.update(m.$1, frame.palette); refresh(() {}); },
                ),
              ]),
              const Divider(height: 28),
              for (final p in InkPalette.values)
                ListTile(
                  leading: CircleAvatar(backgroundColor: p.seed, radius: 15),
                  title: Text(p.label), selected: frame.palette == p,
                  trailing: frame.palette == p ? const Icon(Icons.check_circle) : null,
                  onTap: () { frame.update(frame.mode, p); refresh(() {}); },
                ),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('بشپړ شو')),
            ]),
          ));
        }),
      );
    },
  );
}

class MarketTitle extends StatelessWidget {
  const MarketTitle(this.section, {super.key, this.logo});
  final String? logo;
  final String section;
  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Row(textDirection: TextDirection.ltr, mainAxisSize: MainAxisSize.min, children: [
      if (logo != null) ...[
        _BrandImage(asset: logo!, size: 44),
        const SizedBox(width: 8),
      ],
      Text('QAMVIO', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 21,
        letterSpacing: .4, color: Theme.of(context).colorScheme.primary)),
      const SizedBox(width: 7),
      Text(section, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
    ]),
  );
}

BoxDecoration marketGradient(BuildContext context) {
  final primary = Theme.of(context).colorScheme.primary;
  final p = InkPalette.values.firstWhere((c) => c.seed == primary || c.light == primary,
      orElse: () => context.findAncestorStateOfType<_MarketFrameState>()?.palette ?? InkPalette.jade);
  return BoxDecoration(
    gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
        colors: [p.deep, p.seed]),
    borderRadius: BorderRadius.circular(24),
    boxShadow: [BoxShadow(color: p.deep.withValues(alpha: .16), offset: const Offset(0, 8), blurRadius: 18)],
  );
}

class _BrandImage extends StatelessWidget {
  const _BrandImage({required this.asset, required this.size});
  final String asset;
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .16),
    child: Image.asset(asset, width: size, height: size, fit: BoxFit.contain,
      cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
      excludeFromSemantics: true),
  );
}

class MarketBanner extends StatelessWidget {
  const MarketBanner({super.key, required this.title, required this.subtitle, required this.icon, this.logo});
  final String? logo;
  final String title, subtitle;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final decoration = marketGradient(context);
    return DecoratedBox(decoration: decoration, child: ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Stack(children: [
        const Positioned(left: -35, top: -32,
          child: CustomPaint(size: Size.square(184), painter: _Rosette())),
        Padding(padding: const EdgeInsets.all(20),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 22, color: Colors.white,
                  height: 1.45, fontWeight: FontWeight.w800)),
              const SizedBox(height: 5),
              Text(subtitle, style: const TextStyle(fontSize: 14, height: 1.6, color: Color(0xfff4f8ff))),
            ])),
            const SizedBox(width: 12),
            if (logo != null)
              _BrandImage(asset: logo!, size: 80)
            else
              DecoratedBox(decoration: BoxDecoration(color: const Color(0x25ffffff),
              borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white30)),
              child: Padding(padding: const EdgeInsets.all(12),
                child: Icon(icon, size: 32, color: const Color(0xffffe1a6)))),
          ])),
      ]),
    ));
  }
}

class _Rosette extends CustomPainter {
  const _Rosette();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    final pen = Paint()..style = PaintingStyle.stroke..color = const Color(0x20ffffff)..strokeWidth = 1.2;
    for (var i = 0; i < 12; i++) {
      canvas.rotate(math.pi / 12);
      canvas.drawRRect(RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: 132, height: 132), const Radius.circular(14)), pen);
    }
  }
  @override
  bool shouldRepaint(_Rosette oldDelegate) => false;
}
