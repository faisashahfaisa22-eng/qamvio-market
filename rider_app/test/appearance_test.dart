import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_ui/qamvio_ui.dart';

void main() {
  testWidgets('small phone, RTL, manual night mode and accent change', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MarketFrame(title: 'Test', home: Scaffold(
      appBar: AppBar(title: const MarketTitle('ADMIN'),
        actions: const [AppearanceButton(), Icon(Icons.refresh), Icon(Icons.logout)]),
      body: const MarketBanner(title: 'زما دوکان', subtitle: 'د پلورونکو غوښتنې', icon: Icons.storefront),
    )));
    await tester.pumpAndSettle();
    final header = find.byType(MarketBanner);
    expect(Directionality.of(tester.element(header)), TextDirection.rtl);
    await tester.tap(find.byType(AppearanceButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('شپه'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('آبي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('آبي'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('بشپړ شو'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('بشپړ شو'));
    await tester.pumpAndSettle();
    final theme = Theme.of(tester.element(header));
    expect(theme.brightness, Brightness.dark);
    expect(theme.colorScheme.primary, InkPalette.ocean.light);
    expect(tester.takeException(), isNull);
  });
}
