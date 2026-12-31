# Ducat Code Audit Fix Plan

A phased plan to resolve the **1 Critical (Architectural)** and **5 Moderate** findings from the post-Quick-Wins audit while **keeping all `BackdropFilter` widgets and blur settings completely untouched**.

---

## Summary of Scope & Phases

| Phase | Target Findings | Risk | Scope |
|---|---|---|---|
| **Phase 1** | `ProfileScreen` controller leak + 3 unoptimized `Image.asset` calls | Low | 3 files |
| **Phase 2** | Remaining `!.` force-unwraps & unchecked `as` casts across UI, services, `LocalStore`, `AppProvider` | Low–Med | 8 files |
| **Phase 3** | Unbounded eager `Column + .map()` lists + `public_profiles` raw email privacy hygiene | Medium | 5 files + Firestore Rules |
| **Phase 4** | **Critical:** Encapsulate mutable lists & split `AppProvider` (~2,619 lines) into focused modules | High (Staged) | Provider + Service layer |

---

## Phase 1 — Immediate Leak & Image Decoding Fixes

### 1.1 Fix `TextEditingController` Leak in `ProfileScreen._showEditNameDialog`

- **Where:** `lib/ui/screens/profile_screen.dart:1003-1052`
- **Issue:** `controller` is created inside `_showEditNameDialog` and never disposed when the dialog closes (even on Barrier/Back dismiss). Note that `_showClaimUsernameDialog` directly above it (line `1000`) already chains `.whenComplete(controller.dispose)`.
- **Fix:** Chain `.whenComplete(controller.dispose)` on `showDialog(...)`:

```dart
// lib/ui/screens/profile_screen.dart
Future<void> _showEditNameDialog(
  BuildContext context,
  AppProvider provider,
  String currentName,
) async {
  final TextEditingController controller =
      TextEditingController(text: currentName);
  return showDialog(
    context: context,
    builder: (context) {
      // ... unchanged dialog tree ...
    },
  ).whenComplete(controller.dispose);
}
```

### 1.2 Add `cacheWidth` / `cacheHeight` to Remaining 3 `Image.asset` Calls

Add `3×` logical display dimensions so Flutter decodes small bitmaps instead of holding full source PNG buffers in the image cache:

1. **`lib/ui/components/blur_button.dart:107`** (displayed at `22 × 22`):
   ```dart
   final imgPath = widget.imagePath;
   if (imgPath != null) ...[
     Image.asset(
       imgPath,
       width: 22,
       height: 22,
       cacheWidth: 66,
       cacheHeight: 66,
     ),
     const SizedBox(width: 10),
   ] else if (widget.icon != null) ...[
   ```
2. **`lib/ui/components/transaction_details_dialog.dart:108 & 122`** (displayed at `20 × 20`):
   ```dart
   // Line 108 (delete.png) and Line 122 (edit1.png)
   Image.asset(
     'assets/delete.png', // and 'assets/edit1.png'
     color: Colors.white,
     width: 20,
     height: 20,
     cacheWidth: 60,
     cacheHeight: 60,
   )
   ```

---

## Phase 2 — Null Safety (`!.`) & Checked Type Conversions (`as`)

### 2.1 Quick UI & Service Bang (`!.`) Removals

| File & Line | Current | Replacement |
|---|---|---|
| `lib/ui/components/validation_dialog.dart:70` | `if (message == null \|\| message!.trim().isEmpty)` | `final msg = message; if (msg == null \|\| msg.trim().isEmpty)` |
| `lib/ui/components/add_transaction_form.dart:110` | `final matched = widget.prefill != null ? _matchAccount(provider.accounts, widget.prefill!.accountHint) : provider.accounts.first;` | `final prefill = widget.prefill; final matched = prefill != null ? _matchAccount(provider.accounts, prefill.accountHint) : provider.accounts.first;` |
| `lib/ui/components/budgets/budget_edit_dialog.dart:58` | `text: widget.existingBudget != null ? widget.existingBudget!.monthlyLimit.toStringAsFixed(0) : '',` | `text: widget.existingBudget?.monthlyLimit.toStringAsFixed(0) ?? '',` |
| `lib/ui/screens/categories_screen.dart:101` | `for (final p in progressList) if (p.category != null) p.category!.id: p,` | `for (final p in progressList) if (p.category case final cat?) cat.id: p,` |
| `lib/services/financial_ai_assistant.dart:554` | `'${p.category!.icon} ${p.category!.name}: ...'` | `if (p.category case final cat?) '${cat.icon} ${cat.name}: ...'` |

