import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import '../core/app_logger.dart';
import '../models/models.dart';
import 'local_store.dart';

/// Owns the offline-first delta queue, debounced background connectivity sync,
/// and batched Firestore push/flush execution.
class SyncService {
  final FirebaseFirestore _db;
  final VoidCallback _onStateChanged;

  bool _syncPending = false;
  Timer? _syncDebounce;
  List<Map<String, dynamic>> _pendingDeltas = [];

  SyncService({
    required FirebaseFirestore db,
    required VoidCallback onStateChanged,
  })  : _db = db,
        _onStateChanged = onStateChanged;

  bool get isSynced => !_syncPending;
  bool get hasPendingWork => _syncPending || _pendingDeltas.isNotEmpty;

  /// Loads persisted sync pending flag and queued deltas on startup.
  Future<void> hydrate() async {
    _syncPending = await LocalStore.getPendingSync();
    _pendingDeltas = await LocalStore.loadPendingDeltas();
    if (_pendingDeltas.isNotEmpty) {
      _syncPending = true;
    }
  }

  /// Cancels any pending debounced sync timer.
  void cancelDebounce() {
    _syncDebounce?.cancel();
    _syncDebounce = null;
  }

  /// Clears in-memory deltas and sync flags (used on sign-out / account clear).
  void clearInMemory() {
    cancelDebounce();
    _pendingDeltas.clear();
    _syncPending = false;
  }

