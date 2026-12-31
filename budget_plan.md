# Monthly Budgeting Plan

A plan to add **Overall + Per-Category Monthly Budgets** to Ducat — offline-first in SQLite + Firestore, integrated with **3D Fluent Emojis**, **1-on-1 Splits** (`myShare`-only analytics), **Categories**, **Analytics**, **Add Transaction alerts**, and **Ask Your Money**.

---

## 1. Core Behavior & Accounting Rules

1. **Two Budget Levels**
   - **Overall Monthly Budget** (`categoryId == '__overall__'`): single cap for all monthly expenses (e.g., `₹30,000 / month`).
   - **Per-Category Monthly Budgets**: monthly spending limit on any expense `CategoryModel` (e.g., 🍔 *Food & Dining: ₹6,000*). Categories without a budget stay untracked.
   - Limits carry forward automatically each month until edited or removed.

2. **How Monthly Spending Is Calculated**
   - Sums `transactions` in the selected month (`currentDate` in `AppProvider`) where `type == 'expense'`.
   - **Transfers** (`'transfer'`) and **Income** (`'income'`) are excluded.
   - **1-on-1 Splits parity:** Because `AppProvider.addSplitExpense` already logs only `myShare` as an expense transaction, splitting a `₹1,000` dinner 50/50 automatically consumes only `₹500` of your Food budget.
   - **Bad Debt exclusion toggle:** Optional setting (`excludeBadDebt`, default `true`) skips transactions under the `'Bad Debt'` (`💸`) category so an uncollectible IOU write-off doesn't distort normal monthly budgets.

3. **Progress, Status & Safe Daily Pace**
   For each budget:
   - `spent`: sum of matching month expenses
   - `remaining = limit - spent`
   - `progress = limit > 0 ? spent / limit : 0.0`
   - **Status thresholds:**
     - `< 75%` → **On Track** (`#5DF0A1` green)
     - `75% – 99.9%` → **Near Limit** (`#FBBF24` amber)
     - `≥ 100%` → **Over Budget** (`#FF4D5A` red, shows `"Over by ₹X"`)
   - **Safe Daily Pace (current month only):**
     - `daysRemaining = (daysInMonth - today.day + 1).clamp(1, 31)`
     - `dailySafeSpend = remaining > 0 ? remaining / daysRemaining : 0.0`

---

## 2. Data Model (`lib/models/models.dart`)

Add `BudgetModel` + derived `BudgetProgress`:

```dart
const String kOverallBudgetCategoryId = '__overall__';

class BudgetModel {
  final String id;            // Use categoryId (or kOverallBudgetCategoryId) as deterministic ID
  final String categoryId;    // CategoryModel.id or kOverallBudgetCategoryId
  final double monthlyLimit;
  final bool excludeBadDebt;  // Relevant primarily for overall budget
  final int updatedAt;        // Epoch ms

  // fromMap / toMap / copyWith
}

class BudgetProgress {
  final BudgetModel budget;
  final CategoryModel? category; // null for overall budget
  final double spent;
  final int daysRemaining;

  double get remaining => budget.monthlyLimit - spent;
  double get progress => budget.monthlyLimit > 0 ? spent / budget.monthlyLimit : 0.0;
  bool get isOverBudget => spent > budget.monthlyLimit + 0.009;
  bool get isNearLimit => !isOverBudget && progress >= 0.75;
  double get dailySafeSpend => remaining > 0 ? remaining / daysRemaining : 0.0;
}
```

> Using `categoryId` (or `'__overall__'`) as the document/row `id` guarantees **at most one budget per category** with zero duplicate bugs and clean `upsert` semantics.

---

## 3. Storage & Cloud Sync

### SQLite (`lib/services/local_store.dart`)
- Bump `_dbVersion` from `2` → `3` (`onUpgrade` calls `_createSchema(db)`).
- Add table + index:
  ```sql
  CREATE TABLE IF NOT EXISTS budgets (
    id TEXT PRIMARY KEY,
    categoryId TEXT NOT NULL,
    monthlyLimit REAL NOT NULL,
    excludeBadDebt INTEGER NOT NULL DEFAULT 1,
    updatedAt INTEGER NOT NULL
  );
  ```
- Add `saveBudgets`, `upsertBudget`, `deleteBudget`, `loadBudgets`.
- Clear `budgets` in `LocalStore.clearAll()` on logout.

### Firestore (`lib/providers/app_provider.dart`)
- Sync under `users/{userId}/budgets/{id}` via existing `_enqueueDelta` + `_scheduleSyncToCloud()`, `_restoreFromCloud()`, `_pushToFirestore()`, and `clearAllData()`.
- **No `firestore.rules` change required** (`users/{userId}/{document=**}` already covers it).

---

## 4. Provider API (`lib/providers/app_provider.dart`)

- Add state: `List<BudgetModel> budgets = [];`
- Add pure helper / getter:
  - `List<BudgetProgress> getBudgetsProgressForMonth(DateTime month)`
  - `BudgetProgress? getOverallBudgetProgress(DateTime month)`
- Add mutations:
  - `Future<void> setBudget(String categoryId, double monthlyLimit, {bool excludeBadDebt = true})`
  - `Future<void> removeBudget(String categoryId)`
