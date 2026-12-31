import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ducat/ui/components/feature_showcase_overlay.dart';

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

    expect(find.text('1 / 7'), findsOneWidget);
    expect(find.text('Quick Add & Timeline'), findsOneWidget);
    expect(tabChanges, [0]);

    // Step 2 (Dashboard — Long-Press for Details -> tab 0)
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 7'), findsOneWidget);
    expect(find.text('Long-Press for Details'), findsOneWidget);
    expect(tabChanges.last, 0);

    // Step 3 (Accounts -> tab 1)
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('3 / 7'), findsOneWidget);
    expect(find.text('Bank & Cash Balances'), findsOneWidget);
    expect(tabChanges.last, 1);

    // Step 4 (Splits -> tab 2)
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('4 / 7'), findsOneWidget);
    expect(find.text('1-on-1 Splits & Settle Up'), findsOneWidget);
    expect(tabChanges.last, 2);

    // Back returns to Step 3 (Accounts -> tab 1)
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('3 / 7'), findsOneWidget);
    expect(tabChanges.last, 1);

    // Advance to final step (7 / 7 -> Categories tab 4)
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    expect(find.text('7 / 7'), findsOneWidget);
    expect(find.text('CATEGORIES & SYNC'), findsOneWidget);
    expect(find.text('Categories, Alerts & Sync'), findsOneWidget);
    expect(find.text('Pre-loaded Income & Expense categories ready to edit or expand'), findsOneWidget);
    expect(tabChanges.last, 4);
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