  /// Queues a delta write/delete, deduplicating by `(collection, id)`.
  void enqueueDelta(
    String collection,
    String id,
    String op,
    Map<String, dynamic>? data,
  ) {
    _pendingDeltas.removeWhere(
      (d) => d['collection'] == collection && d['id'] == id,
    );
    _pendingDeltas.add({
      'collection': collection,
      'id': id,
      'op': op,
      'data': ?data,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
    _syncPending = true;
    LocalStore.setPendingSync(true);
    LocalStore.savePendingDeltas(_pendingDeltas);
  }

  /// Triggers an immediate sync when connectivity returns and work is pending.
  Future<void> handleConnectivityRestored({
    required String? Function() getUid,
    required Future<void> Function(String uid) pushFull,
  }) async {
    final pending = await LocalStore.getPendingSync();
    if ((pending || _pendingDeltas.isNotEmpty) && getUid() != null) {
      AppLogger.log(
        'SyncService',
        'Internet restored — triggering automatic pending delta sync.',
      );
      scheduleSync(getUid: getUid, pushFull: pushFull);
    }
  }

  /// Schedules a debounced background upload of queued deltas to Firestore.
  void scheduleSync({
    required String? Function() getUid,
    required Future<void> Function(String uid) pushFull,
  }) {
    if (getUid() == null) return;
    _syncDebounce?.cancel();
    _syncDebounce = Timer(const Duration(milliseconds: 600), () async {
      final uid = getUid();
      if (uid == null) return;
      try {
        final result = await Connectivity().checkConnectivity();
        if (result.contains(ConnectivityResult.none)) {
          AppLogger.log(
            'SyncService',
            'Offline — delta sync deferred, marking sync pending.',
          );
          _markPending(true);
          return;
        }
        try {
          if (_pendingDeltas.isNotEmpty) {
            await flushDeltas(uid);
          } else if (_syncPending) {
            await pushFull(uid);
          }
        } catch (e) {
          AppLogger.log('SyncService', 'Background delta sync failed', error: e);
          _markPending(true);
        }
      } catch (e) {
        if (e.toString().contains('internet connection')) {
          _markPending(true);
        }
      }
    });
  }

  Future<void> _markPending(bool pending) async {
    final changed = _syncPending != pending;
    _syncPending = pending;
    await LocalStore.setPendingSync(pending);
    if (changed) _onStateChanged();
  }

  /// Explicitly flushes deltas (or falls back to full push) while online.
  Future<void> syncOnline({
    required String uid,
    required Future<void> Function(String uid) pushFull,
  }) async {
    try {
      final result = await Connectivity().checkConnectivity();
      if (result.contains(ConnectivityResult.none)) {
        throw Exception('No internet connection available.');
      }
    } catch (e) {
      if (e.toString().contains('internet connection')) rethrow;
    }

    _syncPending = true;
    _onStateChanged();
    try {
      if (_pendingDeltas.isNotEmpty) {
        await flushDeltas(uid);
      } else {
        await pushFull(uid);
      }
      if (_syncPending) {
        throw Exception('Cloud sync could not be completed.');
      }
    } catch (e) {
      _syncPending = true;
      _onStateChanged();
      rethrow;
    }
  }

  /// Flushes queued delta mutations to Firestore in minimal batches.
  Future<void> flushDeltas(String uid) async {
    if (_pendingDeltas.isEmpty) {
      final changed = _syncPending;
      _syncPending = false;
      await LocalStore.setPendingSync(false);
      if (changed) _onStateChanged();
      return;
    }

    try {
      final deltasToFlush = List<Map<String, dynamic>>.from(_pendingDeltas);
      WriteBatch batch = _db.batch();
      int ops = 0;

      Future<void> flushBatch() async {
        if (ops > 0) {
          await batch.commit();
          batch = _db.batch();
          ops = 0;
        }
      }

      for (final delta in deltasToFlush) {
        final col = delta['collection']?.toString() ?? '';
        var docId = delta['id']?.toString() ?? '';
        final op = delta['op']?.toString() ?? '';
        if (col.isEmpty || docId.isEmpty || op.isEmpty) continue;

        final deltaData = delta['data'];
        Map<String, dynamic>? rawData =
            deltaData is Map ? Map<String, dynamic>.from(deltaData) : null;
        if (col == 'budgets' && docId == '__overall__') {
          docId = kOverallBudgetCategoryId;
          if (rawData != null) {
            rawData['categoryId'] = kOverallBudgetCategoryId;
          }
        }

        final docRef = _db.collection('users').doc(uid).collection(col).doc(docId);
        if (op == 'delete') {
          batch.delete(docRef);
        } else {
          batch.set(docRef, rawData ?? const {}, SetOptions(merge: true));
        }
        if (++ops >= 450) {
          await flushBatch();
        }
      }
      await flushBatch();

      final flushedSet = deltasToFlush.toSet();
      _pendingDeltas.removeWhere(flushedSet.contains);
      await LocalStore.savePendingDeltas(_pendingDeltas);
      await LocalStore.setLastSyncedAt(DateTime.now());
      _syncPending = _pendingDeltas.isNotEmpty;
      await LocalStore.setPendingSync(_syncPending);
      _onStateChanged();
      AppLogger.log(
        'SyncService',
        'Successfully flushed ${deltasToFlush.length} delta(s) to Firestore.',
      );
    } catch (e) {
      _syncPending = true;
      await LocalStore.setPendingSync(true);
      _onStateChanged();
      AppLogger.log('SyncService', 'Error flushing deltas to Firestore', error: e);
      rethrow;
    }
  }

  /// Pushes full in-memory collections to Firestore in 450-op batches.
  Future<void> pushFullSnapshot({
    required String uid,
    required List<Account> accounts,
    required List<TransactionModel> transactions,
    required List<CategoryModel> categories,
    required List<DebtModel> debts,
    required List<SplitEntryModel> splitEntries,
    required List<BudgetModel> budgets,
    required List<FriendModel> friends,
  }) async {
    try {
      final userDoc = _db.collection('users').doc(uid);
      final accountsRef = userDoc.collection('accounts');
      final transRef = userDoc.collection('transactions');
      final categoriesRef = userDoc.collection('categories');
      final debtsRef = userDoc.collection('debts');
      final splitsRef = userDoc.collection('split_entries');
      final budgetsRef = userDoc.collection('budgets');
      final friendsRef = userDoc.collection('friends');

      WriteBatch batch = _db.batch();
      int ops = 0;

      Future<void> flush() async {
        if (ops > 0) {
          await batch.commit();
          batch = _db.batch();
          ops = 0;
        }
      }

      for (final a in accounts) {
        batch.set(accountsRef.doc(a.id), a.toMap());
        if (++ops >= 450) await flush();
      }
      for (final t in transactions) {
        batch.set(transRef.doc(t.id), t.toMap());
        if (++ops >= 450) await flush();
      }
      for (final c in categories) {
        batch.set(categoriesRef.doc(c.id), c.toMap());
        if (++ops >= 450) await flush();
      }
      for (final d in debts) {
        batch.set(debtsRef.doc(d.id), d.toMap());
        if (++ops >= 450) await flush();
      }
      for (final s in splitEntries) {
        batch.set(splitsRef.doc(s.id), s.toMap());
        if (++ops >= 450) await flush();
      }
      for (final b in budgets) {
        final safeId = b.isOverall ? kOverallBudgetCategoryId : b.id;
        final safeData = b.isOverall
            ? b.copyWith(id: safeId, categoryId: safeId).toMap()
            : b.toMap();
        batch.set(budgetsRef.doc(safeId), safeData);
        if (++ops >= 450) await flush();
      }
      for (final f in friends) {
        batch.set(friendsRef.doc(f.id), f.toMap());
        if (++ops >= 450) await flush();
      }
      await flush();

      _pendingDeltas.clear();
      await LocalStore.savePendingDeltas([]);
      await LocalStore.setLastSyncedAt(DateTime.now());
      await LocalStore.setPendingSync(false);
      _syncPending = false;
      _onStateChanged();
      AppLogger.log('SyncService', 'Full push to Firestore successful.');
    } catch (e) {
      _syncPending = true;
      await LocalStore.setPendingSync(true);
      _onStateChanged();
      AppLogger.log('SyncService', 'Full push error', error: e);
    }
  }

  void dispose() {
    cancelDebounce();
  }
}
