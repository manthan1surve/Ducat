class AppUser {
  final String uid;
  final String email;
  final String? photoPath;
  final String? name;
  final String? username;

  AppUser({
    required this.uid,
    required this.email,
    this.photoPath,
    this.name,
    this.username,
  });
}

class Account {
  final String id;
  final String name;
  final double balance;
  final int createdAt;
  final int position;

  Account({
    required this.id,
    required this.name,
    required this.balance,
    required this.createdAt,
    this.position = 0,
  });

  factory Account.fromMap(String id, Map<String, dynamic> data) {
    return Account(
      id: id,
      name: data['name'] ?? '',
      balance: (data['balance'] ?? 0).toDouble(),
      createdAt: data['createdAt'] ?? 0,
      position: data['position'] ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'balance': balance,
      'createdAt': createdAt,
      'position': position,
    };
  }
}

class TransactionModel {
  final String id;
  final double amount;
  final String type; // 'expense', 'income', or 'transfer'
  final String categoryId;
  final String accountId;
  final String toAccountId;
  final String note;
  final int date; // timestamp

  TransactionModel({
    required this.id,
    required this.amount,
    required this.type,
    required this.categoryId,
    required this.accountId,
    this.toAccountId = '',
    required this.note,
    required this.date,
  });

  factory TransactionModel.fromMap(String id, Map<String, dynamic> data) {
    return TransactionModel(
      id: id,
      amount: (data['amount'] ?? 0).toDouble(),
      type: data['type'] ?? 'expense',
      categoryId: data['categoryId'] ?? '',
      accountId: data['accountId'] ?? '',
      toAccountId: data['toAccountId'] ?? '',
      note: data['note'] ?? '',
      date: data['date'] ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'amount': amount,
      'type': type,
      'categoryId': categoryId,
      'accountId': accountId,
      'toAccountId': toAccountId,
      'note': note,
      'date': date,
    };
  }
}

class CategoryModel {
  final String id;
  final String name;
  final String icon;
  final String type;

  CategoryModel({required this.id, required this.name, required this.icon, required this.type});

  factory CategoryModel.fromMap(String id, Map<String, dynamic> data) {
    return CategoryModel(
      id: id,
      name: data['name'] ?? '',
      icon: data['icon'] ?? '',
      type: data['type'] ?? 'expense',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'icon': icon,
      'type': type,
    };
  }
}

class CurrencyModel {
  final String code;
  final String symbol;
  final String name;

  CurrencyModel({required this.code, required this.symbol, required this.name});

  factory CurrencyModel.fromMap(Map<String, dynamic> data) {
    return CurrencyModel(
      code: data['code'] ?? 'USD',
      symbol: data['symbol'] ?? '\$',
      name: data['name'] ?? 'United States Dollar',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'code': code,
      'symbol': symbol,
      'name': name,
    };
  }
}

const List<Map<String, String>> kSupportedCurrencies = [
  {'id': 'USD', 'name': 'USA',       'code': 'USD', 'symbol': '\$'},
  {'id': 'INR', 'name': 'India',     'code': 'INR', 'symbol': '₹'},
  {'id': 'GBP', 'name': 'UK',        'code': 'GBP', 'symbol': '£'},
  {'id': 'EUR', 'name': 'Europe',    'code': 'EUR', 'symbol': '€'},
  {'id': 'JPY', 'name': 'Japan',     'code': 'JPY', 'symbol': '¥'},
  {'id': 'CAD', 'name': 'Canada',    'code': 'CAD', 'symbol': 'CA\$'},
  {'id': 'AUD', 'name': 'Australia', 'code': 'AUD', 'symbol': 'A\$'},
  {'id': 'AED', 'name': 'UAE',       'code': 'AED', 'symbol': 'د.إ'},
  {'id': 'SGD', 'name': 'Singapore', 'code': 'SGD', 'symbol': 'S\$'},
];

/// Tracks money lent to someone ('lent' = they owe you) or borrowed from someone ('borrowed' = you owe them).
class DebtModel {
  final String id;
  final String personName;
  final double amount;
  final double paidAmount;
  final String type; // 'lent' or 'borrowed'
  final String accountId;
  final String note;
  final int date;
  final int? dueDate;

