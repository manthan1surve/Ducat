import 'dart:collection';
import 'package:flutter/foundation.dart';
import '../models/models.dart';
import '../services/local_store.dart';
import '../services/sync_service.dart';

/// Manages monthly budgets (`_budgets`) and memoized [BudgetProgress] views.
class BudgetsController extends ChangeNotifier {
  final SyncService _sync;
  final bool Function() _isSignedIn;
  final VoidCallback _scheduleSync;

  BudgetsController({
    required SyncService sync,
    required bool Function() isSignedIn,
    required VoidCallback scheduleSync,
  })  : _sync = sync,
        _isSignedIn = isSignedIn,
        _scheduleSync = scheduleSync;

  List<BudgetModel> _budgets = const [];
  UnmodifiableListView<BudgetModel> _budgetsView =
      UnmodifiableListView(const []);

  UnmodifiableListView<BudgetModel> get budgets => _budgetsView;

  List<BudgetModel>? _cachedBudgetRef;
  List<TransactionModel>? _cachedBudgetTxRef;
  List<CategoryModel>? _cachedBudgetCatRef;
  int _cachedBudgetMonthKey = -1;
  List<BudgetProgress> _cachedBudgetProgress = const [];

  void _setBudgets(List<BudgetModel> next) {
    _budgets = next;
    _budgetsView = UnmodifiableListView(_budgets);
  }

  /// Replaces the in-memory budget list cleanly and notifies listeners.
  void replaceAll(List<BudgetModel> next, {bool notify = false}) {
    _setBudgets(List<BudgetModel>.from(next));
    if (notify) notifyListeners();
  }

  /// Clears in-memory budgets and cached computation results.
  void clear() {
    _setBudgets(const []);
    _cachedBudgetRef = null;
    _cachedBudgetTxRef = null;
    _cachedBudgetCatRef = null;
    _cachedBudgetMonthKey = -1;
    _cachedBudgetProgress = const [];
  }

  /// Returns memoized monthly budget progress for [month].
  List<BudgetProgress> getProgressForMonth(
    DateTime month, {
    required List<TransactionModel> transactions,
    required List<CategoryModel> categories,
  }) {
    final monthKey = month.year * 100 + month.month;
    if (!identical(_cachedBudgetRef, _budgetsView) ||
        !identical(_cachedBudgetTxRef, transactions) ||
        !identical(_cachedBudgetCatRef, categories) ||
        _cachedBudgetMonthKey != monthKey) {
      _cachedBudgetRef = _budgetsView;
      _cachedBudgetTxRef = transactions;
      _cachedBudgetCatRef = categories;
      _cachedBudgetMonthKey = monthKey;
      _cachedBudgetProgress = BudgetProgress.computeForMonth(
        budgets: _budgetsView,
        transactions: transactions,
        categories: categories,
        month: month,
      );
    }
    return _cachedBudgetProgress;
  }

  /// Returns the overall monthly budget progress for [month], if configured.
  BudgetProgress? getOverallProgress(
    DateTime month, {
    required List<TransactionModel> transactions,
    required List<CategoryModel> categories,
  }) {
    for (final p in getProgressForMonth(
      month,
      transactions: transactions,
      categories: categories,
    )) {
      if (p.budget.isOverall) return p;
    }
    return null;
  }

  Future<void> setBudget(
    String categoryId,
    double monthlyLimit, {
    bool excludeBadDebt = true,
  }) async {
    if (!_isSignedIn()) return;
    final safeId =
        categoryId == '__overall__' ? kOverallBudgetCategoryId : categoryId;
    if (monthlyLimit <= 0) {
      await removeBudget(safeId);
      return;
    }

    final budget = BudgetModel(
      id: safeId,
      categoryId: safeId,
      monthlyLimit: monthlyLimit,
      excludeBadDebt: excludeBadDebt,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );

    final hadLegacyId = _budgets.any((b) => b.id == '__overall__');
    final filtered = _budgets
        .where((b) => b.id != safeId && b.id != '__overall__')
        .toList();
    _setBudgets([budget, ...filtered]);

    notifyListeners();
    await Future.wait([
      if (hadLegacyId) LocalStore.deleteBudget('__overall__'),
      LocalStore.upsertBudget(budget),
    ]);
    _sync.enqueueDelta('budgets', budget.id, 'set', budget.toMap());
    _scheduleSync();
  }

  Future<void> removeBudget(String categoryId) async {
    if (!_isSignedIn()) return;
    final safeId =
        categoryId == '__overall__' ? kOverallBudgetCategoryId : categoryId;
    final hadLegacy = safeId == kOverallBudgetCategoryId &&
        _budgets.any((b) => b.id == '__overall__');
    final existed = _budgets.any((b) => b.id == safeId) || hadLegacy;
    if (!existed) return;

    _setBudgets(
      _budgets
          .where((b) => b.id != safeId && (!hadLegacy || b.id != '__overall__'))
          .toList(),
    );
    notifyListeners();
    await Future.wait([
      LocalStore.deleteBudget(safeId),
      if (hadLegacy) LocalStore.deleteBudget('__overall__'),
    ]);
    _sync.enqueueDelta('budgets', safeId, 'delete', null);
    _scheduleSync();
  }

  /// Drops any budget tied to a deleted [categoryId] and queues a cloud delete.
  /// Returns `true` if a linked budget existed.
  bool removeForDeletedCategory(String categoryId) {
    final hadLinkedBudget = _budgets.any((b) => b.categoryId == categoryId);
    if (!hadLinkedBudget) return false;
    _setBudgets(_budgets.where((b) => b.categoryId != categoryId).toList());
    _sync.enqueueDelta('budgets', categoryId, 'delete', null);
    return true;
  }
}
