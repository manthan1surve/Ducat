import 'dart:convert';
import 'dart:io' as dart_io;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../core/app_logger.dart';
import '../core/csv_parser.dart';
import '../models/models.dart';

/// Result of a CSV import operation so the caller can update local state and
/// SQLite cleanly in one pass.
class CsvImportOutcome {
  final int importedCount;
  final bool overwrite;
  final List<Account> updatedAccounts;
  final List<CategoryModel> updatedCategories;
  final List<TransactionModel> importedTransactions;

  const CsvImportOutcome({
    required this.importedCount,
    required this.overwrite,
    required this.updatedAccounts,
    required this.updatedCategories,
    required this.importedTransactions,
  });
}

/// Handles CSV export/sharing and isolate-backed CSV transaction imports.
class CsvService {
  static final RegExp _nonNumericAmountRegex = RegExp(r'[^0-9.]');
  static final RegExp _csvLineBreakRegex = RegExp(r'\r\n|\r|\n');
  static final List<DateFormat> _csvDateFormats = [
    DateFormat('MMM dd, yyyy'),
    DateFormat('MMM dd, yy'),
    DateFormat('MM/dd/yyyy'),
    DateFormat('dd/MM/yyyy'),
    DateFormat('yyyy-MM-dd'),
    DateFormat('dd-MMM-yyyy'),
    DateFormat('dd MMM yyyy'),
  ];

  static Future<void> exportTransactionsCsv({
    required List<TransactionModel> transactions,
    required List<CategoryModel> categories,
    required List<Account> accounts,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final rows = <List<dynamic>>[
      ['TIME', 'TYPE', 'AMOUNT', 'CATEGORY', 'ACCOUNT', 'TO ACCOUNT', 'NOTES'],
    ];

    final formatter = DateFormat('MMM dd, yyyy');
    final endOfDay = endDate != null
        ? DateTime(endDate.year, endDate.month, endDate.day, 23, 59, 59, 999)
        : null;

    final filteredTransactions = transactions.where((tx) {
      if (startDate == null && endOfDay == null) return true;
      final date = DateTime.fromMillisecondsSinceEpoch(tx.date);
      if (startDate != null && date.isBefore(startDate)) return false;
      if (endOfDay != null && date.isAfter(endOfDay)) return false;
      return true;
    }).toList();

    int count = 0;
    final categoryMap = {for (final c in categories) c.id: c};
    final accountMap = {for (final a in accounts) a.id: a};

    for (final tx in filteredTransactions) {
      if (++count % 50 == 0) {
        await Future.delayed(const Duration(milliseconds: 1));
      }
      final catName = categoryMap[tx.categoryId]?.name ?? 'Unknown';
      final accName = accountMap[tx.accountId]?.name ?? 'Unknown';
      final toAccName = (tx.type == 'transfer' && tx.toAccountId.isNotEmpty)
          ? (accountMap[tx.toAccountId]?.name ?? '')
          : '';
      final typeLabel = tx.type == 'income'
          ? '(+) Income'
          : (tx.type == 'transfer' ? '(~) Transfer' : '(-) Expense');

      rows.add([
        formatter.format(DateTime.fromMillisecondsSinceEpoch(tx.date)),
        typeLabel,
        tx.amount,
        catName,
        accName,
        toAccName,
        tx.note,
      ]);
    }

    final csv = Csv().encode(rows);
    final directory = await getApplicationDocumentsDirectory();
    final path = '${directory.path}/transactions.csv';
    final file = dart_io.File(path);
    await file.writeAsString(csv);

    await SharePlus.instance.share(
      ShareParams(files: [XFile(path)], text: 'My Transactions'),
    );
  }

  static Future<CsvImportOutcome> importTransactionsCsv({
    required FirebaseFirestore db,
    required String uid,
    required List<Account> existingAccounts,
    required List<CategoryModel> existingCategories,
    Future<bool?> Function()? onStartImport,
    void Function(int current, int total)? onProgress,
    VoidCallback? onClearedForOverwrite,
  }) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
    );

    final pickedPath = result?.files.single.path;
    if (pickedPath == null) {
      return CsvImportOutcome(
        importedCount: -1,
        overwrite: false,
        updatedAccounts: existingAccounts,
        updatedCategories: existingCategories,
        importedTransactions: const [],
      );
    }

    bool overwrite = false;
    if (onStartImport != null) {
      final res = await onStartImport();
      if (res == null) {
        return CsvImportOutcome(
          importedCount: -1,
          overwrite: false,
          updatedAccounts: existingAccounts,
          updatedCategories: existingCategories,
          importedTransactions: const [],
        );
      }
      overwrite = res;
    }

    final file = dart_io.File(pickedPath);
    final bytes = await file.readAsBytes();
    final rows = await compute(_parseCsvInBackground, bytes);
    if (rows.isEmpty) throw Exception('The selected CSV file is empty.');

