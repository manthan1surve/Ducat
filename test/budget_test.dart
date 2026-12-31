import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ducat/models/models.dart';
import 'package:ducat/services/financial_ai_assistant.dart';
import 'package:ducat/services/local_store.dart';

void main() {
  sqfliteFfiInit();

  group('BudgetModel & BudgetProgress', () {
    test('toMap / fromMap handles both bool and SQLite integer flags', () {
      const model = BudgetModel(
        id: kOverallBudgetCategoryId,
        categoryId: kOverallBudgetCategoryId,
        monthlyLimit: 30000,
        excludeBadDebt: false,
        updatedAt: 1700000000000,
      );

      final fromBool = BudgetModel.fromMap(model.id, model.toMap());
      expect(fromBool.isOverall, isTrue);
      expect(fromBool.monthlyLimit, 30000);
      expect(fromBool.excludeBadDebt, isFalse);

      final fromSqlite = BudgetModel.fromMap(model.id, {
        'categoryId': kOverallBudgetCategoryId,
        'monthlyLimit': 30000,
        'excludeBadDebt': 1,
        'updatedAt': 1700000000000,
      });
      expect(fromSqlite.excludeBadDebt, isTrue);
    });

    test('computeForMonth excludes transfers, income, and optional Bad Debt', () {
      final food = CategoryModel(id: 'cat_food', name: 'Food & Dining', icon: '🍔', type: 'expense');
      final badDebt = CategoryModel(id: 'cat_bad', name: 'Bad Debt', icon: '💸', type: 'expense');
      final salary = CategoryModel(id: 'cat_sal', name: 'Salary', icon: '💰', type: 'income');

      final dec10 = DateTime(2026, 12, 10, 12).millisecondsSinceEpoch;
      final nov10 = DateTime(2026, 11, 10, 12).millisecondsSinceEpoch;

      final transactions = [
        TransactionModel(id: 't1', amount: 4500, type: 'expense', categoryId: 'cat_food', accountId: 'a1', note: '', date: dec10),
        TransactionModel(id: 't2', amount: 1500, type: 'expense', categoryId: 'cat_bad', accountId: 'a1', note: 'Bad Debt', date: dec10),
        TransactionModel(id: 't3', amount: 50000, type: 'income', categoryId: 'cat_sal', accountId: 'a1', note: '', date: dec10),
        TransactionModel(id: 't4', amount: 2000, type: 'transfer', categoryId: '', accountId: 'a1', toAccountId: 'a2', note: '', date: dec10),
        TransactionModel(id: 't5', amount: 9000, type: 'expense', categoryId: 'cat_food', accountId: 'a1', note: 'Last month', date: nov10),
      ];

      final budgets = [
        const BudgetModel(
          id: kOverallBudgetCategoryId,
          categoryId: kOverallBudgetCategoryId,
          monthlyLimit: 10000,
          excludeBadDebt: true,
          updatedAt: 100,
        ),
        const BudgetModel(
          id: 'cat_food',
          categoryId: 'cat_food',
          monthlyLimit: 5000,
          updatedAt: 100,
        ),
      ];

      final progresses = BudgetProgress.computeForMonth(
        budgets: budgets,
        transactions: transactions,
        categories: [food, badDebt, salary],
        month: DateTime(2026, 12, 1),
        now: DateTime(2026, 12, 22), // 10 days left including Dec 22 -> Dec 31
      );

      expect(progresses.length, 2);

      // Overall is sorted first and excludes the 1500 Bad Debt expense.
      final overall = progresses[0];
      expect(overall.budget.isOverall, isTrue);
      expect(overall.spent, 4500);
      expect(overall.remaining, 5500);
      expect(overall.isNearLimit, isFalse);
      expect(overall.isOverBudget, isFalse);
      expect(overall.daysRemaining, 10);
      expect(overall.dailySafeSpend, 550.0);

      // Food is 4500 / 5000 = 90% -> near limit.
      final foodProgress = progresses[1];
      expect(foodProgress.category?.id, 'cat_food');
      expect(foodProgress.spent, 4500);
      expect(foodProgress.isNearLimit, isTrue);
      expect(foodProgress.isOverBudget, isFalse);
    });

    test('computeForMonth detects over-budget and zeros dailySafeSpend for past months', () {
      final food = CategoryModel(id: 'cat_food', name: 'Food', icon: '🍔', type: 'expense');
      final pastDate = DateTime(2026, 10, 5).millisecondsSinceEpoch;

      final progresses = BudgetProgress.computeForMonth(
        budgets: const [
          BudgetModel(id: 'cat_food', categoryId: 'cat_food', monthlyLimit: 1000, updatedAt: 1),
        ],
        transactions: [
          TransactionModel(id: 't1', amount: 1250, type: 'expense', categoryId: 'cat_food', accountId: 'a1', note: '', date: pastDate),
        ],
        categories: [food],
        month: DateTime(2026, 10, 1),
        now: DateTime(2026, 12, 20),
      );

      expect(progresses.single.isOverBudget, isTrue);
      expect(progresses.single.remaining, -250);
      expect(progresses.single.dailySafeSpend, 0.0);
    });
  });

  group('LocalStore budgets persistence', () {
    tearDownAll(() async {
      await LocalStore.resetForTest();
    });

    test('upserts, loads, saves, and deletes budgets', () async {
      SharedPreferences.setMockInitialValues({});
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await LocalStore.resetForTest(customDb: db);

      const b1 = BudgetModel(
        id: kOverallBudgetCategoryId,
        categoryId: kOverallBudgetCategoryId,
        monthlyLimit: 25000,
        excludeBadDebt: true,
        updatedAt: 1000,
      );
      const b2 = BudgetModel(
        id: 'cat_food',
        categoryId: 'cat_food',
        monthlyLimit: 6000,
        updatedAt: 2000,
      );

      await LocalStore.upsertBudget(b1);
      await LocalStore.upsertBudget(b2);
      var loaded = await LocalStore.loadBudgets();
      expect(loaded.length, 2);
      expect(loaded.first.id, 'cat_food');

      await LocalStore.deleteBudget('cat_food');
      loaded = await LocalStore.loadBudgets();
      expect(loaded.length, 1);
      expect(loaded.first.id, kOverallBudgetCategoryId);

      await LocalStore.saveBudgets([b2]);
      loaded = await LocalStore.loadBudgets();
      expect(loaded.length, 1);
      expect(loaded.first.id, 'cat_food');
    });
  });

  group('FinancialAiAssistant budget queries', () {
    test('answers category and overall budget questions', () {
      final food = CategoryModel(id: 'cat_food', name: 'Food & Dining', icon: '🍔', type: 'expense');
      final dec10 = DateTime(2026, 12, 10).millisecondsSinceEpoch;
      final transactions = [
        TransactionModel(id: 't1', amount: 3000, type: 'expense', categoryId: 'cat_food', accountId: 'a1', note: '', date: dec10),
      ];
      const budgets = [
        BudgetModel(id: kOverallBudgetCategoryId, categoryId: kOverallBudgetCategoryId, monthlyLimit: 20000, updatedAt: 1),
        BudgetModel(id: 'cat_food', categoryId: 'cat_food', monthlyLimit: 5000, updatedAt: 1),
      ];

      final foodResult = FinancialAiAssistant.processQuery(
        query: 'How is my food budget?',
        transactions: transactions,
        categories: [food],
        budgets: budgets,
        currency: CurrencyModel(code: 'INR', symbol: '₹', name: 'Indian Rupee'),
        referenceDate: DateTime(2026, 12, 22),
      );
      expect(foodResult.title, 'Food & Dining Budget');
      expect(foodResult.heroValue, '₹2,000.00');

      final overallResult = FinancialAiAssistant.processQuery(
        query: 'Am I over budget?',
        transactions: transactions,
        categories: [food],
        budgets: budgets,
        currency: CurrencyModel(code: 'INR', symbol: '₹', name: 'Indian Rupee'),
        referenceDate: DateTime(2026, 12, 22),
      );
      expect(overallResult.title, 'Overall Monthly Budget');
      expect(overallResult.heroValue, '₹17,000.00');
    });
  });
}