- **Cascade cleanup on category delete:** inside `deleteCategory(String id)`, also delete any budget with `categoryId == id` locally and enqueue its Firestore delete so no orphaned budgets linger.

---

## 5. UI Placement (Fits Cleanly Into the Existing 5-Tab Bar)

No extra bottom tab needed — Budgets live naturally in two places using Ducat's dark glass components (`SolidCardWidget`, `GlassModalDialog`, `FluentEmoji`, `TactileScale`):

### A. Modular Budget Components (`lib/ui/components/budgets/`)
1. `budgets_section.dart`:
   - **Overall Monthly Budget Card:** spent vs. cap, animated linear progress bar, remaining / over-budget status, safe daily spend, tap to edit/set.
   - **Category Budgets List:** each card shows 3D `FluentEmoji`, category name, `₹spent / ₹limit`, percentage pill, color-coded progress bar, and tap-to-edit modal (or swipe/clear limit).
   - **"+ Add Category Budget" button:** picks any unbudgeted expense category via `DropdownSelector` (with 3D `FluentEmoji`) + limit input.
2. `budget_edit_dialog.dart`:
   - `GlassModalDialog` to set/edit a limit or clear it, with quick preset chips (e.g., last month's spend, `+10%`, custom) and an *"Exclude Bad Debt"* toggle for the Overall budget.

### B. Where Users Access It
1. **Analytics Screen (`lib/ui/screens/analytics_screen.dart`):**
   - Embed `BudgetsSection` for the selected month right below the Summary / Income vs Expense cards (with a subtle *"Manage"* / *"+ Set Budget"* action).
2. **Categories Screen (`lib/ui/screens/categories_screen.dart`):**
   - On each **Expense** category card (`_CategoryItemWidget`), show its monthly budget badge + mini progress bar if a limit is set, and allow setting/editing the monthly limit directly inside the Edit Category dialog (or tapping the budget badge).

### C. Smart Alert on Expense Entry (`lib/ui/components/add_transaction_form.dart`)
- After saving a new **expense**, check if that category's budget (or overall budget) crossed **80%** or **100%** and show a crisp non-blocking notification (e.g., *"Food & Dining hit 85% of your ₹6,000 budget"* or *"Over Food & Dining budget by ₹350"*).

---

## 6. AI Assistant Integration (`lib/services/financial_ai_assistant.dart`)

Add a budget intent handler (`_isBudgetQuery` / `_handleBudgetQuery`) supporting natural questions in **Ask Your Money**:
- *"Am I over budget?"* / *"How is my budget this month?"*
- *"How much food budget is left?"*
- Returns hero remaining/over amount, category-by-category status lines, and daily safe-to-spend pace.

*(Pass `budgets` as an optional parameter `List<BudgetModel> budgets = const []` so all existing tests stay 100% backward compatible.)*

---

## 7. Phased Implementation Order

1. **Phase 1 — Model & Storage**
   - Add `BudgetModel` & `BudgetProgress` to `lib/models/models.dart`.
   - Bump `LocalStore` DB version to `3` and add `budgets` table + CRUD in `lib/services/local_store.dart`.
2. **Phase 2 — Provider & Sync**
   - Add `budgets`, `setBudget`, `removeBudget`, `getBudgetsProgressForMonth`, cascade delete in `deleteCategory`, and Firestore delta/restore/push sync in `lib/providers/app_provider.dart`.
3. **Phase 3 — Budget UI**
   - Create `lib/ui/components/budgets/budgets_section.dart` and `lib/ui/components/budgets/budget_edit_dialog.dart`.
   - Wire into `lib/ui/screens/analytics_screen.dart` and `lib/ui/screens/categories_screen.dart` (expense category cards + edit dialog).
   - Add 80%/100% threshold feedback on expense creation in `lib/ui/components/add_transaction_form.dart`.
4. **Phase 4 — Ask Your Money**
   - Add optional `budgets` query support to `lib/services/financial_ai_assistant.dart` and pass `budgets` from `lib/ui/components/ask_your_money_section.dart`.
5. **Phase 5 — Unit Tests**
   - Add `test/budget_test.dart` covering `BudgetModel` serialization, `BudgetProgress` math (on-track, near-limit, over-budget, daily safe pace, Bad Debt exclusion, split `myShare`), SQLite CRUD, and AI budget queries.

---

## 8. Edge Cases & Verification Checklist

- [ ] **Mid-month budget edit:** Updating a limit immediately recalculates progress against existing month transactions.
- [ ] **Category deleted:** Linked budget is deleted automatically (no orphan rows).
- [ ] **Transfers & Income:** Never count toward expense budgets.
- [ ] **Splits:** Only `myShare` (when logged as an expense) counts toward category/overall budgets.
- [ ] **Bad Debt (`💸`):** Excluded when `excludeBadDebt == true`, included when `false`.
- [ ] **Month switching / past months:** Viewing past months shows historical spent vs. limit cleanly (no negative "days left" math).
- [ ] **Zero/negative input:** Validation prevents `<= 0` limits; clearing a budget deletes it cleanly.
- [ ] **Offline + sync:** Works completely offline in SQLite and syncs via `_enqueueDelta` when online.