  DebtModel({
    required this.id,
    required this.personName,
    required this.amount,
    this.paidAmount = 0.0,
    required this.type,
    this.accountId = '',
    this.note = '',
    required this.date,
    this.dueDate,
  });

  double get remainingAmount {
    final rem = amount - paidAmount;
    return rem > 0.009 ? rem : 0.0;
  }

  bool get isSettled => remainingAmount <= 0.0;

  DebtModel copyWith({
    String? id,
    String? personName,
    double? amount,
    double? paidAmount,
    String? type,
    String? accountId,
    String? note,
    int? date,
    int? dueDate,
  }) {
    return DebtModel(
      id: id ?? this.id,
      personName: personName ?? this.personName,
      amount: amount ?? this.amount,
      paidAmount: paidAmount ?? this.paidAmount,
      type: type ?? this.type,
      accountId: accountId ?? this.accountId,
      note: note ?? this.note,
      date: date ?? this.date,
      dueDate: dueDate ?? this.dueDate,
    );
  }

  factory DebtModel.fromMap(String id, Map<String, dynamic> data) {
    return DebtModel(
      id: id,
      personName: (data['personName'] ?? '').toString(),
      amount: (data['amount'] ?? 0).toDouble(),
      paidAmount: (data['paidAmount'] ?? 0).toDouble(),
      type: data['type'] == 'borrowed' ? 'borrowed' : 'lent',
      accountId: (data['accountId'] ?? '').toString(),
      note: (data['note'] ?? '').toString(),
      date: (data['date'] ?? 0) as int,
      dueDate: data['dueDate'] as int?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'personName': personName,
      'amount': amount,
      'paidAmount': paidAmount,
      'type': type,
      'accountId': accountId,
      'note': note,
      'date': date,
      if (dueDate != null) 'dueDate': dueDate,
    };
  }
}

/// A 1-on-1 Splitwise-style entry with a friend.
///
/// Unifies shared expenses, pure lent/borrowed IOUs, settlements, and
/// bad-debt write-offs into a single ledger per friend:
/// - `kind`: `'expense'` | `'settlement'` | `'bad_debt'`
/// - `paidBy`: `'me'` | `'friend'`
/// - `splitMethod`: `'equal'` | `'exact'` | `'percent'` | `'full_friend'` | `'full_me'`
class SplitEntryModel {
  final String id;
  final String friendName;
  final String kind;
  final String paidBy;
  final double totalAmount;
  final double myShare;
  final double friendShare;
  final String splitMethod;
  final String categoryId;
  final String accountId;
  final String note;
  final int date;
  final int? dueDate;
  final String? linkedTxId;

  const SplitEntryModel({
    required this.id,
    required this.friendName,
    required this.kind,
    required this.paidBy,
    required this.totalAmount,
    required this.myShare,
    required this.friendShare,
    this.splitMethod = 'equal',
    this.categoryId = '',
    this.accountId = '',
    this.note = '',
    required this.date,
    this.dueDate,
    this.linkedTxId,
  });

  /// Normalized key so "Rahul", "rahul ", and "RAHUL" share one ledger.
  String get friendKey => friendName.trim().toLowerCase();

  /// Effect on the friend's net balance:
  /// positive (+) = friend owes you, negative (−) = you owe friend.
  double get balanceDelta {
    if (kind == 'expense') {
      return paidBy == 'me' ? friendShare : -myShare;
    }
    if (kind == 'settlement') {
      // Friend paying you reduces what they owe you;
      // you paying friend reduces what you owe them.
      return paidBy == 'friend' ? -totalAmount : totalAmount;
    }
    // kind == 'bad_debt': forgives remaining positive amount friend owed you.
    return -totalAmount;
  }

  SplitEntryModel copyWith({
    String? id,
    String? friendName,
    String? kind,
    String? paidBy,
    double? totalAmount,
    double? myShare,
    double? friendShare,
    String? splitMethod,
    String? categoryId,
    String? accountId,
    String? note,
    int? date,
    int? dueDate,
    String? linkedTxId,
  }) {
    return SplitEntryModel(
      id: id ?? this.id,
      friendName: friendName ?? this.friendName,
      kind: kind ?? this.kind,
      paidBy: paidBy ?? this.paidBy,
      totalAmount: totalAmount ?? this.totalAmount,
      myShare: myShare ?? this.myShare,
      friendShare: friendShare ?? this.friendShare,
      splitMethod: splitMethod ?? this.splitMethod,
      categoryId: categoryId ?? this.categoryId,
      accountId: accountId ?? this.accountId,
      note: note ?? this.note,
      date: date ?? this.date,
      dueDate: dueDate ?? this.dueDate,
      linkedTxId: linkedTxId ?? this.linkedTxId,
    );
  }

