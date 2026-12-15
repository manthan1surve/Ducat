import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_money_flutter/ui/components/feature_showcase_overlay.dart';

void main() {
  testWidgets('FeatureShowcaseOverlay walks through all steps and switches tabs', (tester) async {
    final tabChanges = <int>[];
    var finished = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              const SizedBox.expand(),
              FeatureShowcaseOverlay(
                onTabChanged: tabChanges.add,
                onFinish: () => finished = true,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1 / 6'), findsOneWidget);
    expect(find.text('Quick Add & Timeline'), findsOneWidget);
    expect(tabChanges, [0]);

    // Step 2 (Dashboard)
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 6'), findsOneWidget);
    expect(find.text('Long-Press for Details'), findsOneWidget);

    // Step 3 (Accounts & IOU -> tab 1)
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('3 / 6'), findsOneWidget);
    expect(find.text('Accounts & Lent / Owed'), findsOneWidget);
    expect(find.text('Tap Edit on Bank or Cash to set your current balance'), findsOneWidget);
    expect(tabChanges.last, 1);

    // Back returns to Step 2
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 6'), findsOneWidget);
    expect(tabChanges.last, 0);

    // Advance to final step (6 / 6)
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    expect(find.text('6 / 6'), findsOneWidget);
    expect(find.text('CATEGORIES & SYNC'), findsOneWidget);
    expect(find.text('Categories, Alerts & Sync'), findsOneWidget);
    expect(find.text('Pre-loaded Income & Expense categories ready to edit or expand'), findsOneWidget);
    expect(tabChanges.last, 3);
    expect(find.text('Get Started'), findsOneWidget);

    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    expect(finished, isTrue);
    expect(tabChanges.last, 0);
  });

  testWidgets('FeatureShowcaseOverlay Skip completes immediately and returns to Dashboard', (tester) async {
    final tabChanges = <int>[];
    var finished = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              const SizedBox.expand(),
              FeatureShowcaseOverlay(
                onTabChanged: tabChanges.add,
                onFinish: () => finished = true,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(finished, isTrue);
    expect(tabChanges.last, 0);
  });
}
