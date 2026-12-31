import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io' as dart_io;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/app_logger.dart';
import '../models/models.dart';
import '../services/csv_service.dart';
import '../services/local_store.dart';
import '../services/social_directory_service.dart';
import '../services/sync_service.dart';
import 'budgets_controller.dart';
import 'splits_controller.dart';

/// Root application coordinator exposing read-only unmodifiable ledger views
/// and delegating sync, CSV I/O, social directory, budgets, and 1-on-1 splits
/// to focused service and controller modules.
class AppProvider extends ChangeNotifier {
  AppUser? user;
  bool loading = true;
  bool hasSeenOnboarding = false;
  bool shouldShowFeatureTour = false;
  bool shouldSelectCurrency = false;
  CurrencyModel currency =
      CurrencyModel(code: 'USD', symbol: '\$', name: 'United States Dollar');
  DateTime currentDate = DateTime.now();

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  late final SyncService _sync;
  late final SocialDirectoryService _social;
  late final BudgetsController _budgetsCtrl;
  late final SplitsController _splitsCtrl;

  List<Account> _accounts = const [];
  UnmodifiableListView<Account> _accountsView = UnmodifiableListView(const []);

  List<TransactionModel> _transactions = const [];
  UnmodifiableListView<TransactionModel> _transactionsView =
      UnmodifiableListView(const []);

  List<CategoryModel> _categories = const [];
  UnmodifiableListView<CategoryModel> _categoriesView =
      UnmodifiableListView(const []);

  StreamSubscription? _connectivitySub;
  StreamSubscription? _authSub;
  bool _disposed = false;

  UnmodifiableListView<Account> get accounts => _accountsView;
  UnmodifiableListView<TransactionModel> get transactions => _transactionsView;
  UnmodifiableListView<CategoryModel> get categories => _categoriesView;
  UnmodifiableListView<DebtModel> get debts => _splitsCtrl.debts;
  UnmodifiableListView<SplitEntryModel> get splitEntries =>
      _splitsCtrl.splitEntries;
  UnmodifiableListView<BudgetModel> get budgets => _budgetsCtrl.budgets;
  UnmodifiableListView<FriendModel> get friends => _splitsCtrl.friends;

  List<FriendSplitSummary> get friendSplitSummaries =>
      _splitsCtrl.friendSplitSummaries;
  int get unsettledSplitsCount => _splitsCtrl.unsettledSplitsCount;
  List<FriendModel> get allSplitFriendChoices =>
      _splitsCtrl.allSplitFriendChoices;

  bool get isSynced => _sync.isSynced;
  static RegExp get usernameRegex => SocialDirectoryService.usernameRegex;