  factory SplitEntryModel.fromMap(String id, Map<String, dynamic> data) {
    final rawKind = (data['kind'] ?? 'expense').toString();
    final kind = (rawKind == 'settlement' || rawKind == 'bad_debt')
        ? rawKind
        : 'expense';
    final paidBy = data['paidBy'] == 'friend' ? 'friend' : 'me';
    return SplitEntryModel(
      id: id,
      friendName: (data['friendName'] ?? '').toString(),
      kind: kind,
      paidBy: paidBy,
      totalAmount: (data['totalAmount'] ?? 0).toDouble(),
      myShare: (data['myShare'] ?? 0).toDouble(),
      friendShare: (data['friendShare'] ?? 0).toDouble(),
      splitMethod: (data['splitMethod'] ?? 'equal').toString(),
      categoryId: (data['categoryId'] ?? '').toString(),
      accountId: (data['accountId'] ?? '').toString(),
      note: (data['note'] ?? '').toString(),
      date: (data['date'] ?? 0) as int,
      dueDate: data['dueDate'] as int?,
      linkedTxId: data['linkedTxId'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'friendName': friendName,
      'kind': kind,
      'paidBy': paidBy,
      'totalAmount': totalAmount,
      'myShare': myShare,
      'friendShare': friendShare,
      'splitMethod': splitMethod,
      'categoryId': categoryId,
      'accountId': accountId,
      'note': note,
      'date': date,
      if (dueDate != null) 'dueDate': dueDate,
      if (linkedTxId != null) 'linkedTxId': linkedTxId,
    };
  }
}

/// Aggregated 1-on-1 balance and history for a single friend.
class FriendSplitSummary {
  final String friendKey;
  final String displayName;
  final double netBalance;
  final List<SplitEntryModel> entries;
  final int lastActivityDate;
  final int? nearestDueDate;

  const FriendSplitSummary({
    required this.friendKey,
    required this.displayName,
    required this.netBalance,
    required this.entries,
    required this.lastActivityDate,
    this.nearestDueDate,
  });

  bool get isSettled => netBalance.abs() <= 0.009;
  bool get friendOwesMe => netBalance > 0.009;
  bool get iOweFriend => netBalance < -0.009;

  /// Groups raw [splitEntries] into sorted [FriendSplitSummary] objects
  /// (unsettled friends first, then most recent activity).
  static List<FriendSplitSummary> groupByFriend(List<SplitEntryModel> splitEntries) {
    final buckets = <String, List<SplitEntryModel>>{};
    for (final entry in splitEntries) {
      final key = entry.friendKey;
      if (key.isEmpty) continue;
      buckets.putIfAbsent(key, () => []).add(entry);
    }

    final summaries = <FriendSplitSummary>[];
    for (final mapEntry in buckets.entries) {
      final list = List<SplitEntryModel>.from(mapEntry.value)
        ..sort((a, b) => b.date.compareTo(a.date));
      double net = 0.0;
      int? nearestDue;
      for (final e in list) {
        net += e.balanceDelta;
        if (e.kind == 'expense' && e.dueDate != null) {
          if (nearestDue == null || e.dueDate! < nearestDue) {
            nearestDue = e.dueDate;
          }
        }
      }
      summaries.add(
        FriendSplitSummary(
          friendKey: mapEntry.key,
          displayName: list.first.friendName.trim(),
          netBalance: net.abs() <= 0.009 ? 0.0 : net,
          entries: list,
          lastActivityDate: list.first.date,
          nearestDueDate: net.abs() <= 0.009 ? null : nearestDue,
        ),
      );
    }

    summaries.sort((a, b) {
      if (a.isSettled != b.isSettled) {
        return a.isSettled ? 1 : -1;
      }
      return b.lastActivityDate.compareTo(a.lastActivityDate);
    });
    return summaries;
  }
}

/// Sentinel [BudgetModel.categoryId] representing the overall monthly budget.
/// Note: Firestore forbids document IDs matching `__.*__`, so do not wrap in underscores.
const String kOverallBudgetCategoryId = 'overall';

/// Monthly spending limit for either all expenses ([kOverallBudgetCategoryId])
/// or a single expense [CategoryModel].
class BudgetModel {
  final String id;
  final String categoryId;
  final double monthlyLimit;
  final bool excludeBadDebt;
  final int updatedAt;