### 2.2 Eliminate Unchecked Chart Map Casts in `AnalyticsScreen`

- **Where:** `lib/ui/screens/analytics_screen.dart:919-940`
- **Issue:** Raw `as double`, `as Color`, and `as String` casts on `_chartData[index]` will throw a `TypeError` if any key is `null`, an `int` (e.g., `0` instead of `0.0`), or omitted.
- **Fix:** Replace raw map indexing with a typed `_CategoryChartDatum` model (or safe fallback parsing if keeping the map intermediate):

```dart
final item = _chartData[index];
final percentage = (item['percentage'] as num?)?.toDouble() ?? 0.0;
final amount = (item['amount'] as num?)?.toDouble() ?? 0.0;
final color = item['color'] is Color
    ? item['color'] as Color
    : Colors.white70;
final name = (item['name'] ?? 'Unknown').toString();
final icon = (item['icon'] ?? '📦').toString();
final categoryId = (item['id'] ?? '').toString();
```

*(Long-term: change `List<Map<String, dynamic>> _chartData` in `AnalyticsScreen` to a small immutable `class _CategoryChartSlice` so zero map casts exist.)*

### 2.3 Guard SQLite & Legacy JSON Row Decoding in `LocalStore`

- **Where:** `lib/services/local_store.dart:242, 251, 260, 420, 477, 534, 591, 648, 733, 812, 924`
- **Issue:** Calls `m['id'] as String` unconditionally across table reads and legacy JSON migration. Any corrupt row with `id == null` or non-String `id` aborts the entire table load.
- **Fix:** Add one private helper in `local_store.dart` and reuse it at all 11 sites:

```dart
static String? _readRowId(Map<String, dynamic> row) {
  final raw = row['id'];
  if (raw == null) return null;
  final id = raw.toString().trim();
  return id.isEmpty ? null : id;
}
```

Example usage on table reads (`whereType` / `expand` or `for` loop):

```dart
final result = <Account>[];
for (final row in rows) {
  final id = _readRowId(row);
  if (id == null) continue;
  result.add(Account.fromMap(id, row));
}
return result;
```

### 2.4 Harden `user!.uid` and `as` Casts in `AppProvider`

- **Where:** `lib/providers/app_provider.dart`
  - **Null-assert `user!.uid` across `await` boundaries:** lines `569, 651, 874, 937, 2135–2139, 2177, 2393–2421` (if `logout()` runs concurrently while an async Firestore call resumes, `user` becomes `null` and `user!.uid` crashes).
  - **`Future.wait` dynamic list casts:** lines `601-607` (`results[0] as List<Account>`, etc.).
  - **Delta queue map casts:** lines `888-894` (`delta['collection'] as String`, `delta['id'] as String`, `delta['op'] as String`, `delta['data'] as Map`).
  - **Photo base64 cast:** line `2529` (`data['photoBase64'] as String`).