    int headerIndex = -1;
    int dataStartIndex = 0;

    for (int i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (row.length >= 3) {
        final rowStr = row.join().toUpperCase();
        if (rowStr.contains('TIME') ||
            rowStr.contains('TYPE') ||
            rowStr.contains('AMOUNT') ||
            rowStr.contains('CATEGORY')) {
          headerIndex = i;
          dataStartIndex = i + 1;
          break;
        } else {
          dataStartIndex = i;
          break;
        }
      }
    }

    int timeIdx = -1;
    int typeIdx = -1;
    int amountIdx = -1;
    int catIdx = -1;
    int accIdx = -1;
    int toAccIdx = -1;
    int notesIdx = -1;

    if (headerIndex != -1) {
      final headerRow = rows[headerIndex]
          .map((e) => e.toString().trim().toUpperCase())
          .toList();
      for (int i = 0; i < headerRow.length; i++) {
        final col = headerRow[i];
        if (col == 'TIME' || col == 'DATE' || col == 'WHEN') {
          timeIdx = i;
        } else if (col == 'TYPE' || col == 'TRANSACTION TYPE') {
          typeIdx = i;
        } else if (col == 'AMOUNT' || col == 'VALUE' || col == 'COST') {
          amountIdx = i;
        } else if (col == 'CATEGORY' || col == 'TAG') {
          catIdx = i;
        } else if (col == 'ACCOUNT' || col == 'SOURCE' || col == 'WALLET') {
          accIdx = i;
        } else if (col == 'TO ACCOUNT' || col == 'DESTINATION') {
          toAccIdx = i;
        } else if (col == 'NOTES' ||
            col == 'NOTE' ||
            col == 'MEMO' ||
            col == 'DESCRIPTION' ||
            col == 'COMMENT') {
          notesIdx = i;
        }
      }
    }

    if (timeIdx == -1) timeIdx = 0;
    if (typeIdx == -1) typeIdx = 1;
    if (amountIdx == -1) amountIdx = 2;
    if (catIdx == -1) catIdx = 3;
    if (accIdx == -1) accIdx = 4;
    if (toAccIdx == -1 &&
        rows.isNotEmpty &&
        rows.first.length > 5 &&
        rows.first[5].toString().toUpperCase() == 'TO ACCOUNT') {
      toAccIdx = 5;
    }
    if (notesIdx == -1) notesIdx = toAccIdx != -1 ? 6 : 5;

    final userDoc = db.collection('users').doc(uid);
    final accountsRef = userDoc.collection('accounts');
    final categoriesRef = userDoc.collection('categories');
    final transColRef = userDoc.collection('transactions');

    var workingAccounts = List<Account>.from(existingAccounts);
    var workingCategories = List<CategoryModel>.from(existingCategories);

    if (overwrite) {
      WriteBatch delBatch = db.batch();
      int delCount = 0;

      Future<void> addToDelBatch(List<QueryDocumentSnapshot> docs) async {
        for (final doc in docs) {
          delBatch.delete(doc.reference);
          delCount++;
          if (delCount >= 400) {
            await delBatch.commit();
            delBatch = db.batch();
            delCount = 0;
          }
        }
      }

      await addToDelBatch((await transColRef.get()).docs);
      await addToDelBatch((await accountsRef.get()).docs);
      await addToDelBatch((await categoriesRef.get()).docs);
      if (delCount > 0) await delBatch.commit();

      workingAccounts = [];
      workingCategories = [];
      onClearedForOverwrite?.call();
    }

    int importedCount = 0;
    final totalToImport = rows.length - dataStartIndex;
    onProgress?.call(0, totalToImport);

    WriteBatch currentBatch = db.batch();
    int operationCount = 0;
    final accountBalanceUpdates = <String, double>{};
    final addedTransactions = <TransactionModel>[];

    final accountNameMap = <String, Account>{
      for (final a in workingAccounts) a.name.toLowerCase(): a,
    };
    final categoryNameMap = <String, CategoryModel>{
      for (final c in workingCategories) c.name.toLowerCase(): c,
    };

