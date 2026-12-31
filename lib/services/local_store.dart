import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import '../core/app_logger.dart';
import '../models/models.dart';

String? _readRowId(Map<String, dynamic> row) {
  final raw = row['id'];
  if (raw == null) return null;
  final id = raw.toString().trim();
  return id.isEmpty ? null : id;
}

/// Persists app data locally in SQLite (`ducat.db`) for O(1) mutations and
/// indexed queries, with atomic one-time migration from legacy JSON /
/// SharedPreferences stores.
class LocalStore {
  static List<T> _decodeRows<T>(
    List<Map<String, dynamic>> rows,
    T Function(String id, Map<String, dynamic> map) fromMap,
  ) {
    final result = <T>[];
    for (final row in rows) {
      final id = _readRowId(row);
      if (id == null) continue;
      result.add(fromMap(id, row));
    }
    return result;
  }

  static List<T> _decodeJsonList<T>(
    String? rawJson,
    T Function(String id, Map<String, dynamic> map) fromMap,
  ) {
    if (rawJson == null || rawJson.isEmpty) return [];
    final decoded = json.decode(rawJson);
    if (decoded is! List) return [];
    final result = <T>[];
    for (final m in decoded) {
      if (m is! Map) continue;
      final map = Map<String, dynamic>.from(m);
      final id = _readRowId(map);
      if (id == null) continue;
      result.add(fromMap(id, map));
    }
    return result;
  }
  static const _dbName = 'ducat.db';
  static const _dbVersion = 5;

  static const _keyAccounts = 'ls_accounts';
  static const _keyTransactions = 'ls_transactions';
  static const _keyCategories = 'ls_categories';
  static const _keyDebts = 'ls_debts';
  static const _keyLastSynced = 'ls_last_synced';
  static const _keyPendingSync = 'ls_pending_sync';
  static const _keyPendingDeltas = 'ls_pending_deltas';
  static const _keySqliteMigrated = 'ls_sqlite_migrated';
  static const _keyMigratedDebtsToSplits = 'ls_migrated_debts_to_splits_v1';
  static const _transactionsFileName = 'transactions_store.json';

  static SharedPreferences? _prefs;
  static Database? _db;
  static Future<Database>? _dbOpeningFuture;
  static Future<File?> Function()? _legacyTransactionsFileProvider;

  static Future<SharedPreferences> _getPrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  static Future<Database> _getDb() {
    if (_db != null && _db!.isOpen) return Future.value(_db!);
    return _dbOpeningFuture ??= _openAndMigrateDb();
  }

  /// Test helper to reset cached handles and optionally inject an in-memory DB
  /// or custom legacy JSON file path during unit tests.
  @visibleForTesting
  static Future<void> resetForTest({
    Database? customDb,
    Future<File?> Function()? legacyTransactionsFileProvider,
  }) async {
    if (_db != null && _db!.isOpen) {
      await _db!.close();
    }
    _db = customDb;
    _dbOpeningFuture = null;
    _prefs = null;
    _legacyTransactionsFileProvider = legacyTransactionsFileProvider;
    if (customDb != null) {
      await _createSchema(customDb);
      await _migrateLegacyDataIfNeeded(customDb);
    }
  }

  static Future<Database> _openAndMigrateDb() async {
    try {
      final dbDir = await getDatabasesPath();
      final dbPath = p.join(dbDir, _dbName);
      final db = await openDatabase(
        dbPath,
        version: _dbVersion,
        onCreate: (db, version) async => _createSchema(db),
        onUpgrade: (db, oldVersion, newVersion) async {
          await _createSchema(db);
          if (oldVersion < 5) {
            try {
              await db.execute(
                "ALTER TABLE friends ADD COLUMN username TEXT NOT NULL DEFAULT ''",
              );
            } catch (_) {
              // Column may already exist if created fresh at v5.
            }
          }
        },
      );
      await _migrateLegacyDataIfNeeded(db);
      _db = db;
      return db;
    } catch (e) {
      _dbOpeningFuture = null;
      rethrow;
    }
  }