- **Fixes:**
  1. Capture `final uid = user?.uid; if (uid == null) return;` **before** Firestore calls (especially before `await` gaps in `updateCurrency`, `_restoreFromCloud`, `_flushDeltasToFirestore`, `_pushToFirestore`, `importTransactionsCSV`, and `clearAllData`).
  2. Replace `Future.wait([...])` + `results[i] as List<T>` at lines `590-607` with typed local futures so Dart infers exact types with zero `as` casts:
     ```dart
     final accountsFut = LocalStore.loadAccounts();
     final txFut = LocalStore.loadTransactions();
     final catFut = LocalStore.loadCategories();
     final debtsFut = LocalStore.loadDebts();
     final splitsFut = LocalStore.loadSplitEntries();
     final budgetsFut = LocalStore.loadBudgets();
     final friendsFut = LocalStore.loadFriends();
     await Future.wait([
       accountsFut, txFut, catFut, debtsFut, splitsFut, budgetsFut, friendsFut,
     ]);
     final localAccounts = await accountsFut;
     final localTransactions = await txFut;
     // ...
     ```
  3. At lines `888-894` (`_flushDeltasToFirestore`):
     ```dart
     final col = delta['collection']?.toString() ?? '';
     var docId = delta['id']?.toString() ?? '';
     final op = delta['op']?.toString() ?? '';
     if (col.isEmpty || docId.isEmpty || op.isEmpty) continue;
     final rawData = delta['data'];
     final data = rawData is Map ? Map<String, dynamic>.from(rawData) : null;
     ```
  4. At line `2529` (`_restorePhotoFromFirestore`):
     ```dart
     final rawPhoto = data?['photoBase64'];
     if (rawPhoto is! String || rawPhoto.isEmpty) return;
     final base64Str = rawPhoto;
     ```

---

## Phase 3 — Lazy List Rendering & `public_profiles` Privacy Hygiene

### 3.1 Replace Unbounded `SingleChildScrollView + Column + .map()` With Slivers / Builders

First, separate genuinely unbounded lists from naturally capped UI blocks:
- **Unbounded (Fix these):**
  1. `lib/ui/screens/categories_screen.dart:484` (`activeCategories.map(...)` inside `SingleChildScrollView`): Convert outer `SingleChildScrollView` + `Column` to `CustomScrollView` with `SliverToBoxAdapter` (for the Add Category card + tabs) and `SliverList.builder` (for `activeCategories`), or `ListView.builder(shrinkWrap: true, physics: NeverScrollableScrollPhysics())` -> **prefer `CustomScrollView` + `SliverList.builder`** so viewport recycling actually works without `shrinkWrap`.
  2. `lib/ui/screens/categories_screen.dart:834` (emoji picker sheet `group.emojis.map(...)`): Note the outer list at line `808` is already a `ListView.builder` over groups (~6–8 categories); if each group stays ~8–15 emojis, `Wrap` is reasonable, or replace `Wrap` with `SliverGrid` / `GridView.builder` inside a `CustomScrollView` if emoji counts grow.
  3. `lib/ui/components/splits/friends_dialog.dart:367 & 475` (`_results.map(...)` and `friends.map(...)` inside `SingleChildScrollView`): Convert the body inside `GlassModalDialog` to a constrained `CustomScrollView` (with `SliverToBoxAdapter` for search bar + manual-add row, `SliverList.builder` for `_results`, and `SliverList.builder` for `friends`).
  4. `lib/ui/components/ask_your_money_section.dart:303` (`dayTrans.map(...)` inside date-grouped transaction modal): Flatten `(DateHeader | TransactionModel)` items into a single typed list and render via `ListView.builder`, ensuring large multi-hundred-transaction search results stay O(visible items).
  5. `lib/ui/components/ask_your_money_section.dart:877` (`result.monthlySeries.map(...)`): If querying multi-year history, swap for `ListView.builder(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), itemCount: result.monthlySeries.length, ...)` or cap/window when series > 12 months.
- **Naturally bounded (Leave as-is):**
  - `ask_your_money_section.dart:557` (`FinancialAiAssistant.suggestedQuestions` — fixed small chip bar).
  - `ask_your_money_section.dart:806` (`result.categoryBreakdown.take(4)` — capped at 4 items).
  - `ask_your_money_section.dart:983` (`result.insights` — ~5 short summary lines).

