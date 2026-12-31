import 'dart:collection';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../models/models.dart';
import '../services/local_store.dart';
import '../services/sync_service.dart';

/// Manages 1-on-1 splits, friend connections, legacy IOU debts, and their
/// memoized dashboard summaries.
class SplitsController extends ChangeNotifier {
  final FirebaseFirestore _db;
  final SyncService _sync;
  final bool Function() _isSignedIn;
  final VoidCallback _scheduleSync;
  final Account? Function(String accountId, double delta) _adjustAccountBalance;
  final String Function() _getDefaultAccountId;
  final ({CategoryModel category, bool created}) Function()
      _getOrCreateBadDebtCategory;
  final TransactionModel Function({
    required double amount,
    required String categoryId,
    required String accountId,
    required String note,
    required int date,
  }) _insertExpenseTransaction;
  final bool Function(String txId) _removeTransactionById;

  SplitsController({
    required FirebaseFirestore db,
    required SyncService sync,
    required bool Function() isSignedIn,
    required VoidCallback scheduleSync,
    required Account? Function(String accountId, double delta)
        adjustAccountBalance,
    required String Function() getDefaultAccountId,
    required ({CategoryModel category, bool created}) Function()
        getOrCreateBadDebtCategory,
    required TransactionModel Function({
      required double amount,
      required String categoryId,
      required String accountId,
      required String note,
      required int date,
    }) insertExpenseTransaction,
    required bool Function(String txId) removeTransactionById,
  })  : _db = db,
        _sync = sync,
        _isSignedIn = isSignedIn,
        _scheduleSync = scheduleSync,
        _adjustAccountBalance = adjustAccountBalance,
        _getDefaultAccountId = getDefaultAccountId,
        _getOrCreateBadDebtCategory = getOrCreateBadDebtCategory,
        _insertExpenseTransaction = insertExpenseTransaction,
        _removeTransactionById = removeTransactionById;

  List<DebtModel> _debts = const [];
  UnmodifiableListView<DebtModel> _debtsView = UnmodifiableListView(const []);
  UnmodifiableListView<DebtModel> get debts => _debtsView;

  List<SplitEntryModel> _splitEntries = const [];
  UnmodifiableListView<SplitEntryModel> _splitEntriesView =
      UnmodifiableListView(const []);
  UnmodifiableListView<SplitEntryModel> get splitEntries => _splitEntriesView;

  List<FriendModel> _friends = const [];
  UnmodifiableListView<FriendModel> _friendsView =
      UnmodifiableListView(const []);
  UnmodifiableListView<FriendModel> get friends => _friendsView;

  List<SplitEntryModel>? _cachedSplitsRef;
  List<FriendSplitSummary> _cachedFriendSummaries = const [];
  int _cachedUnsettledSplitsCount = 0;

  List<FriendModel>? _cachedChoicesFriendsRef;
  List<SplitEntryModel>? _cachedChoicesSplitsRef;
  List<FriendModel> _cachedFriendChoices = const [];

  void _setDebts(List<DebtModel> next) {
    _debts = next;
    _debtsView = UnmodifiableListView(_debts);
  }

  void _setSplitEntries(List<SplitEntryModel> next) {
    _splitEntries = next;
    _splitEntriesView = UnmodifiableListView(_splitEntries);
  }

  void _setFriends(List<FriendModel> next) {
    _friends = next;
    _friendsView = UnmodifiableListView(_friends);
  }

  void replaceAll({
    List<DebtModel>? debts,
    List<SplitEntryModel>? splitEntries,
    List<FriendModel>? friends,
    bool notify = false,
  }) {
    if (debts != null) _setDebts(List<DebtModel>.from(debts));
    if (splitEntries != null) {
      _setSplitEntries(List<SplitEntryModel>.from(splitEntries));
    }
    if (friends != null) _setFriends(List<FriendModel>.from(friends));
    if (notify) notifyListeners();
  }

  void clear() {
    _setDebts(const []);
    _setSplitEntries(const []);
    _setFriends(const []);
    _cachedSplitsRef = null;
    _cachedFriendSummaries = const [];
    _cachedUnsettledSplitsCount = 0;
    _cachedChoicesFriendsRef = null;
    _cachedChoicesSplitsRef = null;
    _cachedFriendChoices = const [];
  }

