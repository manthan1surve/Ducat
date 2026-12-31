import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ducat/models/models.dart';
import 'package:ducat/services/financial_ai_assistant.dart';
import 'package:ducat/services/local_store.dart';

void main() {
  sqfliteFfiInit();

  group('SplitEntryModel & FriendSplitSummary', () {
    test('balanceDelta computes exact sign for every split scenario', () {
      const dinnerMePaid = SplitEntryModel(
        id: '1',
        friendName: 'Rahul',
        kind: 'expense',
        paidBy: 'me',
        totalAmount: 1000,
        myShare: 500,
        friendShare: 500,
        splitMethod: 'equal',
        date: 1000,
      );
      const dinnerFriendPaid = SplitEntryModel(
        id: '2',
        friendName: 'Rahul',
        kind: 'expense',
        paidBy: 'friend',
        totalAmount: 800,
        myShare: 400,
        friendShare: 400,
        splitMethod: 'equal',
        date: 2000,
      );
      const pureLent = SplitEntryModel(
        id: '3',
        friendName: 'Amit',
        kind: 'expense',
        paidBy: 'me',
        totalAmount: 500,
        myShare: 0,
        friendShare: 500,
        splitMethod: 'full_friend',
        date: 3000,
      );
      const settlementReceived = SplitEntryModel(
        id: '4',
        friendName: 'Amit',
        kind: 'settlement',
        paidBy: 'friend',
        totalAmount: 200,
        myShare: 0,
        friendShare: 0,
        date: 4000,
      );
      const badDebtWriteOff = SplitEntryModel(
        id: '5',
        friendName: 'Amit',
        kind: 'bad_debt',
        paidBy: 'friend',
        totalAmount: 300,
        myShare: 0,
        friendShare: 0,
        linkedTxId: 'tx_bad_1',
        date: 5000,
      );

      expect(dinnerMePaid.balanceDelta, 500.0);
      expect(dinnerFriendPaid.balanceDelta, -400.0);
      expect(pureLent.balanceDelta, 500.0);
      expect(settlementReceived.balanceDelta, -200.0);
      expect(badDebtWriteOff.balanceDelta, -300.0);
    });

    test('toMap / fromMap preserves optional dueDate and linkedTxId', () {
      const original = SplitEntryModel(
        id: 's1',
        friendName: 'Neha',
        kind: 'bad_debt',
        paidBy: 'friend',
        totalAmount: 250,
        myShare: 0,
        friendShare: 0,
        splitMethod: 'exact',
        categoryId: 'cat_bad',
        accountId: '',
        note: '[Bad Debt]',
        date: 1700000000000,
        dueDate: 1700600000000,
        linkedTxId: 'tx_99',
      );

      final decoded = SplitEntryModel.fromMap('s1', original.toMap());
      expect(decoded.id, 's1');
      expect(decoded.friendName, 'Neha');
      expect(decoded.kind, 'bad_debt');
      expect(decoded.totalAmount, 250.0);
      expect(decoded.dueDate, 1700600000000);
      expect(decoded.linkedTxId, 'tx_99');
    });

    test('groupByFriend merges case-insensitive names and handles bad debt & overpayment', () {
      final entries = [
        // Rahul: +500 lent, -200 paid back, -300 bad debt -> settled (0)
        const SplitEntryModel(
          id: 'r1',
          friendName: 'Rahul',
          kind: 'expense',
          paidBy: 'me',
          totalAmount: 500,
          myShare: 0,
          friendShare: 500,
          splitMethod: 'full_friend',
          date: 1000,
        ),
        const SplitEntryModel(
          id: 'r2',
          friendName: 'rahul ',
          kind: 'settlement',
          paidBy: 'friend',
          totalAmount: 200,
          myShare: 0,
          friendShare: 0,
          date: 2000,
        ),
        const SplitEntryModel(
          id: 'r3',
          friendName: 'RAHUL',
          kind: 'bad_debt',
          paidBy: 'friend',
          totalAmount: 300,
          myShare: 0,
          friendShare: 0,
          date: 3000,
        ),
        // Priya: +300 owed, then gave 500 -> flips to -200 (you owe Priya)
        const SplitEntryModel(
          id: 'p1',
          friendName: 'Priya',
          kind: 'expense',
          paidBy: 'me',
          totalAmount: 600,
          myShare: 300,
          friendShare: 300,
          splitMethod: 'equal',
          date: 1500,
        ),
        const SplitEntryModel(
          id: 'p2',
          friendName: 'Priya',
          kind: 'settlement',
          paidBy: 'friend',
          totalAmount: 500,
          myShare: 0,
          friendShare: 0,
          date: 2500,
        ),
      ];

      final summaries = FriendSplitSummary.groupByFriend(entries);
      expect(summaries.length, 2);

      // Unsettled Priya must appear before settled Rahul.
      expect(summaries[0].friendKey, 'priya');
      expect(summaries[0].iOweFriend, isTrue);
      expect(summaries[0].netBalance, -200.0);

      expect(summaries[1].friendKey, 'rahul');
      expect(summaries[1].isSettled, isTrue);
      expect(summaries[1].netBalance, 0.0);
    });
  });

  group('LocalStore split_entries persistence', () {
    tearDownAll(() async {
      await LocalStore.resetForTest();
    });

    test('upserts, loads, replaces, and deletes split entries', () async {
      SharedPreferences.setMockInitialValues({});
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await LocalStore.resetForTest(customDb: db);

      const e1 = SplitEntryModel(
        id: 'sp1',
        friendName: 'Karan',
        kind: 'expense',
        paidBy: 'me',
        totalAmount: 1000,
        myShare: 500,
        friendShare: 500,
        splitMethod: 'equal',
        note: 'Lunch',
        date: 1000,
      );
      const e2 = SplitEntryModel(
        id: 'sp2',
        friendName: 'Karan',
        kind: 'settlement',
        paidBy: 'friend',
        totalAmount: 500,
        myShare: 0,
        friendShare: 0,
        date: 2000,
      );

      await LocalStore.upsertSplitEntry(e1);
      await LocalStore.upsertSplitEntry(e2);
      var loaded = await LocalStore.loadSplitEntries();
      expect(loaded.length, 2);
      expect(loaded.first.id, 'sp2'); // Ordered by date DESC

      await LocalStore.deleteSplitEntry('sp2');
      loaded = await LocalStore.loadSplitEntries();
      expect(loaded.length, 1);
      expect(loaded.first.id, 'sp1');

      await LocalStore.saveSplitEntries([e2]);
      loaded = await LocalStore.loadSplitEntries();
      expect(loaded.length, 1);
      expect(loaded.first.id, 'sp2');

      expect(await LocalStore.getDebtsToSplitsMigrated(), isFalse);
      await LocalStore.setDebtsToSplitsMigrated(true);
      expect(await LocalStore.getDebtsToSplitsMigrated(), isTrue);
    });
  });

  group('FinancialAiAssistant with splitEntries', () {
    test('answers "who owes me" using splitEntries', () {
      final result = FinancialAiAssistant.processQuery(
        query: 'Who owes me?',
        transactions: const [],
        categories: const [],
        currency: CurrencyModel(code: 'INR', symbol: '₹', name: 'Indian Rupee'),
        splitEntries: const [
          SplitEntryModel(
            id: '1',
            friendName: 'Vikram',
            kind: 'expense',
            paidBy: 'me',
            totalAmount: 1200,
            myShare: 600,
            friendShare: 600,
            splitMethod: 'equal',
            date: 1000,
          ),
        ],
      );

      expect(result.title, 'Money Others Owe You');
      expect(result.heroValue, '₹600.00');
      expect(result.insights.first, contains('Vikram'));
    });
  });
}
