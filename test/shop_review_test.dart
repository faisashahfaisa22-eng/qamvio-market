import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/widgets/shop_panel.dart';

import 'package:qamvio_market/main.dart' show BuyerOrdersScreen;

void main() {
  testWidgets('Order tracking only polls the visible tab and stops on dispose', (tester) async {
    var requests = 0;
    Widget page(bool active) => MaterialApp(home: BuyerOrdersScreen(active: active, loader: () async {
      requests++;
      return [];
    }));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(page(false));
    expect(tester.binding.lifecycleState, AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 20));
    expect(requests, 1);
    await tester.pumpWidget(page(true));
    await tester.pump();
    expect(requests, 2);
    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(requests, 3);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(seconds: 20));
    expect(requests, 3);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
    expect(requests, 3);
  });

  testWidgets('Review needs stars and sends trimmed comment', (tester) async {
    int? rating;
    String? comment;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () => showDialog<bool>(context: context, builder: (_) =>
        ReviewDialog(submit: (r, c) async { rating = r; comment = c; })),
        child: const Text('Review'))))));
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await tester.tap(find.byTooltip('4 / 5'));
    await tester.enterText(find.byType(TextField), '  Good  ');
    await tester.pump();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(rating, 4);
    expect(comment, 'Good');
    expect(find.byType(ReviewDialog), findsNothing);
  });
}