  void _ensureSplitSummaryCache() {
    if (!identical(_cachedSplitsRef, _splitEntriesView)) {
      _cachedSplitsRef = _splitEntriesView;
      _cachedFriendSummaries =
          FriendSplitSummary.groupByFriend(_splitEntriesView);
      _cachedUnsettledSplitsCount =
          _cachedFriendSummaries.where((s) => !s.isSettled).length;
    }
  }

  List<FriendSplitSummary> get friendSplitSummaries {
    _ensureSplitSummaryCache();
    return _cachedFriendSummaries;
  }

  int get unsettledSplitsCount {
    _ensureSplitSummaryCache();
    return _cachedUnsettledSplitsCount;
  }

  /// Combines followed Ducat users, saved manual friends, and existing split
  /// ledger names into a deduplicated, sorted list for the Split dropdown.
  List<FriendModel> get allSplitFriendChoices {
    if (!identical(_cachedChoicesFriendsRef, _friendsView) ||
        !identical(_cachedChoicesSplitsRef, _splitEntriesView)) {
      _cachedChoicesFriendsRef = _friendsView;
      _cachedChoicesSplitsRef = _splitEntriesView;
      final map = <String, FriendModel>{};
      for (final f in _friendsView) {
        final key = f.friendKey;
        if (key.isEmpty) continue;
        map[key] = f;
      }
      for (final s in friendSplitSummaries) {
        final key = s.friendKey;
        if (key.isEmpty || map.containsKey(key)) continue;
        map[key] = FriendModel(
          id: 'legacy_$key',
          name: s.displayName,
          createdAt: s.lastActivityDate,
        );
      }
      final list = map.values.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _cachedFriendChoices = List.unmodifiable(list);
    }
    return _cachedFriendChoices;
  }

  // ── Friend Directory Mutations ────────────────────────────────────────────

