# 1-on-1 Split Feature Plan (Replacing Lent & Borrowed)

A plan to replace Ducat's separate **Lent / Borrowed** (`DebtModel`) feature with a unified, **Splitwise-style 1-on-1 expense splitting** system featuring:

- Running **net balance per friend** (*owes you* / *you owe* / *settled up*).
- **Settle Up** (full or partial payment) to clear balances cleanly.
- **Automatic Bad Debt logging** when a friend will not pay back (reusing Ducat's existing `Bad Debt` `💸` expense category logic without double-deducting account balances).
- **100% offline-first** storage using the existing SQLite + user-scoped Firestore sync (`firestore.rules` already permits `users/{userId}/{document=**}`).

---

## 1. How Lent & Borrowed Unify Into Split

Every old debt scenario becomes a single `SplitEntryModel` type:

| Scenario | Paid By | Split Breakdown | Friend's Net Delta | Account Balance | Analytics Spending / Income |
|---|---|---|---|---|---|
| **Dinner ₹1,000, split equally** | You | You ₹500, Friend ₹500 | Friend owes you **+₹500** | **−₹1,000** | Expense **₹500** (your share) |
| **Dinner ₹1,000, custom/exact** | You | You ₹300, Friend ₹700 | Friend owes you **+₹700** | **−₹1,000** | Expense **₹300** |
| **Friend paid ₹1,000, split equally** | Friend | You ₹500, Friend ₹500 | You owe friend **−₹500** | **₹0** (no cash left your account) | Expense **₹500** (optional toggle) |
| **Lent ₹500 (pure IOU)** | You | You ₹0, Friend ₹500 | Friend owes you **+₹500** | **−₹500** | Expense **₹0** |
| **Borrowed ₹500 (pure IOU)** | Friend | You ₹500, Friend ₹0 | You owe friend **−₹500** | **+₹500** (if received into account) | Income **₹0** |
| **Settle Up: Friend paid you ₹500** | Friend → You | Settlement entry | Reduces owed by **−₹500** | **+₹500** (if account linked) | Income **₹0** |
| **Settle Up: You paid friend ₹500** | You → Friend | Settlement entry | Reduces you-owe by **+₹500** | **−₹500** (if account linked) | Expense **₹0** |
| **Write off Bad Debt (₹500)** | Forgiven | `bad_debt` settlement entry | Clears **+₹500** owed to **₹0** | **₹0** (already deducted earlier) | Expense **+₹500** (`Bad Debt` 💸) |

### Sign Convention (Net Balance per Friend)
- **Positive (`+`)** → Friend owes **you** (green / receivable)
- **Negative (`−`)** → **You** owe friend (red / payable)
- **Zero (`0`)** → **Settled up**

`netBalance(friend) = Σ (friendShare when paidBy == 'me') − Σ (myShare when paidBy == 'friend') − Σ (settlements received) + Σ (settlements paid) − Σ (bad_debt write-offs)`

*(Match friend names case-insensitively on trimmed strings, or normalize with a `friendKey` = `friendName.trim().toLowerCase()` so `"Rahul"` and `"rahul"` always merge into one running balance.)*

---

## 2. Data Model (`lib/models/models.dart`)

Replace `DebtModel` (after migration) with `SplitEntryModel`:

```dart
class SplitEntryModel {
  final String id;
  final String friendName;       // Display name, e.g. "Rahul"
  final String kind;             // 'expense' | 'settlement' | 'bad_debt'
  final String paidBy;           // 'me' | 'friend'
  final double totalAmount;      // Full bill or settlement amount
  final double myShare;          // Your portion (0 for pure lent/settlements)
  final double friendShare;      // Friend's portion (0 for pure borrowed/settlements)
  final String splitMethod;      // 'equal' | 'exact' | 'percent' | 'full_friend' | 'full_me'
  final String categoryId;       // Optional category for analytics (e.g. Food)
  final String accountId;        // Linked account for cash flow (empty if balance unchanged)
  final String note;
  final int date;                // Epoch ms
  final int? dueDate;            // Optional reminder date (epoch ms)
  final String? linkedTxId;      // Optional linked TransactionModel id (e.g. auto bad-debt tx)

  // Helpers
  String get friendKey => friendName.trim().toLowerCase();

  /// Effect on friend's net balance (+ = they owe you, - = you owe them).
  double get balanceDelta {
    if (kind == 'expense') {
      return paidBy == 'me' ? friendShare : -myShare;
    }
    if (kind == 'settlement') {
      // Friend paying you lowers what they owe you; you paying friend lowers what you owe them.
      return paidBy == 'friend' ? -totalAmount : totalAmount;
    }
    // kind == 'bad_debt': forgives remaining positive amount friend owed you.
    return -totalAmount;
  }
}
```

### Derived Summary Object (in-memory)
```dart
class FriendSplitSummary {
  final String friendKey;
  final String displayName;
  final double netBalance;           // + they owe you, - you owe them, 0 settled
  final List<SplitEntryModel> entries;
  final int lastActivityDate;
  final int? nearestDueDate;

  bool get isSettled => netBalance.abs() <= 0.009;
  bool get friendOwesMe => netBalance > 0.009;
  bool get iOweFriend => netBalance < -0.009;
}
```

---

## 3. Storage & Sync (`lib/services/local_store.dart` + Firestore)

### SQLite Schema
Bump DB version and add `split_entries` table:

```sql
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
);

CREATE INDEX IF NOT EXISTS idx_split_date ON split_entries(date DESC);
CREATE INDEX IF NOT EXISTS idx_split_friend ON split_entries(friendName);
```

- Add `upsertSplitEntry`, `deleteSplitEntry`, `saveSplitEntries`, `loadSplitEntries`.
- Follow Ducat's existing incremental write pattern (`upsert`/`delete` for single edits; `saveSplitEntries` only for full sync/import).

### Firestore Sync
- Store under `users/{userId}/split_entries/{id}` using the existing `_enqueueDelta` queue and `_scheduleSyncToCloud()` pipeline in `lib/providers/app_provider.dart`.
- No changes needed in `firestore.rules` (line 4 already allows `users/{userId}/{document=**}`).

---

## 4. Automatic Bad Debt Flow

Reuse Ducat's proven pattern from `writeOffBadDebt` (`lib/providers/app_provider.dart:902-973`):

When the user taps **Settle Up** on a friend whose `netBalance > 0` (they owe you) and chooses **"Mark as Bad Debt (Won't pay back)"** (full remaining or partial uncollectible amount):

1. Compute `writeOffAmount` (clamped to `0 < amount <= friend.netBalance`).
2. Find existing expense category named `'Bad Debt'` / `'Bad Debts'`; if missing, auto-create:
   ```dart
   CategoryModel(id: newId, name: 'Bad Debt', icon: '💸', type: 'expense')
   ```
   *(Automatically renders the bundled 3D Fluent Emoji `money_with_wings.webp`!)*
3. Create a `SplitEntryModel` with:
   - `kind: 'bad_debt'`
   - `paidBy: 'friend'` (clears positive owed amount)
   - `totalAmount: writeOffAmount`
   - `note: 'Marked as Bad Debt${reason.isNotEmpty ? ' • $reason' : ''}'`
4. Auto-create a `TransactionModel`:
   - `type: 'expense'`
   - `amount: writeOffAmount`
   - `categoryId: badDebtCategory.id`
   - `accountId: linkedAccountId` (or first account, matching current behavior)
   - `note: 'Bad Debt - $friendName'`
   - **Do NOT deduct from account balance again** (cash already left when the bill was paid / money was lent).
5. Save `linkedTxId: badDebtTx.id` on the `bad_debt` split entry so deleting/undoing the write-off can cleanly offer to reverse the linked transaction too.
6. Persist category (if created), split entry, and transaction atomically to SQLite and enqueue Firestore deltas.

### Optional Undo Safeguard
Show a confirmation dialog before writing off (*"This will clear ₹X from Rahul's balance and log a Bad Debt expense. Your bank balance won't be deducted again."*) to prevent accidental taps.

---

## 5. Accounting & Analytics Integration

Make sure cash flow and spending never double-count:

1. **Account balances:**
   - Updated immediately by `totalAmount` when cash actually moves (you paid a bill, received a settlement, or paid a settlement).
   - **Not** touched when `kind == 'bad_debt'`.
2. **Transaction history & Analytics (`lib/ui/screens/analytics_screen.dart`):**
   - When adding a **shared expense you paid** with a category selected: log your personal share (`myShare`) as the expense transaction (or track `myShare` when aggregating analytics), while deducting the full `totalAmount` from your account — **or** log the `totalAmount` transaction linked with an internal note?  
     **Cleanest approach (no schema bloat on `TransactionModel`):**
     - Deduct full `totalAmount` from the selected `Account.balance` when `paidBy == 'me'`.
     - If `myShare > 0`, insert a linked `TransactionModel(amount: myShare, type: 'expense', ...)` (using `linkedTxId`) **without** re-deducting `account.balance` — that way Dashboard history and Analytics automatically show only **your true share**!
     - If `myShare == 0` (pure lend), insert **no** expense transaction until/unless it becomes `bad_debt`.
   - **Settlements** do **not** create income/expense transactions (they are pure balance transfers with your friend; account balance is updated directly).

---

## 6. Safe One-Time Migration From `DebtModel`

On startup inside `AppProvider._fetchUserData()` (once, guarded by a `SharedPreferences` flag like `ls_migrated_debts_to_splits_v1`):

For each existing `DebtModel d`:
1. Create a `SplitEntryModel` with:
   - `id: d.id` (idempotent!)
   - `friendName: d.personName`
   - `kind: 'expense'`
   - `paidBy: d.type == 'lent' ? 'me' : 'friend'`
   - `totalAmount: d.amount`
   - `myShare: d.type == 'borrowed' ? d.amount : 0`
   - `friendShare: d.type == 'lent' ? d.amount : 0`
   - `splitMethod: d.type == 'lent' ? 'full_friend' : 'full_me'`
   - `accountId: d.accountId`
   - `note: d.note`
   - `date: d.date`
   - `dueDate: d.dueDate`
2. If `d.paidAmount > 0`, create a corresponding `settlement` entry (id: `'${d.id}_settled'`, `totalAmount: d.paidAmount`, `paidBy: d.type == 'lent' ? 'friend' : 'me'`, `note: 'Migrated payment'`).
3. Keep the old `debts` Firestore/SQLite data untouched for one release as a safety backup, while reading/writing exclusively from `split_entries`. Remove legacy `DebtModel` code in a follow-up cleanup release.

---

## 7. UI Design (Reusing Existing Glass Components)

Keep everything consistent with Ducat's dark glass UI (`BaseCardWidget`, `GlassModalDialog`, `DropdownSelector`, `FluentEmoji`, `TactileScale`).

### A. Accounts Screen → **Splits** Section (replaces Lent/Borrowed)
File: `lib/ui/screens/accounts_screen.dart`

1. **Top Summary Card:**
   - **You are owed:** sum of positive friend net balances
   - **You owe:** sum of absolute negative friend net balances
   - **Net:** overall position
2. **Friend Rows (grouped by `friendKey`, sorted by unsettled first → latest activity):**
   - Friend name + net status badge (`Owes you ₹500`, `You owe ₹250`, or `Settled`) + nearest due date if any.
   - Tap to expand/open **Friend Ledger Modal** showing chronological 1-on-1 history (expenses, settlements, bad debt write-offs) with delete/edit actions.
   - Quick action buttons: **+ Add Split** and **Settle Up**.
3. **Add Split Modal:**
   - Friend name (with autocomplete chips from existing friends!)
   - Total amount
   - **Who paid?** Toggle: `You` | `Friend`
   - **Split method** chips:
     - `Equal` (50/50)
     - `Exact` (type custom `You` / `Friend` amounts, auto-validated to sum to total)
     - `Percent` (slider or input, auto-sums to 100%)
     - `Full (Friend owes)` *(old "Lent")*
     - `Full (You owe)` *(old "Borrowed")*
   - Optional Category (`DropdownSelector` with 3D `FluentEmoji`!) & Account (`DropdownSelector` + *"Update account balance"* toggle)
   - Optional Note & Due Date
4. **Settle Up Modal** (shown only when `!friend.isSettled`):
   - Displays exact direction (*"Rahul owes you ₹500"* or *"You owe Rahul ₹500"*).
   - Mode selector:
     - **Paid back** (default): pre-fills full `netBalance.abs()`, editable for partial payments, optional Account dropdown to credit/debit cash balance.
     - **Won't pay back (Bad Debt)** *(shown only when `friendOwesMe`)*: pre-fills remaining owed amount (editable for partial write-off), optional reason note, clearly explains *"Logs a Bad Debt 💸 expense automatically; account balance is not deducted again."*

### B. Optional Entry Point From `AddTransactionForm`
Later phase: add a subtle *"Split with friend"* toggle inside `lib/ui/components/add_transaction_form.dart` so users can split a bill right when logging a normal expense without switching tabs.

---

## 8. Files to Change (Mapped From Codebase Scan)

| File | Current Debt Refs | Change |
|---|---|---|
| `lib/models/models.dart` | 6 | Add `SplitEntryModel` + `FriendSplitSummary` (deprecate `DebtModel` after migration) |
| `lib/services/local_store.dart` | 31 | Add `split_entries` table, indexes, CRUD + migration helpers |
| `lib/providers/app_provider.dart` | 54 | Add `splitEntries`, `friendSummaries`, `addSplitExpense`, `settleUpWithFriend`, `writeOffSplitBadDebt`, `deleteSplitEntry`, and one-time migration from `debts` |
| `lib/ui/screens/accounts_screen.dart` | 47 | Replace `_PersonDebtGroup` / `_PartialPaymentDialog` / Lent-Borrowed UI with Splits summary, friend ledger, Add Split modal, and Settle Up (with Bad Debt option) |
| `lib/services/financial_ai_assistant.dart` | 16 | Update `_isDebtQuery` / `_handleDebtQuery` to read `FriendSplitSummary` / `SplitEntryModel` (so queries like *"who owes me?"* or *"how much does Rahul owe?"* keep working!) |
| `lib/ui/screens/analytics_screen.dart` | 11 | Ensure bad-debt/split queries reflect `splitEntries` cleanly |
| `lib/ui/components/ask_your_money_section.dart` | 7 | Pass `splitEntries` / summaries to `FinancialAiAssistant` |
| `lib/ui/components/feature_showcase_overlay.dart` | 1 | Update tour copy from Lent/Borrowed to 1-on-1 Splits |
| `test/models_test.dart` | 3 | Add unit tests for `SplitEntryModel.balanceDelta` and `FriendSplitSummary` |
| `test/local_store_test.dart` | 18 | Add CRUD + migration tests for `split_entries` |
| `test/financial_ai_assistant_test.dart` | 6 | Update/add debt query tests against split entries |

*(Note: `firestore.rules` requires **no changes**.)*

---

## 9. Phased Implementation Order

1. **Phase 1 — Model & Storage**
   - Add `SplitEntryModel` & `FriendSplitSummary` in `models.dart`.
   - Add `split_entries` table & CRUD methods in `local_store.dart`.
   - Add unit tests in `test/models_test.dart` and `test/local_store_test.dart`.
2. **Phase 2 — Provider Logic & Migration**
   - Implement `addSplitExpense`, `settleUpWithFriend`, `writeOffSplitBadDebt`, `deleteSplitEntry`, net-balance grouping, and idempotent migration from `debts` in `app_provider.dart`.
   - Keep `writeOffSplitBadDebt` creating/reusing `'Bad Debt'` (`💸`) category and linking `linkedTxId`.
3. **Phase 3 — UI (Splits Section + Modals)**
   - Extract split UI widgets into `lib/ui/components/splits/` (avoids bloating `accounts_screen.dart` further!).
   - Replace Lent/Borrowed section in `accounts_screen.dart` with Splits summary, Friend Ledger, Add Split modal, and Settle Up modal (including *"Won't pay back → Bad Debt"*).
4. **Phase 4 — AI Assistant, Analytics & Showcase**
   - Wire `FinancialAiAssistant`, `AskYourMoneySection`, `analytics_screen.dart`, and `feature_showcase_overlay.dart` to `splitEntries`.
   - Verify with unit tests.
5. **Phase 5 — Cleanup (Follow-Up Release)**
   - Remove deprecated `DebtModel`, old `debts` UI paths, and dead helpers once migration has run cleanly for users.

---

## 10. Edge Cases & Verification Checklist

- [ ] **Pure Lent / Pure Borrowed parity:** Old `"Lent ₹500"` migrates to `paidBy: 'me', friendShare: 500, myShare: 0` with identical balance.
- [ ] **Partial repayments:** Paying ₹200 against ₹500 leaves `+₹300` owed; settling the remaining ₹300 drops balance to `0` (`Settled`).
- [ ] **Overpayment / flip direction:** If Rahul owes ₹300 and gives you ₹500 (e.g., extra change), balance cleanly flips to **−₹200 (You owe Rahul)**.
- [ ] **Partial Bad Debt write-off:** Writing off ₹200 of ₹500 logs a ₹200 `Bad Debt` 💸 expense and leaves `+₹300` remaining.
- [ ] **Full Bad Debt write-off:** Writing off full ₹500 clears balance to `0`, logs ₹500 `Bad Debt` 💸 expense, and does **not** double-deduct bank account balance.
- [ ] **Name normalization:** `"Rahul"`, `"rahul "`, and `"RAHUL"` merge into one friend summary.
- [ ] **Deleting a bad-debt entry:** Prompts/handles removing the linked `Bad Debt` transaction cleanly so analytics stay accurate.
- [ ] **Analytics accuracy:** Paying a ₹1,000 dinner split 50/50 deducts ₹1,000 from Bank, shows `+₹500` owed by friend, and adds only **₹500** to Food analytics.
- [ ] **Offline + sync:** Works completely offline in SQLite and syncs cleanly via `_enqueueDelta` when back online.
