import 'package:flutter_test/flutter_test.dart';
import 'package:my_money_flutter/models/models.dart';

void main() {
  group('buildStarterData', () {
    test('creates Bank and Cash accounts with zero balance and sequential positions', () {
      var counter = 0;
      final seed = buildStarterData(
        nextId: () => 'id_${++counter}',
        nowMs: 1700000000000,
      );

      expect(seed.accounts.length, 2);
      expect(seed.accounts.map((a) => a.name).toList(), ['Bank', 'Cash']);
      expect(seed.accounts.every((a) => a.balance == 0.0), isTrue);
      expect(seed.accounts.map((a) => a.position).toList(), [0, 1]);
      expect(seed.accounts.map((a) => a.id).toSet().length, 2);
    });

    test('creates common income and expense categories with valid unique metadata', () {
      var counter = 0;
      final seed = buildStarterData(
        nextId: () => 'id_${++counter}',
        nowMs: 1700000000000,
      );

      final expenses = seed.categories.where((c) => c.type == 'expense').toList();
      final incomes = seed.categories.where((c) => c.type == 'income').toList();

      expect(expenses.length, 8);
      expect(incomes.length, 4);

      expect(
        expenses.map((c) => c.name),
        containsAll(['Food & Dining', 'Groceries', 'Transport', 'Bills & Utilities']),
      );
      expect(
        incomes.map((c) => c.name),
        containsAll(['Salary', 'Freelance', 'Rewards & Cashback', 'Other Income']),
      );

      final emojiRegex = RegExp(r'^[^\x00-\x7F\p{L}\p{N}\p{P}\p{Z}]+$', unicode: true);
      for (final cat in seed.categories) {
        expect(cat.id, isNotEmpty);
        expect(cat.name, isNotEmpty);
        expect(emojiRegex.hasMatch(cat.icon), isTrue, reason: 'Invalid emoji for ${cat.name}');
      }

      final allIds = [
        ...seed.accounts.map((a) => a.id),
        ...seed.categories.map((c) => c.id),
      ];
      expect(allIds.toSet().length, allIds.length);
    });
  });

  group('kSupportedCurrencies', () {
    test('has unique codes and includes USD and INR', () {
      final codes = kSupportedCurrencies.map((c) => c['code']).toList();
      expect(codes.toSet().length, codes.length);
      expect(codes, containsAll(['USD', 'INR']));
    });
  });
}