  AppProvider() {
    _sync = SyncService(db: _db, onStateChanged: _safeNotify);
    _social = SocialDirectoryService(_db);
    _budgetsCtrl = BudgetsController(
      sync: _sync,
      isSignedIn: () => user != null,
      scheduleSync: _scheduleSyncToCloud,
    )..addListener(_safeNotify);
    _splitsCtrl = SplitsController(
      db: _db,
      sync: _sync,
      isSignedIn: () => user != null,
      scheduleSync: _scheduleSyncToCloud,
      adjustAccountBalance: _adjustAccountBalance,
      getDefaultAccountId: () =>
          _accounts.isNotEmpty ? _accounts.first.id : '',
      getOrCreateBadDebtCategory: _getOrCreateBadDebtCategory,
      insertExpenseTransaction: _insertExpenseTransaction,
      removeTransactionById: _removeTransactionById,
    )..addListener(_safeNotify);
    _init();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  void _setAccounts(List<Account> next) {
    _accounts = next;
    _accountsView = UnmodifiableListView(_accounts);
  }

  void _setTransactions(List<TransactionModel> next) {
    _transactions = next;
    _transactionsView = UnmodifiableListView(_transactions);
  }

  void _setCategories(List<CategoryModel> next) {
    _categories = next;
    _categoriesView = UnmodifiableListView(_categories);
  }

  void _clearLedgerInMemory() {
    _setAccounts(const []);
    _setTransactions(const []);
    _setCategories(const []);
    _splitsCtrl.clear();
    _budgetsCtrl.clear();
    _sync.clearInMemory();
  }

  // ── Callbacks shared with SplitsController ────────────────────────────────

  Account? _adjustAccountBalance(String accountId, double delta) {
    final idx = _accounts.indexWhere((a) => a.id == accountId);
    if (idx == -1) return null;
    final acc = _accounts[idx];
    final updated = Account(
      id: acc.id,
      name: acc.name,
      balance: acc.balance + delta,
      createdAt: acc.createdAt,
      position: acc.position,
    );
    _setAccounts(List<Account>.from(_accounts)..[idx] = updated);
    return updated;
  }

  ({CategoryModel category, bool created}) _getOrCreateBadDebtCategory() {
    for (final c in _categories) {
      final normalized = c.name.trim().toLowerCase();
      if (c.type == 'expense' &&
          (normalized == 'bad debt' || normalized == 'bad debts')) {
        return (category: c, created: false);
      }
    }
    final created = CategoryModel(
      id: _db.collection('_').doc().id,
      name: 'Bad Debt',
      icon: '💸',
      type: 'expense',
    );
    _setCategories([..._categories, created]);
    return (category: created, created: true);
  }

  TransactionModel _insertExpenseTransaction({
    required double amount,
    required String categoryId,
    required String accountId,
    required String note,
    required int date,
  }) {
    final tx = TransactionModel(
      id: _db.collection('_').doc().id,
      amount: amount,
      type: 'expense',
      categoryId: categoryId,
      accountId: accountId,
      note: note,
      date: date,
    );
    _setTransactions(
      [tx, ..._transactions]..sort((a, b) => b.date.compareTo(a.date)),
    );
    return tx;
  }

  bool _removeTransactionById(String txId) {
    final existed = _transactions.any((t) => t.id == txId);
    if (!existed) return false;
    _setTransactions(_transactions.where((t) => t.id != txId).toList());
    return true;
  }

  // ── Lifecycle & Auth Hydration ────────────────────────────────────────────

  Future<void> _init() async {
    _db.settings = const Settings(persistenceEnabled: false);

    final fontPreloadFuture = Future(() async {
      try {
        await GoogleFonts.pendingFonts([
          GoogleFonts.castoro(),
          GoogleFonts.inter(),
        ]).timeout(const Duration(milliseconds: 200), onTimeout: () => []);
      } catch (_) {}
    });

    final localHydrationFuture = Future(() async {
      await _sync.hydrate();
      await _loadCurrency();
      await _loadOnboardingStatus();
    });

    await Future.wait([fontPreloadFuture, localHydrationFuture]);

    _connectivitySub = Connectivity()
        .onConnectivityChanged
        .listen((List<ConnectivityResult> results) async {
      if (results.any((r) => r != ConnectivityResult.none)) {
        await _sync.handleConnectivityRestored(
          getUid: () => user?.uid,
          pushFull: _pushSnapshotForUid,
        );
      }
    });

    _authSub = _auth.authStateChanges().listen((User? firebaseUser) async {
      if (firebaseUser != null) {
        final prefs = await SharedPreferences.getInstance();
        final rawPhotoPath =
            prefs.getString('profile_photo_${firebaseUser.uid}');
        String? photoPath = rawPhotoPath;
        if (rawPhotoPath != null &&
            !dart_io.File(rawPhotoPath).existsSync()) {
          await prefs.remove('profile_photo_${firebaseUser.uid}');
          photoPath = null;
        }
        final name = prefs.getString('profile_name_${firebaseUser.uid}');
        final username =
            prefs.getString('profile_username_${firebaseUser.uid}');
        shouldShowFeatureTour =
            !(prefs.getBool('has_seen_feature_tour_${firebaseUser.uid}') ??
                false);
        user = AppUser(
          uid: firebaseUser.uid,
          email: firebaseUser.email ?? '',
          photoPath: photoPath,
          name: name,
          username: username,
        );
        if (photoPath == null) {
          _restorePhotoFromFirestore(firebaseUser.uid);
        }
        await _fetchUserData();
      } else {
        user = null;
        shouldShowFeatureTour = false;
        shouldSelectCurrency = false;
        _clearLedgerInMemory();
        loading = false;
        _safeNotify();
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _connectivitySub?.cancel();
    _authSub?.cancel();
    _budgetsCtrl.removeListener(_safeNotify);
    _splitsCtrl.removeListener(_safeNotify);
    _budgetsCtrl.dispose();
    _splitsCtrl.dispose();
    _sync.dispose();
    super.dispose();
  }

  // ── Onboarding, Currency & Navigation Date ────────────────────────────────

  Future<void> _loadOnboardingStatus() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      hasSeenOnboarding = prefs.getBool('has_seen_onboarding') ?? false;
      _safeNotify();
    } catch (e) {
      AppLogger.log('AppProvider', 'Failed to load onboarding status: $e');
    }
  }

  Future<void> completeOnboarding() async {
    hasSeenOnboarding = true;
    _safeNotify();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('has_seen_onboarding', true);
    } catch (e) {
      AppLogger.log('AppProvider', 'Failed to save onboarding status: $e');
    }
  }

  Future<void> completeFeatureTour() async {
    shouldShowFeatureTour = false;
    _safeNotify();
    final uid = user?.uid;
    if (uid == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('has_seen_feature_tour_$uid', true);
    } catch (e) {
      AppLogger.log('AppProvider', 'Failed to save feature tour status', error: e);
    }
  }

  Future<void> replayFeatureTour() async {
    if (user == null) return;
    shouldShowFeatureTour = true;
    _safeNotify();
  }

  Future<void> completeCurrencySelection(CurrencyModel newCurrency) async {
    shouldSelectCurrency = false;
    await updateCurrency(newCurrency);
    final uid = user?.uid;
    if (uid == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('currency_selected_$uid', true);
    } catch (e) {
      AppLogger.log('AppProvider', 'Failed to save currency selection flag', error: e);
    }
  }

  Future<void> _loadCurrency() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedCurrency = prefs.getString('user_currency');
      if (savedCurrency != null) {
        final decoded = CurrencyModel.fromMap(json.decode(savedCurrency));
        const fixedSymbols = {
          'INR': '₹',
          'GBP': '£',
          'EUR': '€',
          'JPY': '¥',
          'AED': 'د.إ',
        };
        final correctedSymbol = fixedSymbols[decoded.code] ?? decoded.symbol;
        currency = CurrencyModel(
          code: decoded.code,
          symbol: correctedSymbol,
          name: decoded.name,
        );
        _safeNotify();
      }
    } catch (e) {
      AppLogger.log('AppProvider', 'Failed to load currency: $e');
    }
  }

  Future<void> updateCurrency(CurrencyModel newCurrency) async {
    final uid = user?.uid;
    currency = newCurrency;
    _safeNotify();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('user_currency', json.encode(newCurrency.toMap()));
      if (uid != null) {
        await _db.collection('users').doc(uid).set({
          'currency': newCurrency.toMap(),
        }, SetOptions(merge: true));
      }
    } catch (e) {
      AppLogger.log('AppProvider', 'Failed to save currency', error: e);
    }
  }

  void setCurrentDate(DateTime date) {
    currentDate = date;
    _safeNotify();
  }

  // ── Social Directory Delegation ───────────────────────────────────────────

  Future<String?> claimUsername(String rawUsername) async {
    final u = user;
    if (u == null) return 'Please sign in first.';
    return _social.claimUsername(
      user: u,
      rawUsername: rawUsername,
      onUsernameResolved: (resolved) {
        final active = user;
        if (active == null || active.uid != u.uid) return;
        user = AppUser(
          uid: active.uid,
          email: active.email,
          photoPath: active.photoPath,
          name: active.name,
          username: resolved,
        );
        _safeNotify();
      },
    );
  }

  Future<void> _publishPublicProfile() async {
    final u = user;
    if (u == null) return;
    await _social.publishPublicProfile(
      user: u,
      onUsernameResolved: (resolved) {
        final active = user;
        if (active == null || active.uid != u.uid) return;
        user = AppUser(
          uid: active.uid,
          email: active.email,
          photoPath: active.photoPath,
          name: active.name,
          username: resolved,
        );
        _safeNotify();
      },
    );
  }

  Future<List<FriendModel>> searchAppUsers(String rawQuery) async {
    final u = user;
    if (u == null) return const [];
    return _social.searchAppUsers(currentUid: u.uid, rawQuery: rawQuery);
  }

  Future<FriendModel?> followAppUser(FriendModel profile) =>
      _splitsCtrl.followAppUser(profile);

  Future<FriendModel?> addManualFriend(String name) =>
      _splitsCtrl.addManualFriend(name);

  Future<void> removeFriend(String id) => _splitsCtrl.removeFriend(id);

  // ── Cloud Sync & Data Restoration ─────────────────────────────────────────

  void _scheduleSyncToCloud() {
    _sync.scheduleSync(
      getUid: () => user?.uid,
      pushFull: _pushSnapshotForUid,
    );
  }

  Future<void> syncOnline() async {
    final uid = user?.uid;
    if (uid == null) return;
    await _sync.syncOnline(uid: uid, pushFull: _pushSnapshotForUid);
  }

  Future<void> _pushSnapshotForUid(String uid) {
    return _sync.pushFullSnapshot(
      uid: uid,
      accounts: _accounts,
      transactions: _transactions,
      categories: _categories,
      debts: _splitsCtrl.debts,
      splitEntries: _splitsCtrl.splitEntries,
      budgets: _budgetsCtrl.budgets,
      friends: _splitsCtrl.friends,
    );
  }

  Future<void> refreshData() => _fetchUserData();

  Future<void> _fetchUserData() async {
    if (user == null) return;

    final accountsFut = LocalStore.loadAccounts();
    final txFut = LocalStore.loadTransactions();
    final categoriesFut = LocalStore.loadCategories();
    final debtsFut = LocalStore.loadDebts();
    final splitsFut = LocalStore.loadSplitEntries();
    final budgetsFut = LocalStore.loadBudgets();
    final friendsFut = LocalStore.loadFriends();
    await Future.wait([
      accountsFut,
      txFut,
      categoriesFut,
      debtsFut,
      splitsFut,
      budgetsFut,
      friendsFut,
    ]);

    final localAccounts = await accountsFut;
    final localTransactions = await txFut;
    final localCategories = await categoriesFut;
    final localDebts = await debtsFut;
    final localSplits = await splitsFut;
    final localBudgets = await budgetsFut;
    final localFriends = await friendsFut;

    final hasCachedData = localAccounts.isNotEmpty ||
        localTransactions.isNotEmpty ||
        localCategories.isNotEmpty ||
        localDebts.isNotEmpty ||
        localSplits.isNotEmpty ||
        localBudgets.isNotEmpty ||
        localFriends.isNotEmpty;

    if (hasCachedData) {
      _setAccounts(_sortedAccounts(localAccounts));
      _setTransactions(localTransactions);
      _setCategories(localCategories);
      _splitsCtrl.replaceAll(
        debts: localDebts,
        splitEntries: localSplits,
        friends: localFriends,
      );
      _budgetsCtrl.replaceAll(localBudgets);
      await _splitsCtrl.migrateDebtsToSplitsIfNeeded();
      loading = false;
      _safeNotify();
      unawaited(_publishPublicProfile());
    } else {
      loading = true;
      _safeNotify();
      try {
        await _restoreFromCloud();
      } catch (e) {
        AppLogger.log('AppProvider', 'Auto-restore failed', error: e);
        loading = false;
        _safeNotify();
      }
    }
  }

  Future<void> _restoreFromCloud() async {
    final uid = user?.uid;
    if (uid == null) return;
    loading = true;
    _safeNotify();
    try {
      final userRef = _db.collection('users').doc(uid);
      final accountsRef = userRef.collection('accounts');
      final transRef = userRef.collection('transactions');
      final categoriesRef = userRef.collection('categories');
      final debtsRef = userRef.collection('debts');
      final splitsRef = userRef.collection('split_entries');
      final budgetsRef = userRef.collection('budgets');
      final friendsRef = userRef.collection('friends');

      final prefs = await SharedPreferences.getInstance();
      final userDoc =
          await userRef.get().timeout(const Duration(seconds: 15));
      final userData = userDoc.data();
      final hasCloudCurrency =
          userDoc.exists && userData != null && userData.containsKey('currency');
      final hasCloudStarterSeeded =
          userDoc.exists && userData?['starterSeeded'] == true;
      final cloudUsername = (userData?['username'] ?? '').toString().trim();
      if (cloudUsername.isNotEmpty) {
        await prefs.setString('profile_username_$uid', cloudUsername);
        final activeUser = user;
        if (activeUser == null || activeUser.uid != uid) return;
        user = AppUser(
          uid: uid,
          email: activeUser.email,
          photoPath: activeUser.photoPath,
          name: activeUser.name,
          username: cloudUsername,
        );
      }
      if (hasCloudCurrency) {
        final decoded = CurrencyModel.fromMap(userData['currency']);
        const fixedSymbols = {
          'INR': '₹',
          'GBP': '£',
          'EUR': '€',
          'JPY': '¥',
          'AED': 'د.إ',
        };
        final correctedSymbol = fixedSymbols[decoded.code] ?? decoded.symbol;
        currency = CurrencyModel(
          code: decoded.code,
          symbol: correctedSymbol,
          name: decoded.name,
        );
        await prefs.setString('user_currency', json.encode(currency.toMap()));
        await prefs.setBool('currency_selected_$uid', true);
        shouldSelectCurrency = false;
      }

      final accountsSnap =
          await accountsRef.get().timeout(const Duration(seconds: 15));
      final results = await Future.wait([
        transRef.orderBy('date', descending: true).limit(2000).get(),
        categoriesRef.get(),
        debtsRef.get(),
        splitsRef.get(),
        budgetsRef.get(),
        friendsRef.get(),
      ]).timeout(const Duration(seconds: 15));

      final transSnap = results[0];
      final catSnap = results[1];
      final debtsSnap = results[2];
      final splitsSnap = results[3];
      final budgetsSnap = results[4];
      final friendsSnap = results[5];

      final hasAnyCloudData = accountsSnap.docs.isNotEmpty ||
          transSnap.docs.isNotEmpty ||
          catSnap.docs.isNotEmpty ||
          debtsSnap.docs.isNotEmpty ||
          splitsSnap.docs.isNotEmpty ||
          budgetsSnap.docs.isNotEmpty ||
          friendsSnap.docs.isNotEmpty;

      if (!hasCloudCurrency) {
        final alreadySelected = prefs.getBool('currency_selected_$uid') ?? false;
        shouldSelectCurrency = !hasAnyCloudData && !alreadySelected;
      }

      _setAccounts(
        _sortedAccounts(
          accountsSnap.docs.map((d) => Account.fromMap(d.id, d.data())).toList(),
        ),
      );
      _setTransactions(
        transSnap.docs
            .map((d) => TransactionModel.fromMap(d.id, d.data()))
            .toList(),
      );
      _setCategories(
        catSnap.docs.map((d) => CategoryModel.fromMap(d.id, d.data())).toList(),
      );
      _splitsCtrl.replaceAll(
        debts: debtsSnap.docs
            .map((d) => DebtModel.fromMap(d.id, d.data()))
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date)),
        splitEntries: splitsSnap.docs
            .map((d) => SplitEntryModel.fromMap(d.id, d.data()))
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date)),
        friends: friendsSnap.docs
            .map((d) => FriendModel.fromMap(d.id, d.data()))
            .toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
      );
      _budgetsCtrl.replaceAll(
        budgetsSnap.docs
            .map((d) => BudgetModel.fromMap(d.id, d.data()))
            .toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)),
      );

      await _splitsCtrl.migrateDebtsToSplitsIfNeeded();
      unawaited(_publishPublicProfile());

      final alreadySeededLocally =
          prefs.getBool('starter_seeded_$uid') ?? false;
      if (!hasAnyCloudData && !hasCloudStarterSeeded && !alreadySeededLocally) {
        await _seedStarterData(uid, prefs);
      } else if (hasAnyCloudData && !alreadySeededLocally) {
        await prefs.setBool('starter_seeded_$uid', true);
      }

      loading = false;
      await _saveAllToLocal();
      await LocalStore.setLastSyncedAt(DateTime.now());
      _safeNotify();
    } catch (e) {
      AppLogger.log('AppProvider', 'Firestore restore error', error: e);
      loading = false;
      _safeNotify();
      rethrow;
    }
  }

  Future<void> _seedStarterData(String uid, SharedPreferences prefs) async {
    final seed = buildStarterData(nextId: () => _db.collection('_').doc().id);
    _setAccounts(_sortedAccounts(seed.accounts));
    _setCategories(seed.categories);

    for (final acc in seed.accounts) {
      _sync.enqueueDelta('accounts', acc.id, 'set', acc.toMap());
    }
    for (final cat in seed.categories) {
      _sync.enqueueDelta('categories', cat.id, 'set', cat.toMap());
    }
    await prefs.setBool('starter_seeded_$uid', true);
    try {
      await _db.collection('users').doc(uid).set(
        {'starterSeeded': true},
        SetOptions(merge: true),
      );
    } catch (e) {
      AppLogger.log(
        'AppProvider',
        'Failed to mark starterSeeded in Firestore',
        error: e,
      );
    }
    _scheduleSyncToCloud();
  }

  static List<Account> _sortedAccounts(List<Account> input) {
    final copy = List<Account>.from(input);
    copy.sort((a, b) {
      final cmp = a.position.compareTo(b.position);
      return cmp != 0 ? cmp : a.createdAt.compareTo(b.createdAt);
    });
    return copy;
  }

  Future<void> _saveAllToLocal() async {
    await Future.wait([
      LocalStore.saveAccounts(_accounts),
      LocalStore.saveTransactions(_transactions),
      LocalStore.saveCategories(_categories),
      LocalStore.saveDebts(_splitsCtrl.debts),
      LocalStore.saveSplitEntries(_splitsCtrl.splitEntries),
      LocalStore.saveBudgets(_budgetsCtrl.budgets),
      LocalStore.saveFriends(_splitsCtrl.friends),
    ]);
  }

  // ── Accounts, Transactions & Categories CRUD ──────────────────────────────

  Future<void> updateAccountsOrder(List<Account> reorderedList) async {
    if (user == null) return;
    final updated = <Account>[
      for (int i = 0; i < reorderedList.length; i++)
        Account(
          id: reorderedList[i].id,
          name: reorderedList[i].name,
          balance: reorderedList[i].balance,
          createdAt: reorderedList[i].createdAt,
          position: i,
        ),
    ];
    _setAccounts(updated);
    for (final a in updated) {
      _sync.enqueueDelta('accounts', a.id, 'set', a.toMap());
    }
    _safeNotify();
    await LocalStore.upsertAccounts(updated);
    _scheduleSyncToCloud();
  }

  void _applyTransactionToAccounts(TransactionModel tx, {bool reverse = false}) {
    final sign = reverse ? -1.0 : 1.0;
    _setAccounts(
      _accounts.map((a) {
        if (tx.type == 'transfer') {
          if (a.id == tx.accountId) {
            return Account(
              id: a.id,
              name: a.name,
              balance: a.balance - sign * tx.amount,
              createdAt: a.createdAt,
              position: a.position,
            );
          }
          if (a.id == tx.toAccountId) {
            return Account(
              id: a.id,
              name: a.name,
              balance: a.balance + sign * tx.amount,
              createdAt: a.createdAt,
              position: a.position,
            );
          }
        } else if (a.id == tx.accountId) {
          final delta =
              tx.type == 'income' ? sign * tx.amount : -sign * tx.amount;
          return Account(
            id: a.id,
            name: a.name,
            balance: a.balance + delta,
            createdAt: a.createdAt,
            position: a.position,
          );
        }
        return a;
      }).toList(),
    );
  }

  List<Account> _affectedAccountsForTx(
    TransactionModel tx, {
    TransactionModel? oldTx,
  }) {
    return _accounts
        .where(
          (a) =>
              a.id == tx.accountId ||
              (tx.type == 'transfer' && a.id == tx.toAccountId) ||
              (oldTx != null &&
                  (a.id == oldTx.accountId ||
                      (oldTx.type == 'transfer' && a.id == oldTx.toAccountId))),
        )
        .toList();
  }

  Future<void> addTransaction(TransactionModel transaction) async {
    if (user == null) return;
    final tx = TransactionModel(
      id: _db.collection('_').doc().id,
      amount: transaction.amount,
      type: transaction.type,
      categoryId: transaction.categoryId,
      accountId: transaction.accountId,
      toAccountId: transaction.toAccountId,
      note: transaction.note,
      date: transaction.date,
    );
    _setTransactions([tx, ..._transactions]);
    _applyTransactionToAccounts(tx);
    _safeNotify();

    final changedAccounts = _affectedAccountsForTx(tx);
    await Future.wait([
      LocalStore.upsertTransaction(tx),
      if (changedAccounts.isNotEmpty) LocalStore.upsertAccounts(changedAccounts),
    ]);
    _sync.enqueueDelta('transactions', tx.id, 'set', tx.toMap());
    for (final a in changedAccounts) {
      _sync.enqueueDelta('accounts', a.id, 'set', a.toMap());
    }
    _scheduleSyncToCloud();
  }

  Future<void> deleteTransaction(TransactionModel transaction) async {
    if (user == null) return;
    _setTransactions(
      _transactions.where((t) => t.id != transaction.id).toList(),
    );
    _applyTransactionToAccounts(transaction, reverse: true);
    _safeNotify();

    final changedAccounts = _affectedAccountsForTx(transaction);
    await Future.wait([
      LocalStore.deleteTransaction(transaction.id),
      if (changedAccounts.isNotEmpty) LocalStore.upsertAccounts(changedAccounts),
    ]);
    _sync.enqueueDelta('transactions', transaction.id, 'delete', null);
    for (final a in changedAccounts) {
      _sync.enqueueDelta('accounts', a.id, 'set', a.toMap());
    }
    _scheduleSyncToCloud();
  }

  Future<void> updateTransaction(
    TransactionModel oldTx,
    TransactionModel newTx,
  ) async {
    if (user == null) return;
    _applyTransactionToAccounts(oldTx, reverse: true);
    _applyTransactionToAccounts(newTx);
    _setTransactions(
      _transactions.map((t) => t.id == oldTx.id ? newTx : t).toList(),
    );
    _safeNotify();

    final changedAccounts = _affectedAccountsForTx(newTx, oldTx: oldTx);
    await Future.wait([
      LocalStore.upsertTransaction(newTx),
      if (changedAccounts.isNotEmpty) LocalStore.upsertAccounts(changedAccounts),
    ]);
    _sync.enqueueDelta('transactions', newTx.id, 'set', newTx.toMap());
    for (final a in changedAccounts) {
      _sync.enqueueDelta('accounts', a.id, 'set', a.toMap());
    }
    _scheduleSyncToCloud();
  }

  Future<void> addAccount(String name, double balance) async {
    if (user == null) return;
    final acc = Account(
      id: _db.collection('_').doc().id,
      name: name,
      balance: balance,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      position: _accounts.length,
    );
    _setAccounts([..._accounts, acc]);
    _safeNotify();
    await LocalStore.upsertAccount(acc);
    _sync.enqueueDelta('accounts', acc.id, 'set', acc.toMap());
    _scheduleSyncToCloud();
  }

  Future<void> updateAccount(String id, String name, double balance) async {
    if (user == null) return;
    final idx = _accounts.indexWhere((a) => a.id == id);
    if (idx == -1) return;
    final existing = _accounts[idx];
    final updated = Account(
      id: existing.id,
      name: name,
      balance: balance,
      createdAt: existing.createdAt,
      position: existing.position,
    );
    _setAccounts(List<Account>.from(_accounts)..[idx] = updated);
    _safeNotify();
    await LocalStore.upsertAccount(updated);
    _sync.enqueueDelta('accounts', updated.id, 'set', updated.toMap());
    _scheduleSyncToCloud();
  }

  ({int transactions, int splits}) countAccountReferences(String accountId) {
    int txCount = 0;
    for (final t in _transactions) {
      if (t.accountId == accountId || t.toAccountId == accountId) txCount++;
    }
    int splitCount = 0;
    for (final s in _splitsCtrl.splitEntries) {
      if (s.accountId == accountId) splitCount++;
    }
    return (transactions: txCount, splits: splitCount);
  }

  Future<void> deleteAccount(String id) async {
    if (user == null) return;
    _setAccounts(_accounts.where((a) => a.id != id).toList());
    _safeNotify();
    await LocalStore.deleteAccount(id);
    _sync.enqueueDelta('accounts', id, 'delete', null);
    _scheduleSyncToCloud();
  }

  Future<void> addCategory(String name, String icon, String type) async {
    if (user == null) return;
    final cat = CategoryModel(
      id: _db.collection('_').doc().id,
      name: name,
      icon: icon,
      type: type,
    );
    _setCategories([..._categories, cat]);
    _safeNotify();
    await LocalStore.upsertCategory(cat);
    _sync.enqueueDelta('categories', cat.id, 'set', cat.toMap());
    _scheduleSyncToCloud();
  }

  Future<void> updateCategory(
    String id,
    String name,
    String icon,
    String type,
  ) async {
    if (user == null) return;
    final idx = _categories.indexWhere((c) => c.id == id);
    if (idx == -1) return;
    final updated = CategoryModel(id: id, name: name, icon: icon, type: type);
    _setCategories(List<CategoryModel>.from(_categories)..[idx] = updated);
    _safeNotify();
    await LocalStore.upsertCategory(updated);
    _sync.enqueueDelta('categories', updated.id, 'set', updated.toMap());
    _scheduleSyncToCloud();
  }

  Future<void> deleteCategory(String id) async {
    if (user == null) return;
    _setCategories(_categories.where((c) => c.id != id).toList());
    final hadLinkedBudget = _budgetsCtrl.removeForDeletedCategory(id);
    _safeNotify();
    await Future.wait([
      LocalStore.deleteCategory(id),
      if (hadLinkedBudget) LocalStore.deleteBudget(id),
    ]);
    _sync.enqueueDelta('categories', id, 'delete', null);
    _scheduleSyncToCloud();
  }

  // ── Monthly Budgets Delegation ────────────────────────────────────────────

  List<BudgetProgress> getBudgetsProgressForMonth(DateTime month) =>
      _budgetsCtrl.getProgressForMonth(
        month,
        transactions: _transactionsView,
        categories: _categoriesView,
      );

  BudgetProgress? getOverallBudgetProgress(DateTime month) =>
      _budgetsCtrl.getOverallProgress(
        month,
        transactions: _transactionsView,
        categories: _categoriesView,
      );

  Future<void> setBudget(
    String categoryId,
    double monthlyLimit, {
    bool excludeBadDebt = true,
  }) =>
      _budgetsCtrl.setBudget(
        categoryId,
        monthlyLimit,
        excludeBadDebt: excludeBadDebt,
      );

  Future<void> removeBudget(String categoryId) =>
      _budgetsCtrl.removeBudget(categoryId);

  // ── Lent/Borrowed & 1-on-1 Splits Delegation ──────────────────────────────

  Future<void> addDebt({
    required String personName,
    required double amount,
    required String type,
    String accountId = '',
    String note = '',
    int? dueDate,
    bool adjustAccountBalance = false,
  }) =>
      _splitsCtrl.addDebt(
        personName: personName,
        amount: amount,
        type: type,
        accountId: accountId,
        note: note,
        dueDate: dueDate,
        adjustAccountBalance: adjustAccountBalance,
      );

  Future<void> recordDebtPayment(
    String debtId,
    double paymentAmount, {
    String? accountId,
    bool adjustAccountBalance = false,
  }) =>
      _splitsCtrl.recordDebtPayment(
        debtId,
        paymentAmount,
        accountId: accountId,
        adjustAccountBalance: adjustAccountBalance,
      );

  Future<void> deleteDebt(String debtId) => _splitsCtrl.deleteDebt(debtId);

  Future<void> writeOffBadDebt(String debtId) =>
      _splitsCtrl.writeOffBadDebt(debtId);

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
  }) =>
      _splitsCtrl.addSplitExpense(
        friendName: friendName,
        paidBy: paidBy,
        totalAmount: totalAmount,
        myShare: myShare,
        friendShare: friendShare,
        splitMethod: splitMethod,
        categoryId: categoryId,
        accountId: accountId,
        note: note,
        date: date,
        dueDate: dueDate,
        updateAccountBalance: updateAccountBalance,
        logPersonalShareAsExpense: logPersonalShareAsExpense,
      );

  Future<void> settleUpWithFriend({
    required String friendName,
    required double amount,
    required String paidBy,
    String accountId = '',
    String note = '',
    bool updateAccountBalance = true,
  }) =>
      _splitsCtrl.settleUpWithFriend(
        friendName: friendName,
        amount: amount,
        paidBy: paidBy,
        accountId: accountId,
        note: note,
        updateAccountBalance: updateAccountBalance,
      );

  Future<void> writeOffSplitBadDebt({
    required String friendName,
    required double amount,
    String accountId = '',
    String note = '',
  }) =>
      _splitsCtrl.writeOffSplitBadDebt(
        friendName: friendName,
        amount: amount,
        accountId: accountId,
        note: note,
      );

  Future<void> deleteSplitEntry(
    String entryId, {
    bool reverseAccountBalance = true,
    bool deleteLinkedTransaction = true,
  }) =>
      _splitsCtrl.deleteSplitEntry(
        entryId,
        reverseAccountBalance: reverseAccountBalance,
        deleteLinkedTransaction: deleteLinkedTransaction,
      );

  Future<void> deleteFriendAndSplits(String friendKey) =>
      _splitsCtrl.deleteFriendAndSplits(friendKey);

  // ── Authentication & Account Lifecycle ────────────────────────────────────

  Future<void> signInWithGoogle() async {
    try {
      final GoogleSignInAccount? googleUser = await GoogleSignIn().signIn();
      if (googleUser == null) return;
      final GoogleSignInAuthentication googleAuth =
          await googleUser.authentication;
      final OAuthCredential credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );
      await _auth.signInWithCredential(credential);
    } catch (e) {
      AppLogger.log('AppProvider', 'Google Sign-In Error', error: e);
      rethrow;
    }
  }

  Future<void> signInWithEmailAndPassword(String email, String password) async {
    try {
      await _auth.signInWithEmailAndPassword(email: email, password: password);
    } catch (e) {
      AppLogger.log('AppProvider', 'Email Sign-In Error', error: e);
      rethrow;
    }
  }

  Future<void> signUpWithEmailAndPassword(String email, String password) async {
    try {
      await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
    } catch (e) {
      AppLogger.log('AppProvider', 'Email Sign-Up Error', error: e);
      rethrow;
    }
  }

  Future<void> exportTransactionsCSV({DateTime? startDate, DateTime? endDate}) {
    if (user == null) return Future.value();
    return CsvService.exportTransactionsCsv(
      transactions: _transactions,
      categories: _categories,
      accounts: _accounts,
      startDate: startDate,
      endDate: endDate,
    );
  }

  Future<int> importTransactionsCSV({
    Future<bool?> Function()? onStartImport,
    void Function(int current, int total)? onProgress,
  }) async {
    final uid = user?.uid;
    if (uid == null) return 0;

    final outcome = await CsvService.importTransactionsCsv(
      db: _db,
      uid: uid,
      existingAccounts: _accounts,
      existingCategories: _categories,
      onStartImport: onStartImport,
      onProgress: onProgress,
      onClearedForOverwrite: () {
        _setTransactions(const []);
        _setAccounts(const []);
        _setCategories(const []);
        _safeNotify();
      },
    );

    if (outcome.importedCount > 0) {
      _setAccounts(_sortedAccounts(outcome.updatedAccounts));
      _setCategories(outcome.updatedCategories);
      final nextTx = outcome.overwrite
          ? outcome.importedTransactions
          : ([...outcome.importedTransactions, ..._transactions]
            ..sort((a, b) => b.date.compareTo(a.date)));
      _setTransactions(nextTx);
      _safeNotify();
      await Future.wait([
        LocalStore.saveAccounts(_accounts),
        LocalStore.saveCategories(_categories),
        LocalStore.saveTransactions(_transactions),
      ]);
    }
    return outcome.importedCount;
  }

  Future<void> clearAllData() async {
    final uid = user?.uid;
    if (uid == null) return;

    loading = true;
    _safeNotify();

    try {
      final userRef = _db.collection('users').doc(uid);
      final collections = [
        'accounts',
        'transactions',
        'categories',
        'debts',
        'split_entries',
        'budgets',
        'friends',
      ];

      WriteBatch delBatch = _db.batch();
      int delCount = 0;

      for (final col in collections) {
        final snap = await userRef.collection(col).get();
        for (final doc in snap.docs) {
          delBatch.delete(doc.reference);
          if (++delCount >= 400) {
            await delBatch.commit();
            delBatch = _db.batch();
            delCount = 0;
          }
        }
      }
      if (delCount > 0) await delBatch.commit();

      await LocalStore.clearAll();
      _clearLedgerInMemory();
    } catch (e) {
      AppLogger.log('AppProvider', 'Error clearing data', error: e);
    } finally {
      loading = false;
      _safeNotify();
    }
  }

  Future<void> logout() async {
    final previousUid = user?.uid;
    try {
      loading = true;
      _safeNotify();
      _sync.cancelDebounce();
      if (previousUid != null) {
        try {
          await _pushSnapshotForUid(previousUid);
          AppLogger.log('AppProvider', 'Pre-logout sync completed.');
        } catch (e) {
          AppLogger.log(
            'AppProvider',
            'Pre-logout sync failed (continuing logout)',
            error: e,
          );
        }
      }
    } finally {
      loading = false;
      _clearLedgerInMemory();
      if (previousUid != null) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove('has_seen_feature_tour_$previousUid');
        } catch (_) {}
      }
      await LocalStore.clearAll();
      try {
        await GoogleSignIn().signOut();
      } catch (e) {
        AppLogger.log('AppProvider', 'Google Sign-Out Error', error: e);
      }
      await _auth.signOut();
    }
  }

  // ── Profile Photo & Name ──────────────────────────────────────────────────

  Future<void> _restorePhotoFromFirestore(String uid) async {
    try {
      final doc = await _db
          .collection('users')
          .doc(uid)
          .get()
          .timeout(const Duration(seconds: 12));
      final current = user;
      if (current == null || current.uid != uid) return;
      final rawPhoto = doc.data()?['photoBase64'];
      if (rawPhoto is! String || rawPhoto.isEmpty) return;

      Uint8List bytes;
      try {
        bytes = base64Decode(rawPhoto);
      } on FormatException {
        AppLogger.log(
          'AppProvider',
          'Profile photo data corrupted in Firestore — skipping restore.',
        );
        return;
      }

      final dir = await getApplicationDocumentsDirectory();
      final filePath = '${dir.path}/profile_photo_$uid.jpg';
      await dart_io.File(filePath).writeAsBytes(bytes);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('profile_photo_$uid', filePath);
      final latest = user;
      if (latest == null || latest.uid != uid) return;
      user = AppUser(
        uid: uid,
        email: latest.email,
        photoPath: filePath,
        name: latest.name,
        username: latest.username,
      );
      _safeNotify();
    } catch (e) {
      AppLogger.log(
        'AppProvider',
        'Error restoring photo from Firestore',
        error: e,
      );
    }
  }

  Future<void> pickProfilePhoto() async {
    final active = user;
    if (active == null) return;
    final uid = active.uid;
    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 70,
        maxWidth: 512,
        maxHeight: 512,
      );
      if (pickedFile != null) {
        final dir = await getApplicationDocumentsDirectory();
        final destPath = '${dir.path}/profile_photo_$uid.jpg';
        final destFile = await dart_io.File(pickedFile.path).copy(destPath);

        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('profile_photo_$uid', destFile.path);

        final bytes = await destFile.readAsBytes();
        final base64Str = base64Encode(bytes);
        await _db
            .collection('users')
            .doc(uid)
            .set({'photoBase64': base64Str}, SetOptions(merge: true));

        final latest = user;
        if (latest == null || latest.uid != uid) return;
        user = AppUser(
          uid: uid,
          email: latest.email,
          photoPath: destFile.path,
          name: latest.name,
          username: latest.username,
        );
        _safeNotify();
      }
    } catch (e) {
      AppLogger.log('AppProvider', 'Error picking profile photo', error: e);
    }
  }

  Future<void> updateUserName(String newName) async {
    final active = user;
    if (active == null) return;
    final uid = active.uid;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('profile_name_$uid', newName);
      final latest = user;
      if (latest == null || latest.uid != uid) return;
      user = AppUser(
        uid: uid,
        email: latest.email,
        photoPath: latest.photoPath,
        name: newName,
        username: latest.username,
      );
      _safeNotify();
      unawaited(_publishPublicProfile());
    } catch (e) {
      AppLogger.log('AppProvider', 'Error updating username', error: e);
    }
  }
}