  const BudgetModel({
    required this.id,
    required this.categoryId,
    required this.monthlyLimit,
    this.excludeBadDebt = true,
    required this.updatedAt,
  });

  bool get isOverall =>
      categoryId == kOverallBudgetCategoryId || categoryId == '__overall__';

  BudgetModel copyWith({
    String? id,
    String? categoryId,
    double? monthlyLimit,
    bool? excludeBadDebt,
    int? updatedAt,
  }) {
    return BudgetModel(
      id: id ?? this.id,
      categoryId: categoryId ?? this.categoryId,
      monthlyLimit: monthlyLimit ?? this.monthlyLimit,
      excludeBadDebt: excludeBadDebt ?? this.excludeBadDebt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory BudgetModel.fromMap(String id, Map<String, dynamic> data) {
    final rawExclude = data['excludeBadDebt'];
    final excludeBadDebt = rawExclude == null
        ? true
        : (rawExclude == true || rawExclude == 1);
    return BudgetModel(
      id: id,
      categoryId: (data['categoryId'] ?? id).toString(),
      monthlyLimit: (data['monthlyLimit'] ?? 0).toDouble(),
      excludeBadDebt: excludeBadDebt,
      updatedAt: (data['updatedAt'] ?? 0) as int,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'categoryId': categoryId,
      'monthlyLimit': monthlyLimit,
      'excludeBadDebt': excludeBadDebt,
      'updatedAt': updatedAt,
    };
  }
}

/// Computed monthly progress snapshot for a [BudgetModel].
class BudgetProgress {
  final BudgetModel budget;
  final CategoryModel? category;
  final double spent;
  final int daysRemaining;
  final bool isCurrentMonth;

  const BudgetProgress({
    required this.budget,
    required this.category,
    required this.spent,
    required this.daysRemaining,
    required this.isCurrentMonth,
  });

  double get remaining => budget.monthlyLimit - spent;
  double get progress =>
      budget.monthlyLimit > 0 ? spent / budget.monthlyLimit : 0.0;
  bool get isOverBudget => spent > budget.monthlyLimit + 0.009;
  bool get isNearLimit => !isOverBudget && progress >= 0.75;
  double get dailySafeSpend =>
      (isCurrentMonth && remaining > 0 && daysRemaining > 0)
          ? remaining / daysRemaining
          : 0.0;

  /// Computes progress snapshots for every budget in [budgets] for [month].
  static List<BudgetProgress> computeForMonth({
    required List<BudgetModel> budgets,
    required List<TransactionModel> transactions,
    required List<CategoryModel> categories,
    required DateTime month,
    DateTime? now,
  }) {
    if (budgets.isEmpty) return const [];

    final refNow = now ?? DateTime.now();
    final isCurrentMonth =
        month.year == refNow.year && month.month == refNow.month;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final daysRemaining = isCurrentMonth
        ? (daysInMonth - refNow.day + 1).clamp(1, 31)
        : 0;

    final catById = {for (final c in categories) c.id: c};
    final badDebtCatIds = <String>{
      for (final c in categories)
        if (c.type == 'expense' &&
            (c.name.trim().toLowerCase() == 'bad debt' ||
                c.name.trim().toLowerCase() == 'bad debts'))
          c.id,
    };

    double totalSpentAll = 0.0;
    double totalSpentNoBadDebt = 0.0;
    final spentByCat = <String, double>{};

    for (final tx in transactions) {
      if (tx.type != 'expense') continue;
      final d = DateTime.fromMillisecondsSinceEpoch(tx.date);
      if (d.year != month.year || d.month != month.month) continue;

      totalSpentAll += tx.amount;
      if (!badDebtCatIds.contains(tx.categoryId)) {
        totalSpentNoBadDebt += tx.amount;
      }
      spentByCat[tx.categoryId] = (spentByCat[tx.categoryId] ?? 0.0) + tx.amount;
    }

    final results = <BudgetProgress>[];
    for (final b in budgets) {
      if (b.isOverall) {
        results.add(
          BudgetProgress(
            budget: b,
            category: null,
            spent: b.excludeBadDebt ? totalSpentNoBadDebt : totalSpentAll,
            daysRemaining: daysRemaining,
            isCurrentMonth: isCurrentMonth,
          ),
        );
      } else {
        final cat = catById[b.categoryId];
        if (cat == null) continue;
        results.add(
          BudgetProgress(
            budget: b,
            category: cat,
            spent: spentByCat[b.categoryId] ?? 0.0,
            daysRemaining: daysRemaining,
            isCurrentMonth: isCurrentMonth,
          ),
        );
      }
    }

    // Overall first, then highest progress % first.
    results.sort((a, b) {
      if (a.budget.isOverall != b.budget.isOverall) {
        return a.budget.isOverall ? -1 : 1;
      }
      return b.progress.compareTo(a.progress);
    });
    return results;
  }
}

/// Represents a followed Ducat user or a manual offline friend for quick 1-on-1 splits.
class FriendModel {
  final String id;
  final String name;
  final String username;
  final String email;
  final String? linkedUid;
  final int createdAt;

  const FriendModel({
    required this.id,
    required this.name,
    this.username = '',
    this.email = '',
    this.linkedUid,
    required this.createdAt,
  });

  bool get isAppUser => linkedUid != null && linkedUid!.isNotEmpty;
  String get friendKey => name.trim().toLowerCase();

  FriendModel copyWith({
    String? id,
    String? name,
    String? username,
    String? email,
    String? linkedUid,
    int? createdAt,
  }) {
    return FriendModel(
      id: id ?? this.id,
      name: name ?? this.name,
      username: username ?? this.username,
      email: email ?? this.email,
      linkedUid: linkedUid ?? this.linkedUid,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  factory FriendModel.fromMap(String id, Map<String, dynamic> data) {
    return FriendModel(
      id: id,
      name: (data['name'] ?? '').toString(),
      username: (data['username'] ?? '').toString(),
      email: (data['email'] ?? '').toString(),
      linkedUid: data['linkedUid'] as String?,
      createdAt: (data['createdAt'] ?? 0) as int,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'username': username,
      'email': email,
      if (linkedUid != null && linkedUid!.isNotEmpty) 'linkedUid': linkedUid,
      'createdAt': createdAt,
    };
  }
}

const List<String> kStarterAccountNames = ['Bank', 'Cash'];

const List<({String name, String icon, String type})> kStarterCategorySpecs = [
  // Common expense categories
  (name: 'Food & Dining', icon: '🍔', type: 'expense'),
  (name: 'Groceries', icon: '🛒', type: 'expense'),
  (name: 'Transport', icon: '🚌', type: 'expense'),
  (name: 'Shopping', icon: '🛍️', type: 'expense'),
  (name: 'Bills & Utilities', icon: '⚡', type: 'expense'),
  (name: 'Rent & Housing', icon: '🏠', type: 'expense'),
  (name: 'Health', icon: '⚕️', type: 'expense'),
  (name: 'Entertainment', icon: '🎮', type: 'expense'),
  // Common income categories
  (name: 'Salary', icon: '💰', type: 'income'),
  (name: 'Freelance', icon: '💻', type: 'income'),
  (name: 'Rewards & Cashback', icon: '🎁', type: 'income'),
  (name: 'Other Income', icon: '💵', type: 'income'),
];

class StarterSeedData {
  final List<Account> accounts;
  final List<CategoryModel> categories;

  const StarterSeedData({required this.accounts, required this.categories});
}

/// Builds default zero-balance Bank & Cash accounts and common Income/Expense
/// categories for a brand-new user.
StarterSeedData buildStarterData({
  required String Function() nextId,
  int? nowMs,
}) {
  final createdAt = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  final accounts = [
    for (int i = 0; i < kStarterAccountNames.length; i++)
      Account(
        id: nextId(),
        name: kStarterAccountNames[i],
        balance: 0.0,
        createdAt: createdAt + i,
        position: i,
      ),
  ];
  final categories = [
    for (final spec in kStarterCategorySpecs)
      CategoryModel(
        id: nextId(),
        name: spec.name,
        icon: spec.icon,
        type: spec.type,
      ),
  ];
  return StarterSeedData(accounts: accounts, categories: categories);
}