    for (int i = dataStartIndex; i < rows.length; i++) {
      final row = rows[i];
      if (row.length < 3) {
        onProgress?.call(importedCount, totalToImport);
        continue;
      }

      final maxReqIdx =
          [timeIdx, typeIdx, amountIdx].reduce((a, b) => a > b ? a : b);
      if (row.length <= maxReqIdx) {
        onProgress?.call(importedCount, totalToImport);
        continue;
      }

      final timeStr = row[timeIdx].toString().trim();
      final typeStr = row[typeIdx].toString().trim();
      final parsed = double.tryParse(
        row[amountIdx].toString().replaceAll(_nonNumericAmountRegex, ''),
      );
      if (parsed == null || parsed <= 0) continue;
      final double amount = parsed;

      final categoryName = (catIdx != -1 &&
              row.length > catIdx &&
              row[catIdx].toString().trim().isNotEmpty)
          ? row[catIdx].toString().trim()
          : 'Uncategorized';
      final accRaw = (accIdx != -1 && row.length > accIdx)
          ? row[accIdx].toString().trim()
          : '';
      var accountName = accRaw.isNotEmpty ? accRaw : 'Bank';
      final notes = (notesIdx != -1 && row.length > notesIdx)
          ? row[notesIdx].toString().trim()
          : '';

      final dt = _parseCsvDate(timeStr);

      final String type;
      final lowerType = typeStr.toLowerCase();
      if (lowerType.contains('transfer')) {
        type = 'transfer';
      } else if (lowerType.contains('income')) {
        type = 'income';
      } else {
        type = 'expense';
      }

      String toAccountName = '';
      if (type == 'transfer') {
        if (toAccIdx != -1 && row.length > toAccIdx) {
          toAccountName = row[toAccIdx].toString().trim();
        }
        if (toAccountName.isEmpty && accountName.contains('->')) {
          final parts = accountName.split('->');
          accountName = parts[0].trim();
          if (parts.length > 1) {
            toAccountName = parts[1].trim();
          }
        }
      }

      final accKey = accountName.toLowerCase();
      Account? acc = accountNameMap[accKey];
      final String accId;
      if (acc == null) {
        final doc = accountsRef.doc();
        accId = doc.id;
        acc = Account(
          id: accId,
          name: accountName,
          balance: 0,
          createdAt: DateTime.now().millisecondsSinceEpoch,
          position: workingAccounts.length,
        );
        workingAccounts.add(acc);
        accountNameMap[accKey] = acc;
        currentBatch.set(doc, acc.toMap());
        operationCount++;
      } else {
        accId = acc.id;
      }

      String toAccId = '';
      if (type == 'transfer' && toAccountName.isNotEmpty) {
        final toAccKey = toAccountName.toLowerCase();
        Account? toAcc = accountNameMap[toAccKey];
        if (toAcc == null) {
          final doc = accountsRef.doc();
          toAccId = doc.id;
          toAcc = Account(
            id: toAccId,
            name: toAccountName,
            balance: 0,
            createdAt: DateTime.now().millisecondsSinceEpoch,
            position: workingAccounts.length,
          );
          workingAccounts.add(toAcc);
          accountNameMap[toAccKey] = toAcc;
          currentBatch.set(doc, toAcc.toMap());
          operationCount++;
        } else {
          toAccId = toAcc.id;
        }
      }

      final catKey = categoryName.toLowerCase();
      CategoryModel? cat = categoryNameMap[catKey];
      final String catId;
      if (cat == null) {
        final icon = suggestCategoryIcon(categoryName);
        final doc = categoriesRef.doc();
        catId = doc.id;
        cat = CategoryModel(
          id: catId,
          name: categoryName,
          icon: icon,
          type: type,
        );
        workingCategories.add(cat);
        categoryNameMap[catKey] = cat;
        currentBatch.set(doc, cat.toMap());
        operationCount++;
      } else {
        catId = cat.id;
      }

      final txDoc = transColRef.doc();
      final newTx = TransactionModel(
        id: txDoc.id,
        amount: amount,
        type: type,
        categoryId: catId,
        accountId: accId,
        toAccountId: toAccId,
        note: notes,
        date: dt.millisecondsSinceEpoch,
      );

      addedTransactions.add(newTx);
      currentBatch.set(txDoc, newTx.toMap());
      operationCount++;

      double currentBalance = accountBalanceUpdates[accId] ?? acc.balance;
      if (type == 'income') {
        currentBalance += amount;
      } else if (type == 'expense') {
        currentBalance -= amount;
      } else if (type == 'transfer') {
        currentBalance -= amount;
        if (toAccId.isNotEmpty) {
          final toAccIdx = workingAccounts.indexWhere((a) => a.id == toAccId);
          if (toAccIdx != -1) {
            final toAcc = workingAccounts[toAccIdx];
            final toBalance = accountBalanceUpdates[toAccId] ?? toAcc.balance;
            accountBalanceUpdates[toAccId] = toBalance + amount;
          }
        }
      }
      accountBalanceUpdates[accId] = currentBalance;

      if (operationCount >= 400) {
        await currentBatch.commit();
        currentBatch = db.batch();
        operationCount = 0;
      }

      importedCount++;
      onProgress?.call(importedCount, totalToImport);
    }