### 3.2 Remove Raw `email` From `public_profiles` (Privacy Hygiene)

- **Where:** `lib/providers/app_provider.dart:113-295` and `firestore.rules:9-13`
- **Issue:** Currently `_publishPublicProfile()` writes `'email'` and `'emailLower'` into `public_profiles/{uid}` (`allow read: if request.auth != null;`), and `searchAppUsers()` performs prefix queries (`isGreaterThanOrEqualTo` / `isLessThanOrEqualTo`) on `emailLower`. Any signed-in user can enumerate or prefix-probe other users' personal email addresses.
- **Fix Plan:**
  1. **Remove `email` & `emailLower` from `_publishPublicProfile()` and `claimUsername()`** (`app_provider.dart:131-147, 216-226`) — publish only `uid`, `name`, `nameLower`, `username`, `usernameLower`, `updatedAt`. *(Optionally, if exact email match is desired later for contact discovery, store only a domain-separated SHA-256 `emailHash` using `crypto`, never raw email.)*
  2. **Remove the `emailLower` prefix query from `searchAppUsers()`** (`app_provider.dart:270-285`) so discovery searches strictly by exact `@username`, `usernameLower` prefix, and `nameLower` prefix. Remove `email` fallback display in `searchAppUsers()` result mapping.
  3. **Tighten `firestore.rules`** so `public_profiles/{userId}` validates schema fields on write (cannot inject unexpected PII fields) and rejects `email` / `emailLower` keys on future writes:
     ```javascript
     match /public_profiles/{userId} {
       allow read: if request.auth != null;
       allow create, update: if request.auth != null
         && request.auth.uid == userId
         && !('email' in request.resource.data)
         && !('emailLower' in request.resource.data)
         && request.resource.data.uid == userId;
       allow delete: if request.auth != null && request.auth.uid == userId;
     }
     ```
  4. **Data cleanup (one-time or background):** When existing users next open the app and `_publishPublicProfile()` runs, switch `.set({...}, SetOptions(merge: true))` to full `.set({...})` (without `merge: true`) so legacy `email`/`emailLower` fields are overwritten/deleted on their `public_profiles/{uid}` document automatically.

---

## Phase 4 — Critical Architectural Refactor: Modularizing `AppProvider`

- **Where:** `lib/providers/app_provider.dart` (~2,619 lines)
- **Issue:**
  1. **Public mutable state:** `accounts`, `transactions`, `categories`, `debts`, `splitEntries`, `budgets`, and `friends` are public `List<T>` fields. Any widget can mutate `.add()` / `.clear()` / `[i] = ...` directly, bypassing SQLite writes, delta queuing, cache invalidation (`_cachedSplitsRef`, `_cachedBudgetRef`), and `notifyListeners()`.
  2. **God Class responsibilities:** Auth/profile, onboarding, delta sync + Firestore full restore, CSV import/export, accounts/transactions/categories CRUD, budgets, splits/friends, and debt migration all live in one `ChangeNotifier`.

### Step 4A — Encapsulate Mutable State First (Zero UI Breakage)

1. Make all 7 domain lists private inside `AppProvider` and expose `UnmodifiableListView<T>` getters:
   ```dart
   import 'dart:collection';

   final List<Account> _accounts = [];
   final List<TransactionModel> _transactions = [];
   final List<CategoryModel> _categories = [];
   final List<DebtModel> _debts = [];
   final List<SplitEntryModel> _splitEntries = [];
   final List<BudgetModel> _budgets = [];
   final List<FriendModel> _friends = [];

   UnmodifiableListView<Account> get accounts => UnmodifiableListView(_accounts);
   UnmodifiableListView<TransactionModel> get transactions =>
       UnmodifiableListView(_transactions);
   // ... same for categories, debts, splitEntries, budgets, friends
   ```