  static Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS accounts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        balance REAL NOT NULL,
        createdAt INTEGER NOT NULL,
        position INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        icon TEXT NOT NULL,
        type TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS transactions (
        id TEXT PRIMARY KEY,
        amount REAL NOT NULL,
        type TEXT NOT NULL,
        categoryId TEXT NOT NULL,
        accountId TEXT NOT NULL,
        toAccountId TEXT NOT NULL,
        note TEXT NOT NULL,
        date INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS debts (
        id TEXT PRIMARY KEY,
        personName TEXT NOT NULL,
        amount REAL NOT NULL,
        paidAmount REAL NOT NULL,
        type TEXT NOT NULL,
        accountId TEXT NOT NULL,
        note TEXT NOT NULL,
        date INTEGER NOT NULL,
        dueDate INTEGER
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS split_entries (
        id TEXT PRIMARY KEY,
        friendName TEXT NOT NULL,
        kind TEXT NOT NULL,
        paidBy TEXT NOT NULL,
        totalAmount REAL NOT NULL,
        myShare REAL NOT NULL,
        friendShare REAL NOT NULL,
        splitMethod TEXT NOT NULL,
        categoryId TEXT NOT NULL,
        accountId TEXT NOT NULL,
        note TEXT NOT NULL,
        date INTEGER NOT NULL,
        dueDate INTEGER,
        linkedTxId TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS budgets (
        id TEXT PRIMARY KEY,
        categoryId TEXT NOT NULL,
        monthlyLimit REAL NOT NULL,
        excludeBadDebt INTEGER NOT NULL DEFAULT 1,
        updatedAt INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS friends (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        username TEXT NOT NULL DEFAULT '',
        email TEXT NOT NULL,
        linkedUid TEXT,
        createdAt INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tx_date ON transactions(date DESC)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tx_cat_date ON transactions(categoryId, date)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_debts_date ON debts(date DESC)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_split_date ON split_entries(date DESC)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_split_friend ON split_entries(friendName)',
    );
  }

  static Future<File?> _resolveLegacyTransactionsFile() async {
    if (_legacyTransactionsFileProvider != null) {
      return _legacyTransactionsFileProvider!();
    }
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/$_transactionsFileName');
    } catch (_) {
      return null;
    }
  }

  /// Idempotent atomic migration from legacy SharedPreferences + JSON file
  /// into SQLite. Runs once and verifies counts before cleaning up old files.
  static Future<void> _migrateLegacyDataIfNeeded(Database db) async {
    final prefs = await _getPrefs();
    if (prefs.getBool(_keySqliteMigrated) == true) return;

    final rawAccounts = prefs.getString(_keyAccounts);
    final rawCategories = prefs.getString(_keyCategories);
    final rawDebts = prefs.getString(_keyDebts);
    final legacyRawTxPrefs = prefs.getString(_keyTransactions);
    final txFile = await _resolveLegacyTransactionsFile();

    // Crash recovery for legacy temp file if primary was missing/empty.
    if (txFile != null) {
      try {
        final tempFile = File('${txFile.path}.tmp');
        if ((!await txFile.exists() || (await txFile.length()) == 0) &&
            await tempFile.exists() &&
            (await tempFile.length()) > 0) {
          if (await txFile.exists()) await txFile.delete();
          await tempFile.rename(txFile.path);
        }
      } catch (e) {
        AppLogger.log('LocalStore', 'Temp recovery during migration skipped', error: e);
      }
    }

    String? rawTransactions;
    if (txFile != null && await txFile.exists()) {
      final content = await txFile.readAsString();
      if (content.isNotEmpty) rawTransactions = content;
    } else if (legacyRawTxPrefs != null && legacyRawTxPrefs.isNotEmpty) {
      rawTransactions = legacyRawTxPrefs;
    }

    final accounts = _decodeJsonList(rawAccounts, Account.fromMap);
    final categories = _decodeJsonList(rawCategories, CategoryModel.fromMap);
    final debts = _decodeJsonList(rawDebts, DebtModel.fromMap);

    final transactions = <TransactionModel>[];
    if (rawTransactions != null && rawTransactions.isNotEmpty) {
      final decoded = await compute(_parseTransactionsInBackground, rawTransactions);
      transactions.addAll(decoded);
    }

    final hasLegacyData = accounts.isNotEmpty ||
        categories.isNotEmpty ||
        debts.isNotEmpty ||
        transactions.isNotEmpty;

    if (hasLegacyData) {
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (final a in accounts) {
          batch.insert(
            'accounts',
            {'id': a.id, ...a.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        for (final c in categories) {
          batch.insert(
            'categories',
            {'id': c.id, ...c.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        for (final d in debts) {
          batch.insert(
            'debts',
            {'id': d.id, ...d.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        for (final t in transactions) {
          batch.insert(
            'transactions',
            {'id': t.id, ...t.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });

      // Verify counts before marking migrated and cleaning up old files.
      final accCount = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM accounts'),
          ) ??
          0;
      final catCount = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM categories'),
          ) ??
          0;
      final debtCount = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM debts'),
          ) ??
          0;
      final txCount = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM transactions'),
          ) ??
          0;

      if (accCount < accounts.length ||
          catCount < categories.length ||
          debtCount < debts.length ||
          txCount < transactions.length) {
        throw StateError('SQLite migration verification count mismatch');
      }
    }

    await prefs.setBool(_keySqliteMigrated, true);

    // Cleanup legacy blobs after verified migration (never delete pending deltas!).
    await prefs.remove(_keyAccounts);
    await prefs.remove(_keyCategories);
    await prefs.remove(_keyDebts);
    await prefs.remove(_keyTransactions);
    if (txFile != null) {
      try {
        if (await txFile.exists()) await txFile.delete();
        final tempFile = File('${txFile.path}.tmp');
        if (await tempFile.exists()) await tempFile.delete();
      } catch (_) {}
    }
  }

  // ── Accounts ─────────────────────────────────────────────────────────────

  static Future<void> saveAccounts(List<Account> accounts) async {
    try {
      final db = await _getDb();
      await db.transaction((txn) async {
        await txn.delete('accounts');
        final batch = txn.batch();
        for (final a in accounts) {
          batch.insert(
            'accounts',
            {'id': a.id, ...a.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
    } catch (e) {
      AppLogger.log('LocalStore', 'saveAccounts error', error: e);
    }
  }

  static Future<void> upsertAccount(Account account) async {
    try {
      final db = await _getDb();
      await db.insert(
        'accounts',
        {'id': account.id, ...account.toMap()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      AppLogger.log('LocalStore', 'upsertAccount error', error: e);
    }
  }

  static Future<void> upsertAccounts(List<Account> accounts) async {
    if (accounts.isEmpty) return;
    try {
      final db = await _getDb();
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (final a in accounts) {
          batch.insert(
            'accounts',
            {'id': a.id, ...a.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
    } catch (e) {
      AppLogger.log('LocalStore', 'upsertAccounts error', error: e);
    }
  }

  static Future<void> deleteAccount(String id) async {
    try {
      final db = await _getDb();
      await db.delete('accounts', where: 'id = ?', whereArgs: [id]);
    } catch (e) {
      AppLogger.log('LocalStore', 'deleteAccount error', error: e);
    }
  }

  static Future<List<Account>> loadAccounts() async {
    try {
      final db = await _getDb();
      final rows = await db.query('accounts', orderBy: 'position ASC, createdAt ASC');
      return _decodeRows(rows, Account.fromMap);
    } catch (e) {
      AppLogger.log('LocalStore', 'loadAccounts error', error: e);
      return [];
    }
  }

  // ── Transactions ─────────────────────────────────────────────────────────

  static Future<void> saveTransactions(List<TransactionModel> transactions) async {
    try {
      final db = await _getDb();
      await db.transaction((txn) async {
        await txn.delete('transactions');
        final batch = txn.batch();
        for (final t in transactions) {
          batch.insert(
            'transactions',
            {'id': t.id, ...t.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
    } catch (e) {
      AppLogger.log('LocalStore', 'saveTransactions error', error: e);
    }
  }

  static Future<void> upsertTransaction(TransactionModel tx) async {
    try {
      final db = await _getDb();
      await db.insert(
        'transactions',
        {'id': tx.id, ...tx.toMap()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      AppLogger.log('LocalStore', 'upsertTransaction error', error: e);
    }
  }

  static Future<void> deleteTransaction(String id) async {
    try {
      final db = await _getDb();
      await db.delete('transactions', where: 'id = ?', whereArgs: [id]);
    } catch (e) {
      AppLogger.log('LocalStore', 'deleteTransaction error', error: e);
    }
  }

  static Future<List<TransactionModel>> loadTransactions() async {
    try {
      final db = await _getDb();
      final rows = await db.query('transactions', orderBy: 'date DESC');
      return _decodeRows(rows, TransactionModel.fromMap);
    } catch (e) {
      AppLogger.log('LocalStore', 'loadTransactions error', error: e);
      return [];
    }
  }

  // ── Categories ───────────────────────────────────────────────────────────

  static Future<void> saveCategories(List<CategoryModel> categories) async {
    try {
      final db = await _getDb();
      await db.transaction((txn) async {
        await txn.delete('categories');
        final batch = txn.batch();
        for (final c in categories) {
          batch.insert(
            'categories',
            {'id': c.id, ...c.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
    } catch (e) {
      AppLogger.log('LocalStore', 'saveCategories error', error: e);
    }
  }

  static Future<void> upsertCategory(CategoryModel cat) async {
    try {
      final db = await _getDb();
      await db.insert(
        'categories',
        {'id': cat.id, ...cat.toMap()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      AppLogger.log('LocalStore', 'upsertCategory error', error: e);
    }
  }

  static Future<void> deleteCategory(String id) async {
    try {
      final db = await _getDb();
      await db.delete('categories', where: 'id = ?', whereArgs: [id]);
    } catch (e) {
      AppLogger.log('LocalStore', 'deleteCategory error', error: e);
    }
  }

  static Future<List<CategoryModel>> loadCategories() async {
    try {
      final db = await _getDb();
      final rows = await db.query('categories');
      return _decodeRows(rows, CategoryModel.fromMap);
    } catch (e) {
      AppLogger.log('LocalStore', 'loadCategories error', error: e);
      return [];
    }
  }

  // ── Debts (Lent & Borrowed) ──────────────────────────────────────────────

  static Future<void> saveDebts(List<DebtModel> debts) async {
    try {
      final db = await _getDb();
      await db.transaction((txn) async {
        await txn.delete('debts');
        final batch = txn.batch();
        for (final d in debts) {
          batch.insert(
            'debts',
            {'id': d.id, ...d.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
    } catch (e) {
      AppLogger.log('LocalStore', 'saveDebts error', error: e);
    }
  }

  static Future<void> upsertDebt(DebtModel debt) async {
    try {
      final db = await _getDb();
      await db.insert(
        'debts',
        {'id': debt.id, ...debt.toMap()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      AppLogger.log('LocalStore', 'upsertDebt error', error: e);
    }
  }

  static Future<void> deleteDebt(String id) async {
    try {
      final db = await _getDb();
      await db.delete('debts', where: 'id = ?', whereArgs: [id]);
    } catch (e) {
      AppLogger.log('LocalStore', 'deleteDebt error', error: e);
    }
  }

  static Future<List<DebtModel>> loadDebts() async {
    try {
      final db = await _getDb();
      final rows = await db.query('debts', orderBy: 'date DESC');
      return _decodeRows(rows, DebtModel.fromMap);
    } catch (e) {
      AppLogger.log('LocalStore', 'loadDebts error', error: e);
      return [];
    }
  }

  // ── 1-on-1 Split Entries ─────────────────────────────────────────────────

  static Future<void> saveSplitEntries(List<SplitEntryModel> entries) async {
    try {
      final db = await _getDb();
      await db.transaction((txn) async {
        await txn.delete('split_entries');
        final batch = txn.batch();
        for (final e in entries) {
          batch.insert(
            'split_entries',
            {'id': e.id, ...e.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
    } catch (e) {
      AppLogger.log('LocalStore', 'saveSplitEntries error', error: e);
    }
  }

  static Future<void> upsertSplitEntry(SplitEntryModel entry) async {
    try {
      final db = await _getDb();
      await db.insert(
        'split_entries',
        {'id': entry.id, ...entry.toMap()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      AppLogger.log('LocalStore', 'upsertSplitEntry error', error: e);
    }
  }

  static Future<void> deleteSplitEntry(String id) async {
    try {
      final db = await _getDb();
      await db.delete('split_entries', where: 'id = ?', whereArgs: [id]);
    } catch (e) {
      AppLogger.log('LocalStore', 'deleteSplitEntry error', error: e);
    }
  }

  static Future<List<SplitEntryModel>> loadSplitEntries() async {
    try {
      final db = await _getDb();
      final rows = await db.query('split_entries', orderBy: 'date DESC');
      return _decodeRows(rows, SplitEntryModel.fromMap);
    } catch (e) {
      AppLogger.log('LocalStore', 'loadSplitEntries error', error: e);
      return [];
    }
  }

  static Future<bool> getDebtsToSplitsMigrated() async {
    try {
      final prefs = await _getPrefs();
      return prefs.getBool(_keyMigratedDebtsToSplits) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setDebtsToSplitsMigrated(bool value) async {
    try {
      final prefs = await _getPrefs();
      await prefs.setBool(_keyMigratedDebtsToSplits, value);
    } catch (_) {}
  }

  // ── Monthly Budgets ───────────────────────────────────────────────────────

  static Map<String, dynamic> _budgetToSqliteRow(BudgetModel b) {
    return {
      'id': b.id,
      'categoryId': b.categoryId,
      'monthlyLimit': b.monthlyLimit,
      'excludeBadDebt': b.excludeBadDebt ? 1 : 0,
      'updatedAt': b.updatedAt,
    };
  }

  static Future<void> saveBudgets(List<BudgetModel> budgets) async {
    try {
      final db = await _getDb();
      await db.transaction((txn) async {
        await txn.delete('budgets');
        final batch = txn.batch();
        for (final b in budgets) {
          batch.insert(
            'budgets',
            _budgetToSqliteRow(b),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
    } catch (e) {
      AppLogger.log('LocalStore', 'saveBudgets error', error: e);
    }
  }

  static Future<void> upsertBudget(BudgetModel budget) async {
    try {
      final db = await _getDb();
      await db.insert(
        'budgets',
        _budgetToSqliteRow(budget),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      AppLogger.log('LocalStore', 'upsertBudget error', error: e);
    }
  }

  static Future<void> deleteBudget(String id) async {
    try {
      final db = await _getDb();
      await db.delete('budgets', where: 'id = ?', whereArgs: [id]);
    } catch (e) {
      AppLogger.log('LocalStore', 'deleteBudget error', error: e);
    }
  }

  static Future<List<BudgetModel>> loadBudgets() async {
    try {
      final db = await _getDb();
      final rows = await db.query('budgets', orderBy: 'updatedAt DESC');
      final results = <BudgetModel>[];
      var foundLegacyOverall = false;
      for (final m in rows) {
        final rawId = _readRowId(m);
        if (rawId == null) continue;
        final model = BudgetModel.fromMap(rawId, m);
        if (rawId == '__overall__' || model.categoryId == '__overall__') {
          foundLegacyOverall = true;
          final migrated = model.copyWith(
            id: kOverallBudgetCategoryId,
            categoryId: kOverallBudgetCategoryId,
          );
          if (!results.any((b) => b.id == kOverallBudgetCategoryId)) {
            results.add(migrated);
          }
          await db.insert(
            'budgets',
            _budgetToSqliteRow(migrated),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        } else if (!results.any((b) => b.id == model.id)) {
          results.add(model);
        }
      }
      if (foundLegacyOverall) {
        await db.delete('budgets', where: 'id = ?', whereArgs: ['__overall__']);
      }
      return results;
    } catch (e) {
      AppLogger.log('LocalStore', 'loadBudgets error', error: e);
      return [];
    }
  }

  // ── Followed & Manual Friends ─────────────────────────────────────────────

  static Future<void> saveFriends(List<FriendModel> friends) async {
    try {
      final db = await _getDb();
      await db.transaction((txn) async {
        await txn.delete('friends');
        final batch = txn.batch();
        for (final f in friends) {
          batch.insert(
            'friends',
            {'id': f.id, ...f.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
    } catch (e) {
      AppLogger.log('LocalStore', 'saveFriends error', error: e);
    }
  }

  static Future<void> upsertFriend(FriendModel friend) async {
    try {
      final db = await _getDb();
      await db.insert(
        'friends',
        {'id': friend.id, ...friend.toMap()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      AppLogger.log('LocalStore', 'upsertFriend error', error: e);
    }
  }

  static Future<void> deleteFriend(String id) async {
    try {
      final db = await _getDb();
      await db.delete('friends', where: 'id = ?', whereArgs: [id]);
    } catch (e) {
      AppLogger.log('LocalStore', 'deleteFriend error', error: e);
    }
  }

  static Future<List<FriendModel>> loadFriends() async {
    try {
      final db = await _getDb();
      final rows = await db.query('friends', orderBy: 'name ASC');
      return _decodeRows(rows, FriendModel.fromMap);
    } catch (e) {
      AppLogger.log('LocalStore', 'loadFriends error', error: e);
      return [];
    }
  }

  // ── Sync metadata & Offline Delta Queue ──────────────────────────────────

  static Future<DateTime?> getLastSyncedAt() async {
    try {
      final prefs = await _getPrefs();
      final ms = prefs.getInt(_keyLastSynced);
      return ms != null ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> setLastSyncedAt(DateTime dt) async {
    try {
      final prefs = await _getPrefs();
      await prefs.setInt(_keyLastSynced, dt.millisecondsSinceEpoch);
    } catch (_) {}
  }

  static Future<bool> getPendingSync() async {
    try {
      final prefs = await _getPrefs();
      return prefs.getBool(_keyPendingSync) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setPendingSync(bool value) async {
    try {
      final prefs = await _getPrefs();
      await prefs.setBool(_keyPendingSync, value);
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> loadPendingDeltas() async {
    try {
      final prefs = await _getPrefs();
      final raw = prefs.getString(_keyPendingDeltas);
      if (raw == null || raw.isEmpty) return [];
      final decoded = json.decode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (e) {
      AppLogger.log('LocalStore', 'loadPendingDeltas error', error: e);
      return [];
    }
  }

  static Future<void> savePendingDeltas(List<Map<String, dynamic>> deltas) async {
    try {
      final prefs = await _getPrefs();
      if (deltas.isEmpty) {
        await prefs.remove(_keyPendingDeltas);
      } else {
        await prefs.setString(_keyPendingDeltas, json.encode(deltas));
      }
    } catch (e) {
      AppLogger.log('LocalStore', 'savePendingDeltas error', error: e);
    }
  }

  // ── Clear (on logout) ────────────────────────────────────────────────────

  static Future<void> clearAll() async {
    try {
      final db = await _getDb();
      await db.transaction((txn) async {
        await txn.delete('accounts');
        await txn.delete('transactions');
        await txn.delete('categories');
        await txn.delete('debts');
        await txn.delete('split_entries');
        await txn.delete('budgets');
        await txn.delete('friends');
      });

      final prefs = await _getPrefs();
      await prefs.remove(_keyAccounts);
      await prefs.remove(_keyTransactions);
      await prefs.remove(_keyCategories);
      await prefs.remove(_keyDebts);
      await prefs.remove(_keyMigratedDebtsToSplits);
      await prefs.remove(_keyLastSynced);
      await prefs.remove(_keyPendingSync);
      await prefs.remove(_keyPendingDeltas);
      _prefs = null;

      final file = await _resolveLegacyTransactionsFile();
      if (file != null) {
        try {
          if (await file.exists()) await file.delete();
          final tempFile = File('${file.path}.tmp');
          if (await tempFile.exists()) await tempFile.delete();
        } catch (_) {}
      }
    } catch (e) {
      AppLogger.log('LocalStore', 'clearAll error', error: e);
    }
  }
}

List<TransactionModel> _parseTransactionsInBackground(String raw) {
  final decoded = json.decode(raw);
  if (decoded is! List) return [];
  final result = <TransactionModel>[];
  for (final m in decoded) {
    if (m is! Map) continue;
    final map = Map<String, dynamic>.from(m);
    final id = _readRowId(map);
    if (id == null) continue;
    result.add(TransactionModel.fromMap(id, map));
  }
  return result;
}