  /// Follows a Ducat user so they appear in your Split friend dropdown.
  Future<FriendModel?> followAppUser(FriendModel profile) async {
    final linkedUid = profile.linkedUid;
    if (!_isSignedIn() || linkedUid == null || linkedUid.isEmpty) {
      return null;
    }
    final existingIdx = _friends.indexWhere((f) => f.linkedUid == linkedUid);
    if (existingIdx != -1) return _friends[existingIdx];

    final friend = profile.copyWith(
      id: 'uid_$linkedUid',
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    _setFriends(
      [..._friends, friend]
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
    );
    notifyListeners();
    await LocalStore.upsertFriend(friend);
    _sync.enqueueDelta('friends', friend.id, 'set', friend.toMap());
    _scheduleSync();
    return friend;
  }

  /// Saves a manual friend name (for people who don't use Ducat).
  Future<FriendModel?> addManualFriend(String name) async {
    if (!_isSignedIn()) return null;
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;

    final key = trimmed.toLowerCase();
    final existingIdx = _friends.indexWhere((f) => f.friendKey == key);
    if (existingIdx != -1) return _friends[existingIdx];

    final id = _db.collection('_').doc().id;
    final friend = FriendModel(
      id: id,
      name: trimmed,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    _setFriends(
      [..._friends, friend]
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
    );
    notifyListeners();
    await LocalStore.upsertFriend(friend);
    _sync.enqueueDelta('friends', friend.id, 'set', friend.toMap());
    _scheduleSync();
    return friend;
  }

  /// Unfollows / removes a saved friend from the directory (keeps historical splits).
  Future<void> removeFriend(String id) async {
    if (!_isSignedIn()) return;
    _setFriends(_friends.where((f) => f.id != id).toList());
    notifyListeners();
    await LocalStore.deleteFriend(id);
    _sync.enqueueDelta('friends', id, 'delete', null);
    _scheduleSync();
  }

  // ── Legacy IOU CRUD & Migration ───────────────────────────────────────────

  Future<void> addDebt({
    required String personName,
    required double amount,
    required String type,
    String accountId = '',
    String note = '',
    int? dueDate,
    bool adjustAccountBalance = false,
  }) async {
    if (!_isSignedIn()) return;
    final cleanName = personName.trim();
    if (cleanName.isEmpty || amount <= 0) return;

    final localId = _db.collection('_').doc().id;
    final debt = DebtModel(
      id: localId,
      personName: cleanName,
      amount: amount,
      paidAmount: 0.0,
      type: type == 'borrowed' ? 'borrowed' : 'lent',
      accountId: adjustAccountBalance ? accountId : '',
      note: note.trim(),
      date: DateTime.now().millisecondsSinceEpoch,
      dueDate: dueDate,
    );

    _setDebts([debt, ..._debts]);
    _sync.enqueueDelta('debts', debt.id, 'set', debt.toMap());

    Account? updatedAccount;
    if (adjustAccountBalance && accountId.isNotEmpty) {
      final delta = debt.type == 'lent' ? -amount : amount;
      updatedAccount = _adjustAccountBalance(accountId, delta);
      if (updatedAccount != null) {
        _sync.enqueueDelta(
          'accounts',
          updatedAccount.id,
          'set',
          updatedAccount.toMap(),
        );
      }
    }

    notifyListeners();
    await Future.wait([
      LocalStore.upsertDebt(debt),
      if (updatedAccount case final acc?) LocalStore.upsertAccount(acc),
    ]);
    _scheduleSync();
  }

  Future<void> recordDebtPayment(
    String debtId,
    double paymentAmount, {
    String? accountId,
    bool adjustAccountBalance = false,
  }) async {
    if (!_isSignedIn() || paymentAmount <= 0) return;
    DebtModel? target;
    for (final d in _debts) {
      if (d.id == debtId) {
        target = d;
        break;
      }
    }
    if (target == null || target.isSettled) return;

    final applied = paymentAmount > target.remainingAmount
        ? target.remainingAmount
        : paymentAmount;
    final updated = target.copyWith(paidAmount: target.paidAmount + applied);

    _setDebts(_debts.map((d) => d.id == debtId ? updated : d).toList());
    _sync.enqueueDelta('debts', updated.id, 'set', updated.toMap());

    final targetAccId = (accountId != null && accountId.isNotEmpty)
        ? accountId
        : target.accountId;
    Account? updatedAccount;
    if (adjustAccountBalance && targetAccId.isNotEmpty) {
      final delta = updated.type == 'lent' ? applied : -applied;
      updatedAccount = _adjustAccountBalance(targetAccId, delta);
      if (updatedAccount != null) {
        _sync.enqueueDelta(
          'accounts',
          updatedAccount.id,
          'set',
          updatedAccount.toMap(),
        );
      }
    }

    notifyListeners();
    await Future.wait([
      LocalStore.upsertDebt(updated),
      if (updatedAccount case final acc?) LocalStore.upsertAccount(acc),
    ]);
    _scheduleSync();
  }

  Future<void> deleteDebt(String debtId) async {
    if (!_isSignedIn()) return;
    _setDebts(_debts.where((d) => d.id != debtId).toList());
    _sync.enqueueDelta('debts', debtId, 'delete', null);
    notifyListeners();
    await LocalStore.deleteDebt(debtId);
    _scheduleSync();
  }

  Future<void> writeOffBadDebt(String debtId) async {
    if (!_isSignedIn()) return;
    DebtModel? target;
    for (final d in _debts) {
      if (d.id == debtId) {
        target = d;
        break;
      }
    }
    if (target == null || target.isSettled || target.type != 'lent') return;

    final writeOffAmount = target.remainingAmount;
    if (writeOffAmount <= 0) return;

    final catResult = _getOrCreateBadDebtCategory();
    if (catResult.created) {
      _sync.enqueueDelta(
        'categories',
        catResult.category.id,
        'set',
        catResult.category.toMap(),
      );
    }

    final updatedNote = target.note.isEmpty
        ? '[Bad Debt]'
        : '${target.note} • [Bad Debt]';
    final updatedDebt = target.copyWith(
      paidAmount: target.amount,
      note: updatedNote,
    );
    _setDebts(_debts.map((d) => d.id == debtId ? updatedDebt : d).toList());
    _sync.enqueueDelta('debts', updatedDebt.id, 'set', updatedDebt.toMap());

    final txAccountId = target.accountId.isNotEmpty
        ? target.accountId
        : _getDefaultAccountId();
    final badDebtTx = _insertExpenseTransaction(
      amount: writeOffAmount,
      categoryId: catResult.category.id,
      accountId: txAccountId,
      note:
          'Bad Debt - ${target.personName}${target.note.isNotEmpty ? ' (${target.note})' : ''}',
      date: DateTime.now().millisecondsSinceEpoch,
    );
    _sync.enqueueDelta('transactions', badDebtTx.id, 'set', badDebtTx.toMap());

    notifyListeners();
    await Future.wait([
      if (catResult.created) LocalStore.upsertCategory(catResult.category),
      LocalStore.upsertDebt(updatedDebt),
      LocalStore.upsertTransaction(badDebtTx),
    ]);
    _scheduleSync();
  }

  /// Idempotently migrates legacy [debts] into [splitEntries] once.
  Future<void> migrateDebtsToSplitsIfNeeded() async {
    if (_debts.isEmpty) return;
    final alreadyMigrated = await LocalStore.getDebtsToSplitsMigrated();
    if (alreadyMigrated) return;

    final existingIds = _splitEntries.map((e) => e.id).toSet();
    final migrated = <SplitEntryModel>[];

    for (final d in _debts) {
      if (!existingIds.contains(d.id)) {
        final isLent = d.type == 'lent';
        final entry = SplitEntryModel(
          id: d.id,
          friendName: d.personName.trim(),
          kind: 'expense',
          paidBy: isLent ? 'me' : 'friend',
          totalAmount: d.amount,
          myShare: isLent ? 0.0 : d.amount,
          friendShare: isLent ? d.amount : 0.0,
          splitMethod: isLent ? 'full_friend' : 'full_me',
          accountId: d.accountId,
          note: d.note,
          date: d.date,
          dueDate: d.dueDate,
        );
        migrated.add(entry);
        existingIds.add(entry.id);
        _sync.enqueueDelta('split_entries', entry.id, 'set', entry.toMap());
      }

      final settledId = '${d.id}_settled';
      if (d.paidAmount > 0.009 && !existingIds.contains(settledId)) {
        final isLent = d.type == 'lent';
        final settlement = SplitEntryModel(
          id: settledId,
          friendName: d.personName.trim(),
          kind: 'settlement',
          paidBy: isLent ? 'friend' : 'me',
          totalAmount: d.paidAmount,
          myShare: 0.0,
          friendShare: 0.0,
          splitMethod: 'exact',
          accountId: d.accountId,
          note: 'Migrated payment',
          date: d.date + 1,
        );
        migrated.add(settlement);
        existingIds.add(settlement.id);
        _sync.enqueueDelta(
          'split_entries',
          settlement.id,
          'set',
          settlement.toMap(),
        );
      }
    }

    if (migrated.isNotEmpty) {
      _setSplitEntries(
        [...migrated, ..._splitEntries]
          ..sort((a, b) => b.date.compareTo(a.date)),
      );
      await LocalStore.saveSplitEntries(_splitEntries);
      _scheduleSync();
    }
    await LocalStore.setDebtsToSplitsMigrated(true);
  }

  // ── 1-on-1 Split Feature ──────────────────────────────────────────────────

  Future<void> addSplitExpense({
    required String friendName,
    required String paidBy,
    required double totalAmount,
    required double myShare,
    required double friendShare,
    required String splitMethod,
    String categoryId = '',
    String accountId = '',
    String note = '',
    required int date,
    int? dueDate,
    bool updateAccountBalance = true,
    bool logPersonalShareAsExpense = true,
  }) async {
    if (!_isSignedIn()) return;
    final trimmedName = friendName.trim();
    if (trimmedName.isEmpty || totalAmount <= 0) return;

    final entryId = _db.collection('_').doc().id;
    Account? updatedAcc;

    if (updateAccountBalance && accountId.isNotEmpty) {
      double delta = 0.0;
      if (paidBy == 'me') {
        delta = -totalAmount;
      } else if (splitMethod == 'full_me') {
        delta = totalAmount;
      }
      if (delta != 0.0) {
        updatedAcc = _adjustAccountBalance(accountId, delta);
        if (updatedAcc != null) {
          _sync.enqueueDelta(
            'accounts',
            updatedAcc.id,
            'set',
            updatedAcc.toMap(),
          );
        }
      }
    }

    TransactionModel? shareTx;
    if (logPersonalShareAsExpense && myShare > 0.009 && categoryId.isNotEmpty) {
      final txAccountId =
          accountId.isNotEmpty ? accountId : _getDefaultAccountId();
      final txNote = note.trim().isEmpty
          ? 'Split with $trimmedName'
          : '${note.trim()} (with $trimmedName)';
      shareTx = _insertExpenseTransaction(
        amount: myShare,
        categoryId: categoryId,
        accountId: txAccountId,
        note: txNote,
        date: date,
      );
      _sync.enqueueDelta('transactions', shareTx.id, 'set', shareTx.toMap());
    }

    final entry = SplitEntryModel(
      id: entryId,
      friendName: trimmedName,
      kind: 'expense',
      paidBy: paidBy == 'friend' ? 'friend' : 'me',
      totalAmount: totalAmount,
      myShare: myShare,
      friendShare: friendShare,
      splitMethod: splitMethod,
      categoryId: categoryId,
      accountId: updateAccountBalance ? accountId : '',
      note: note.trim(),
      date: date,
      dueDate: dueDate,
      linkedTxId: shareTx?.id,
    );

    _setSplitEntries(
      [entry, ..._splitEntries]..sort((a, b) => b.date.compareTo(a.date)),
    );
    _sync.enqueueDelta('split_entries', entry.id, 'set', entry.toMap());

    notifyListeners();
    await Future.wait([
      if (updatedAcc != null) LocalStore.upsertAccount(updatedAcc),
      if (shareTx != null) LocalStore.upsertTransaction(shareTx),
      LocalStore.upsertSplitEntry(entry),
    ]);
    _scheduleSync();
  }

  Future<void> settleUpWithFriend({
    required String friendName,
    required double amount,
    required String paidBy,
    String accountId = '',
    String note = '',
    bool updateAccountBalance = true,
  }) async {
    if (!_isSignedIn()) return;
    final trimmedName = friendName.trim();
    if (trimmedName.isEmpty || amount <= 0) return;

    Account? updatedAcc;
    if (updateAccountBalance && accountId.isNotEmpty) {
      final delta = paidBy == 'friend' ? amount : -amount;
      updatedAcc = _adjustAccountBalance(accountId, delta);
      if (updatedAcc != null) {
        _sync.enqueueDelta(
          'accounts',
          updatedAcc.id,
          'set',
          updatedAcc.toMap(),
        );
      }
    }

    final entry = SplitEntryModel(
      id: _db.collection('_').doc().id,
      friendName: trimmedName,
      kind: 'settlement',
      paidBy: paidBy == 'friend' ? 'friend' : 'me',
      totalAmount: amount,
      myShare: 0.0,
      friendShare: 0.0,
      splitMethod: 'exact',
      accountId: updateAccountBalance ? accountId : '',
      note: note.trim().isEmpty ? 'Settle up' : note.trim(),
      date: DateTime.now().millisecondsSinceEpoch,
    );

    _setSplitEntries(
      [entry, ..._splitEntries]..sort((a, b) => b.date.compareTo(a.date)),
    );
    _sync.enqueueDelta('split_entries', entry.id, 'set', entry.toMap());

    notifyListeners();
    await Future.wait([
      if (updatedAcc != null) LocalStore.upsertAccount(updatedAcc),
      LocalStore.upsertSplitEntry(entry),
    ]);
    _scheduleSync();
  }

  Future<void> writeOffSplitBadDebt({
    required String friendName,
    required double amount,
    String accountId = '',
    String note = '',
  }) async {
    if (!_isSignedIn()) return;
    final trimmedName = friendName.trim();
    if (trimmedName.isEmpty || amount <= 0) return;

    final key = trimmedName.toLowerCase();
    double currentNet = 0.0;
    for (final e in _splitEntries) {
      if (e.friendKey == key) currentNet += e.balanceDelta;
    }
    if (currentNet <= 0.009) return;

    final writeOffAmount = amount > currentNet ? currentNet : amount;
    if (writeOffAmount <= 0.009) return;

    final catResult = _getOrCreateBadDebtCategory();
    if (catResult.created) {
      _sync.enqueueDelta(
        'categories',
        catResult.category.id,
        'set',
        catResult.category.toMap(),
      );
    }

    final txAccountId =
        accountId.isNotEmpty ? accountId : _getDefaultAccountId();
    final reason = note.trim();
    final badDebtTx = _insertExpenseTransaction(
      amount: writeOffAmount,
      categoryId: catResult.category.id,
      accountId: txAccountId,
      note: 'Bad Debt - $trimmedName${reason.isNotEmpty ? ' ($reason)' : ''}',
      date: DateTime.now().millisecondsSinceEpoch,
    );
    _sync.enqueueDelta('transactions', badDebtTx.id, 'set', badDebtTx.toMap());

    final entry = SplitEntryModel(
      id: _db.collection('_').doc().id,
      friendName: trimmedName,
      kind: 'bad_debt',
      paidBy: 'friend',
      totalAmount: writeOffAmount,
      myShare: 0.0,
      friendShare: 0.0,
      splitMethod: 'exact',
      categoryId: catResult.category.id,
      accountId: '',
      note: reason.isEmpty ? '[Bad Debt]' : '$reason • [Bad Debt]',
      date: DateTime.now().millisecondsSinceEpoch,
      linkedTxId: badDebtTx.id,
    );
    _setSplitEntries(
      [entry, ..._splitEntries]..sort((a, b) => b.date.compareTo(a.date)),
    );
    _sync.enqueueDelta('split_entries', entry.id, 'set', entry.toMap());

    notifyListeners();
    await Future.wait([
      if (catResult.created) LocalStore.upsertCategory(catResult.category),
      LocalStore.upsertTransaction(badDebtTx),
      LocalStore.upsertSplitEntry(entry),
    ]);
    _scheduleSync();
  }

  Future<void> deleteSplitEntry(
    String entryId, {
    bool reverseAccountBalance = true,
    bool deleteLinkedTransaction = true,
  }) async {
    if (!_isSignedIn()) return;
    final idx = _splitEntries.indexWhere((e) => e.id == entryId);
    if (idx == -1) return;
    final target = _splitEntries[idx];

    Account? updatedAcc;
    if (reverseAccountBalance && target.accountId.isNotEmpty) {
      double origDelta = 0.0;
      if (target.kind == 'expense') {
        if (target.paidBy == 'me') {
          origDelta = -target.totalAmount;
        } else if (target.splitMethod == 'full_me') {
          origDelta = target.totalAmount;
        }
      } else if (target.kind == 'settlement') {
        origDelta = target.paidBy == 'friend'
            ? target.totalAmount
            : -target.totalAmount;
      }
      if (origDelta != 0.0) {
        updatedAcc = _adjustAccountBalance(target.accountId, -origDelta);
        if (updatedAcc != null) {
          _sync.enqueueDelta(
            'accounts',
            updatedAcc.id,
            'set',
            updatedAcc.toMap(),
          );
        }
      }
    }

    String? removedTxId;
    final linkedTxId = target.linkedTxId;
    if (deleteLinkedTransaction && linkedTxId != null && linkedTxId.isNotEmpty) {
      if (_removeTransactionById(linkedTxId)) {
        removedTxId = linkedTxId;
        _sync.enqueueDelta('transactions', linkedTxId, 'delete', null);
      }
    }

    _setSplitEntries(_splitEntries.where((e) => e.id != entryId).toList());
    _sync.enqueueDelta('split_entries', entryId, 'delete', null);

    notifyListeners();
    await Future.wait([
      if (updatedAcc != null) LocalStore.upsertAccount(updatedAcc),
      if (removedTxId != null) LocalStore.deleteTransaction(removedTxId),
      LocalStore.deleteSplitEntry(entryId),
    ]);
    _scheduleSync();
  }

  Future<void> deleteFriendAndSplits(String friendKey) async {
    if (!_isSignedIn()) return;
    final key = friendKey.trim().toLowerCase();
    if (key.isEmpty) return;

    final removedSplitIds = _splitEntries
        .where((e) => e.friendKey == key)
        .map((e) => e.id)
        .toList();
    final removedFriendIds = _friends
        .where((f) => f.friendKey == key)
        .map((f) => f.id)
        .toList();

    if (removedSplitIds.isEmpty && removedFriendIds.isEmpty) return;

    _setSplitEntries(
      _splitEntries.where((e) => e.friendKey != key).toList(),
    );
    _setFriends(_friends.where((f) => f.friendKey != key).toList());

    for (final id in removedSplitIds) {
      _sync.enqueueDelta('split_entries', id, 'delete', null);
    }
    for (final id in removedFriendIds) {
      _sync.enqueueDelta('friends', id, 'delete', null);
    }

    notifyListeners();
    await Future.wait([
      for (final id in removedSplitIds) LocalStore.deleteSplitEntry(id),
      for (final id in removedFriendIds) LocalStore.deleteFriend(id),
    ]);
    _scheduleSync();
  }
}