    for (final entry in accountBalanceUpdates.entries) {
      currentBatch.update(accountsRef.doc(entry.key), {'balance': entry.value});
      final idx = workingAccounts.indexWhere((a) => a.id == entry.key);
      if (idx != -1) {
        final existing = workingAccounts[idx];
        workingAccounts[idx] = Account(
          id: existing.id,
          name: existing.name,
          balance: entry.value,
          createdAt: existing.createdAt,
          position: existing.position,
        );
      }
      operationCount++;
      if (operationCount >= 400) {
        await currentBatch.commit();
        currentBatch = db.batch();
        operationCount = 0;
      }
    }

    if (operationCount > 0) {
      await currentBatch.commit();
    }

    if (importedCount == 0) {
      throw Exception(
        'Format is incorrect. No valid transactions found in the CSV file. Make sure it contains Time, Type, Amount, Category, Account, and Notes.',
      );
    }

    addedTransactions.sort((a, b) => b.date.compareTo(a.date));
    return CsvImportOutcome(
      importedCount: importedCount,
      overwrite: overwrite,
      updatedAccounts: workingAccounts,
      updatedCategories: workingCategories,
      importedTransactions: addedTransactions,
    );
  }

  static DateTime _parseCsvDate(String timeStr) {
    try {
      for (final formatter in _csvDateFormats) {
        try {
          var parsedDate = formatter.parse(timeStr);
          if (parsedDate.year < 100) {
            parsedDate = DateTime(
              parsedDate.year + 2000,
              parsedDate.month,
              parsedDate.day,
              parsedDate.hour,
              parsedDate.minute,
            );
          }
          return parsedDate;
        } catch (_) {}
      }
    } catch (e) {
      AppLogger.log('CsvService', 'CSV date parse fallback', error: e);
    }
    return DateTime.now();
  }

  static String suggestCategoryIcon(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('food') ||
        lower.contains('dining') ||
        lower.contains('restaurant')) {
      return '🍔';
    }
    if (lower.contains('transport') ||
        lower.contains('bus') ||
        lower.contains('car') ||
        lower.contains('taxi')) {
      return '🚌';
    }
    if (lower.contains('subscript') || lower.contains('netflix')) return '🔄';
    if (lower.contains('print') ||
        lower.contains('office') ||
        lower.contains('stationery')) {
      return '🖨️';
    }
    if (lower.contains('reward') ||
        lower.contains('bonus') ||
        lower.contains('grant')) {
      return '🎁';
    }
    if (lower.contains('tally') ||
        lower.contains('tax') ||
        lower.contains('accounting')) {
      return '📊';
    }
    if (lower.contains('lend') ||
        lower.contains('loan') ||
        lower.contains('borrow')) {
      return '🤝';
    }
    if (lower.contains('salary') ||
        lower.contains('pay') ||
        lower.contains('wage')) {
      return '💰';
    }
    if (lower.contains('rent') ||
        lower.contains('house') ||
        lower.contains('mortgage')) {
      return '🏠';
    }
    if (lower.contains('grocer')) return '🛒';
    if (lower.contains('entertain') ||
        lower.contains('movie') ||
        lower.contains('game')) {
      return '🎮';
    }
    if (lower.contains('health') ||
        lower.contains('medic') ||
        lower.contains('doctor')) {
      return '⚕️';
    }
    if (lower.contains('shop') || lower.contains('cloth')) return '🛍️';
    if (lower.contains('utilit') ||
        lower.contains('bill') ||
        lower.contains('electric') ||
        lower.contains('water')) {
      return '⚡';
    }
    if (lower.contains('travel') ||
        lower.contains('flight') ||
        lower.contains('hotel')) {
      return '✈️';
    }
    if (lower.contains('education') ||
        lower.contains('school') ||
        lower.contains('book')) {
      return '📚';
    }
    if (lower.contains('gift') || lower.contains('donation')) return '🎀';
    if (lower.contains('gym') ||
        lower.contains('fitness') ||
        lower.contains('sport')) {
      return '🏋️';
    }
    if (lower.contains('pet')) return '🐾';
    if (lower.contains('beauty') ||
        lower.contains('salon') ||
        lower.contains('hair')) {
      return '💇';
    }
    return '📦';
  }
}

List<List<dynamic>> _parseCsvInBackground(List<int> bytes) {
  String csvString;
  try {
    csvString = utf8.decode(bytes);
  } catch (_) {
    csvString = latin1.decode(bytes);
  }

  csvString = CsvParser.cleanCsvString(csvString);
  final delimiter = CsvParser.detectCsvDelimiter(csvString);

  final lines = csvString.split(CsvService._csvLineBreakRegex);
  final rows = <List<dynamic>>[];
  for (final line in lines) {
    if (line.trim().isEmpty) continue;
    rows.add(CsvParser.parseCsvLine(line, delimiter));
  }
  return rows;
}
