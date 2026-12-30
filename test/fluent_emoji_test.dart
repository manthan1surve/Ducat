import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ducat/ui/components/fluent_emoji.dart';

void main() {
  test('resolveFluentEmojiAsset matches mapped emojis and strips variation selectors', () {
    expect(resolveFluentEmojiAsset('🍔'), 'assets/fluent_emojis/hamburger.webp');
    expect(resolveFluentEmojiAsset('🛍️'), 'assets/fluent_emojis/shopping_bags.webp');
    expect(resolveFluentEmojiAsset('🛍'), 'assets/fluent_emojis/shopping_bags.webp');
    expect(resolveFluentEmojiAsset('⚕️'), 'assets/fluent_emojis/medical_symbol.webp');
    expect(resolveFluentEmojiAsset('⚕'), 'assets/fluent_emojis/medical_symbol.webp');
    expect(resolveFluentEmojiAsset('🦄'), isNull);
  });

  testWidgets('FluentEmoji renders Image for mapped emoji', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FluentEmoji('🍔', size: 28),
        ),
      ),
    );

    expect(find.byType(Image), findsOneWidget);
    expect(find.text('🍔'), findsNothing);
  });

  testWidgets('FluentEmoji falls back to Text for unmapped emoji', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FluentEmoji('🦄', size: 28),
        ),
      ),
    );

    expect(find.byType(Image), findsNothing);
    expect(find.text('🦄'), findsOneWidget);
  });
}