2. Replace internal `splitEntries = ...` reassignments with `_replaceSplitEntries(List<SplitEntryModel> next)` (and equivalent helpers for each list) that copy/swap cleanly and invalidate derived caches deterministically.
3. Run `flutter analyze` & smoke-test all mutation flows to confirm zero callers mutate `provider.<list>` directly.

### Step 4B — Extract Cohesive Modules (Strangler Pattern)

Keep `AppProvider` as a slim coordinator (or migrate incrementally with `MultiProvider` / `ChangeNotifierProxyProvider`) by extracting 5 pure services/sub-controllers first, **without breaking `context.select((AppProvider p) => ...)` callers**:

| New Module | Extracted From (`AppProvider` lines) | Responsibility |
|---|---|---|
| `lib/services/sync_service.dart` | `_enqueueDelta`, `_scheduleSyncToCloud`, `_flushDeltasToFirestore`, `_pushToFirestore`, `_restoreFromCloud`, `syncOnline` | Offline delta queue, connectivity listener, debounced Firestore batching, full restore |
| `lib/services/csv_service.dart` | `exportTransactionsCSV`, `importTransactionsCSV`, `_csvDateFormats` | Pure CSV parsing, column mapping, and share/export |
| `lib/services/social_directory_service.dart` | `claimUsername`, `_publishPublicProfile`, `searchAppUsers`, `followAppUser`, `_restorePhotoFromFirestore` | Firestore `usernames` & `public_profiles` transactions, photo sync |
| `lib/providers/splits_controller.dart` | `friendSplitSummaries`, `unsettledSplitsCount`, `allSplitFriendChoices`, `addSplitExpense`, `settleUpWithFriend`, `writeOffSplitBadDebt`, `deleteSplitEntry`, `deleteFriendAndSplits`, `addManualFriend`, `removeFriend`, `_migrateDebtsToSplitsIfNeeded` | 1-on-1 ledger math, Bad Debt write-offs, friend lifecycle |
| `lib/providers/budgets_controller.dart` | `setBudget`, `removeBudget`, `getBudgetsProgressForMonth` + month cache | Budget CRUD and monthly progress aggregation |

**Recommended execution order for Step 4B:**
1. Extract stateless/IO services first (`CsvService`, `SocialDirectoryService`, `SyncService`) — `AppProvider` simply delegates to them, keeping every existing widget call site 100% unchanged.
2. Extract `SplitsController` and `BudgetsController` (either delegated from `AppProvider` at first, or provided directly via `MultiProvider` once verified).
3. Shrink `AppProvider` down to core ledger state (`accounts`, `transactions`, `categories`, `currency`, `currentDate`) + orchestration (~500–700 lines instead of ~2,619 lines).

---

## Verification Plan

1. **Static analysis (after each phase):** Run `flutter analyze` and verify zero new errors/warnings.
2. **Audit re-scan:** Re-run regex/AST checks verifying:
   - `TextEditingController` created vs. disposed parity in `profile_screen.dart`.
   - Zero `Image.asset` calls missing `cacheWidth` / `cacheHeight`.
   - Reduced `!.` and unchecked `as` counts across all modified files.
   - Zero `email` / `emailLower` writes to `public_profiles`.
3. **Runtime / Device Smoke Test:**
   - **Phase 1:** Open Profile -> Edit Display Name -> dismiss via Cancel/back & Save -> check no controller exceptions.
   - **Phase 2:** Open Analytics charts, Transaction details, Categories, Budgets, Add Transaction from bank-alert prefill, and Ask Your Money budget query.
   - **Phase 3:** Search `@username` in Split Friends dialog, verify manual friend add/delete, scroll large Category/Transaction lists smoothly, and verify updated `firestore.rules` in Firebase Console / CLI (`firebase deploy --only firestore:rules`).
   - **Phase 4:** Test offline add/edit/delete -> reconnect auto-sync, CSV export/import, and Split Settle Up / Bad Debt flows.
   - **Invariant check:** Visually confirm all glass cards, modals, bottom sheets, and navigation bars retain identical `BackdropFilter` appearance.
