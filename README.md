# 💰 Ducat — Personal Wealth & Finance Tracker

[![Flutter](https://img.shields.io/badge/Flutter-^3.12.2-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.12+-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![Firebase](https://img.shields.io/badge/Firebase-Auth%20%7C%20Firestore-FFCA28?logo=firebase&logoColor=black)](https://firebase.google.com)
[![Architecture](https://img.shields.io/badge/Architecture-Offline--First%20%7C%20Isolate--Driven-success)](https://flutter.dev)
[![Tests](https://img.shields.io/badge/Tests-79%2F79%20Passing-brightgreen)](file:///test/)
[![Version](https://img.shields.io/badge/Version-v1.7.0-7306DC)](pubspec.yaml)
[![Download APK](https://img.shields.io/badge/Download-Android%20APK-00F5A0?logo=android&logoColor=black)](website/downloads/ducat-v1.0.0.apk)
[![Website](https://img.shields.io/badge/Landing%20Page-Live%20HTML-00D9F5?logo=html5&logoColor=black)](website/index.html)
[![License](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**Ducat** (My Money) is an offline-first personal wealth tracker built with **Flutter**, **SQLite (`sqflite`)**, and **Cloud Firestore**. Designed for 120Hz speed, privacy, and visual clarity, Ducat pairs a **Midnight Amethyst** pitch-black & frosted-glass interface with an **on-device Natural Language Financial AI Assistant**, a dedicated **1-on-1 Splits & Friends (`@username`)** section with automatic **Bad Debt** logging, **Monthly & Category Budgets**, offline **3D Microsoft Fluent Emojis**, **True Net Worth** analytics, **Android Bank SMS/RCS quick-add alerts**, custom Canvas charts, two-way CSV portability, and multi-currency support.

> 🌐 **Landing Page & Direct APK Download**: Visit the landing page at [`website/index.html`](website/index.html) or run `python website/serve.py` to preview the interactive download portal locally!

---

## 📑 Table of Contents

- [Key Highlights](#-key-highlights)
- [Feature Walkthrough](#-feature-walkthrough)
  - [🤖 On-Device Financial AI Assistant ("Ask Your Money")](#-on-device-financial-ai-assistant-ask-your-money)
  - [⚡ Offline-First Architecture & Delta Sync](#-offline-first-architecture--delta-sync)
  - [📊 Custom Canvas Analytics & Charts](#-custom-canvas-analytics--charts)
  - [🏦 Multi-Account Ledger & Inter-Account Transfers](#-multi-account-ledger--inter-account-transfers)
  - [🗂️ 3D Fluent Emojis & Dynamic Categories](#️-3d-fluent-emojis--dynamic-categories)
  - [🤝 1-on-1 Splits, Friends & Bad Debt](#-1-on-1-splits-friends--bad-debt)
  - [💰 Monthly & Category Budgets](#-monthly--category-budgets)
  - [📲 Smart Bank Message Alerts (Android)](#-smart-bank-message-alerts-android)
  - [🚀 Adaptive 120Hz Display & Feature Tour](#-adaptive-120hz-display--feature-tour)
  - [📥 Two-Way CSV Portability (Import & Export)](#-two-way-csv-portability-import--export)
  - [🌍 Multi-Currency & Locale-Aware Formatting](#-multi-currency--locale-aware-formatting)
  - [🎨 Midnight Amethyst & Frosted-Glass Design System](#-midnight-amethyst--frosted-glass-design-system)
  - [🔐 Authentication & Cloud Isolation](#-authentication--cloud-isolation)
- [Architecture & Data Flow](#-architecture--data-flow)
- [Tech Stack](#️-tech-stack)
- [Project Structure](#-project-structure)
- [Data Models & Schema](#-data-models--schema)
- [Getting Started](#-getting-started)
  - [Prerequisites](#prerequisites)
  - [Installation & Firebase Setup](#installation--firebase-setup)
- [Firestore Security Rules](#-firestore-security-rules)
- [Testing & Quality Assurance](#-testing--quality-assurance)
- [License](#-license)

---

## 🌟 Key Highlights

- **100% Private On-Device AI**: Zero financial queries or transaction logs leave your device for AI processing. The natural language assistant runs in isolated Dart threads (`compute`) directly against your local ledger.
- **SQLite (`O(1)`) Local Persistence + Firestore Sync**: Indexed SQLite (`ducat.db`) handles single-row upserts/deletes in constant time with automatic one-time migration from legacy JSON stores and offline Firestore delta queuing.
- **1-on-1 Splits, Friends & `@username` Handles**: Dedicated Splits tab replacing legacy Lent & Owed with equal/exact/% splits, Settle Up, automatic **Bad Debt** write-offs, unique set-once `@username` claiming, privacy-safe user search (by `@username` or name only—no public emails), and manual friends for people not on Ducat.
- **Monthly & Category Budgets**: Track overall monthly spending limits and per-category budgets with safe daily spend, threshold alerts on new expenses, optional Bad Debt exclusion, and AI Assistant budget queries.
- **Offline 3D Microsoft Fluent Emojis**: Built-in local bundle of 69 crisp 3D Fluent Emojis (WebP) for category icons, charts, and transaction feeds.
- **Zero-Dependency Visualizations & 120Hz Tuning**: Pure Flutter `CustomPainter` charts, pitch-black feed cards, and automatic GPU/display detection (`DevicePerformanceHelper.kt` + `RefreshRateService`) for smooth 120Hz rendering.
- **Smart Bank Alerts (Android)**: Detects bank debit, credit, and transfer SMS/RCS notifications with duplicate-alert suppression for 1-tap transaction prefill.
- **Two-Way CSV Synchronization**: Full data ownership with delimiter auto-detection (`,`, `;`, `\t`, `|`), BOM stripping, and append/overwrite conflict handling.

---

## ✨ Feature Walkthrough

### 🤖 On-Device Financial AI Assistant ("Ask Your Money")

Embedded directly in the Analytics screen, the **Financial AI Assistant** provides instantaneous, privacy-preserving financial intelligence without calling third-party cloud LLMs.

- **Natural Language Understanding**: Ask conversational questions or tap suggested quick-prompt pills:
  - *"Monthly expenses"*
  - *"Which category spending has been increased or decreased from last month?"*
  - *"All months rewards"* / *"How much did I spend on food every month?"*
  - *"Who owes me?"* / *"How much do I owe?"*
  - *"How is my budget?"*
  - *"Monthly savings"*
  - *"Show transactions above ₹1,000 this month"*
- **Smart Category & Intent Matching**: Supports singular/plural category aliases (`reward`/`rewards`, `grants`, `food`) and disambiguates shared category names using context (`gifts received` vs `gifts given`).
- **Predictive Forecasting**: Leverages historical spending velocities and weighted regressions to forecast month-end total outlay and next-month category-specific expenditures.
- **Deep Financial Insights**: Automatically calculates percentage deltas, generates contextual advice bullets (e.g., spending spikes, savings ratios), and provides direct drill-down access to matching transactions with tap-to-inspect modals.
- **Background Isolate Processing**: Heavy analytical computations execute in a dedicated Dart isolate via `compute()`, ensuring the UI never drops a single frame.

### ⚡ Offline-First Architecture & Delta Sync

Ducat is engineered to function flawlessly in planes, subways, or areas with zero connectivity.

- **SQLite + Preferences Storage Strategy**:
  - **SQLite (`ducat.db` via `sqflite`)**: Stores `accounts`, `categories`, `transactions`, and `debts` with indexed queries (`idx_tx_date`, `idx_tx_cat_date`, `idx_debts_date`) and `O(1)` single-row `upsert`/`delete` operations. Includes an idempotent, verified one-time migration from legacy `transactions_store.json` / `SharedPreferences` while preserving queued deltas.
  - **`SharedPreferences`**: Stores lightweight configurations (user session, active currency, sync timestamps, and pending delta queue).
- **Offline Delta Queue**: Mutations made while offline are staged in `ls_pending_deltas` and reconciled automatically when connectivity is restored via `connectivity_plus`.
- **Sync Status Indicator**: Real-time visual badge in the Profile header:
  - 🟢 **Cloud Synced**: All local changes match remote Firestore records.
  - 🟠 **Syncing...**: Active synchronization in progress with rotating spinner.
  - 🔴 **Sync Pending**: Local changes staged awaiting connectivity.
- **Manual Sync**: One-tap refresh button allows users to force cloud reconciliation on demand.

### 📊 Custom Canvas Analytics & Charts

Built without bulky third-party charting libraries for minimal bundle footprint and maximum control:

- **Total Net Worth Pill**: Displays real-time Net Worth (`Account Balances + To Receive − You Owe`) at the top of Analytics.
- **Animated Concentric Rings Chart**: Multi-ring donut chart visualizing category expense distribution with sweep entrance animations, percentage badges, and reactive ring selection.
- **Interactive Trend Line Graph**: Displays historical expense and income trajectories across selectable windows (**1M**, **3M**, **6M**, **1Y**, **ALL**). Includes a touch scrubber (`_activeTrendNotifier`) for point-by-point inspection.
- **Grouped Bar Charts**: Monthly comparison bars visualizing side-by-side cash inflow vs. cash outflow.
- **Active Daily Averages**: Calculates real daily burn rate based exclusively on active spending days.
- **Category Drill-Down Modals**: Tapping any category ring opens a frosted glass modal listing all relevant transactions, grouped by day with reverse/chronological sorting.

### 🏦 Multi-Account Ledger & Inter-Account Transfers

- **Flexible Account Types**: Manage Cash, Checking, Savings, Credit Cards, or Investment ledgers.
- **Inter-Account Transfers**: Move funds between accounts (Source $\to$ Destination) with atomic double-entry bookkeeping.
- **Tactile Drag-and-Drop Reordering**: Built with `ReorderableListView.builder`, animated proxy scaling, haptic feedback, and dynamic elevation shadows.
- **Live Balance Tracking**: Balances dynamically update with positive/negative color-coded styling.

### 🗂️ 3D Fluent Emojis & Dynamic Categories

- **Bundled 3D Fluent Emojis**: Uses a local offline bundle of 69 3D Microsoft Fluent Emojis (`assets/fluent_emojis/`) rendered via `FluentEmoji` with a sleek grid picker.
- **Custom Categories**: Create tailored income and expense categories with attached per-category monthly budgets.
- **Unicode Emoji Validation**: Enforces single-emoji icons using strict Unicode regex matching (`^[^\x00-\x7F\p{L}\p{N}\p{P}\p{Z}]+$`).
- **Integrity Guard**: Checks category transaction counts before deletion to prevent orphaned transaction records.

### 🤝 1-on-1 Splits, Friends & Bad Debt

- **Dedicated Splits Tab**: Replaces the legacy Lent & Owed view with a top-level **Splits** screen summarizing **Owed to you**, **You owe**, and **Net** balances with quick **Split** and **Friends** actions and a **Show/Hide history** pill.
- **Flexible Splitting & Settle Up**: Log equal (50/50), exact amount, percentage, or pure lent/borrowed entries, settle partial or full balances anytime, and view per-friend ledgers.
- **Privacy-Safe Friends Directory & `@username`**: Claim a unique, immutable (set-once) `@username` in Profile; find and follow other Ducat users strictly by `@username` or display name (raw emails are never published or searchable); or manually add/delete friends who aren't on the app.
- **Optional Balance Linking & Bad Debt Write-Off**: Optionally adjust the linked account balance when splitting or settling, and write off uncollectible balances as automatic `Bad Debt` (`💸`) expense entries without double-deducting accounts.

### 💰 Monthly & Category Budgets

- **Overall & Per-Category Limits**: Configure a monthly spending cap (below *Ask Your Money* on Analytics) plus individual category budgets directly in Categories.
- **Safe Daily Spend & Alerts**: Displays progress bars, remaining allowance, and safe daily spend, with snackbar alerts when adding an expense nears or exceeds a limit.
- **Bad Debt Exclusion Toggle**: Optionally exclude `Bad Debt` write-offs from budget calculations, and ask *"How is my budget?"* in the AI Assistant.

### 📲 Smart Bank Message Alerts (Android)

- **SMS & RCS Listener**: `BankNotificationListenerService` and `SmsBroadcastReceiver` (`BankMessageParser.kt`) parse debit, credit, and transfer bank alerts locally on-device.
- **Duplicate Suppression**: Coalesces duplicate SMS + app-notification bank alerts occurring within seconds for the same amount.
- **1-Tap Quick Add**: Tapping the notification opens Ducat prefilled with the detected amount, type, note, and account hint.

### 🚀 Adaptive 120Hz Display & Feature Tour

- **Hardware-Aware Refresh Rate**: `DevicePerformanceHelper.kt` inspects display `supportedModes`, GPU tier (`GL_RENDERER`), RAM, and Battery Saver state on Android (`API 23+`) so capable devices run at **120Hz** while budget GPUs / Battery Saver stay at **60Hz**.
- **Interactive 8-Step Login Tour**: `FeatureShowcaseOverlay` runs automatically on first login to walk through Dashboard, Quick Add, Accounts, **Splits & Friends**, Analytics & Net Worth, **Ask Your Money AI**, **Budgets**, and **3D Emojis, Alerts & Sync** (also replayable anytime via **Replay App Tour** in Profile Settings).

### 📥 Two-Way CSV Portability (Import & Export)

- **Smart Delimiter Detection**: Analyzes the first 10 rows to detect `,`, `;`, `\t`, or `|` delimiters.
- **Sanitization Pipeline**: Automatically strips UTF-8 Byte Order Marks (`\ufeff`) and Excel separator metadata headers (`sep=;`).
- **Conflict Resolution Dialog**: Prompts whether to **Append** imported records or **Overwrite** the existing database.
- **Native Share Sheet**: Exports clean CSV spreadsheets compatible with Excel, Google Sheets, and Apple Numbers via `share_plus`.

### 🌍 Multi-Currency & Locale-Aware Formatting

- **9 Global Currencies**: USD (`$`), INR (`₹`), GBP (`£`), EUR (`€`), JPY (`¥`), CAD (`CA$`), AUD (`A$`), AED (`د.إ`), and SGD (`S$`).
- **Locale-Aware Number Formatting**: Built-in support for Indian numbering formatting (`1,00,000.00` via `en_IN`) and standard international formats.
- **Corrupted Symbol Self-Healing**: Includes an automatic migration script that repairs legacy encoding artifacts from earlier configurations.

### 🎨 Midnight Amethyst & Frosted-Glass Design System

- **Visual Theme**: Pure black perimeter (`#000000`) with a centered `#7306DC` / `#3B0A75` radial glow, paired with solid pitch-black cards (`15%` white borders) and `#00FF66` / `#FF2E43` / `#FFB020` semantic colors.
- **Frosted Glass Accents**: `CustomTabBar`, `BaseModalDialog` popups, and Add Transaction controls use lightweight `sigma: 5` `BackdropFilter` blur (with `AppBackground` ticker paused during dropdown scrolls for smooth 120Hz performance).
- **Typography**: `Castoro` screen titles paired with `Inter` UI/numeric typography, preloaded during boot to avoid FOIT.

### 🔐 Authentication & Cloud Isolation

- **Firebase Auth**: Supports both Google One-Tap Sign-In and Email/Password authentication.
- **Strict User Isolation**: All Firestore paths are strictly scoped under `users/{uid}`, guaranteeing absolute multi-tenant data separation.
- **Guest / Offline Mode**: Users can operate completely offline without active internet connectivity.

---

## 🏗️ Architecture & Data Flow

```mermaid
graph TD
    subgraph UI_Layer["🎨 Presentation Layer (UI)"]
        DASH["Dashboard Screen<br/>(48-Month Horizon)"]
        ANALYTICS["Analytics Screen<br/>(Charts & Daily Burn)"]
        AI_WIDGET["Ask Your Money<br/>(AI Section)"]
        ACCOUNTS["Accounts & Reorder<br/>(Transfers)"]
        PROFILE["Profile & Sync<br/>(CSV Import/Export)"]
    end

    subgraph State_Layer["⚡ State & Coordination"]
        APP_PROVIDER["AppProvider<br/>(UnmodifiableListView Facade)"]
        SPLITS_CTRL["SplitsController<br/>(Splits, Friends & IOUs)"]
        BUDGETS_CTRL["BudgetsController<br/>(Budgets & Progress Cache)"]
        CONN_LISTENER["Connectivity Listener<br/>(connectivity_plus)"]
    end

    subgraph Compute_Layer["🧵 Background Dart Isolates"]
        AI_ENGINE["FinancialAiAssistant<br/>(NLP, Predictions, Trends)"]
        CSV_ENGINE["CsvParser<br/>(BOM, Delimiter, Quotes)"]
        JSON_ENGINE["Isolate JSON Serialization<br/>(Compute Streamer)"]
    end

    subgraph Storage_Layer["💾 Local Storage (Offline-First)"]
        LOCAL_STORE["LocalStore Manager"]
        SQLITE_DB["SQLite Database<br/>(ducat.db via sqflite)"]
        PREFS["SharedPreferences<br/>(Settings, Sync & Deltas)"]
    end

    subgraph Cloud_Layer["☁️ Cloud Backend"]
        FIREBASE_AUTH["Firebase Auth<br/>(Google & Email)"]
        FIRESTORE["Cloud Firestore<br/>(/users/{uid}/...)"]
    end

    UI_Layer -->|Dispatches Actions| APP_PROVIDER
    APP_PROVIDER -->|Offloads Heavy Tasks| Compute_Layer
    APP_PROVIDER -->|Reads / Writes O(1)| LOCAL_STORE
    LOCAL_STORE --> SQLITE_DB
    LOCAL_STORE --> PREFS
    CONN_LISTENER -->|Triggers on Reconnect| APP_PROVIDER
    APP_PROVIDER -->|Syncs Delta Queue| FIRESTORE
    APP_PROVIDER -->|Session State| FIREBASE_AUTH
```

---

## 🛠️ Tech Stack

| Domain | Technology / Package | Purpose |
|---|---|---|
| **Framework** | [Flutter](https://flutter.dev) (Dart SDK `^3.12.2`) | Cross-platform native compilation |
| **State Management** | [`provider ^6.1.5`](https://pub.dev/packages/provider) | Reactive dependency injection & state propagation |
| **Cloud Database** | [`cloud_firestore ^6.6.0`](https://pub.dev/packages/cloud_firestore) | Remote multi-device document database |
| **Authentication** | [`firebase_auth ^6.5.4`](https://pub.dev/packages/firebase_auth), [`google_sign_in ^6.2.1`](https://pub.dev/packages/google_sign_in) | Secure federated and credential-based login |
| **Local Persistence** | [`sqflite ^2.4.2`](https://pub.dev/packages/sqflite), [`path ^1.9.1`](https://pub.dev/packages/path), [`shared_preferences ^2.5.5`](https://pub.dev/packages/shared_preferences) | Indexed SQLite (`ducat.db`) `O(1)` storage & settings cache |
| **Data Visualizations** | Custom Canvas / `CustomPainter` | Hardware-accelerated concentric rings, lines, and bar charts |
| **AI Intelligence** | Custom On-Device Isolate Engine | Private Natural Language Understanding & predictive regression |
| **Network Lifecycle** | [`connectivity_plus ^6.1.4`](https://pub.dev/packages/connectivity_plus) | Real-time offline-to-online transition triggers |
| **Data Portability** | [`csv ^8.0.0`](https://pub.dev/packages/csv), [`file_picker ^10.3.10`](https://pub.dev/packages/file_picker), [`share_plus ^12.0.2`](https://pub.dev/packages/share_plus) | Delimiter auto-detection CSV import & export |
| **Media Handling** | [`image_picker ^1.2.3`](https://pub.dev/packages/image_picker) | User profile avatar selection |
| **Typography & Formats**| [`google_fonts ^8.1.0`](https://pub.dev/packages/google_fonts), [`intl ^0.20.3`](https://pub.dev/packages/intl) | Font preheating & multi-locale currency formatting |

---

## 📁 Project Structure

```text
ducat/
├── assets/                          # Static image & icon assets
│   ├── fluent_emojis/               # Local offline bundle of 69 3D Microsoft Fluent Emojis (WebP)
│   ├── dark_teal_bg.jpg             # Primary glassmorphism backdrop
│   ├── google.png                   # Google OAuth button asset
│   └── "Liquid glass Indian rupee icon.png" # App launcher icon
├── lib/
│   ├── main.dart                    # App bootstrap, font preloading, Firebase init
│   ├── core/                        # Global foundational utilities
│   │   ├── app_logger.dart          # Centralized debug-safe logger
│   │   ├── csv_parser.dart          # Delimiter auto-detection & line parser
│   │   ├── currency_format.dart     # International & Indian numbering formatters
│   │   └── theme.dart               # Dark glassmorphic ThemeData & AppColors
│   ├── models/
│   │   └── models.dart              # AppUser, Account, TransactionModel, CategoryModel, SplitEntryModel, BudgetModel, FriendModel, DebtModel, CurrencyModel
│   ├── providers/
│   │   ├── app_provider.dart        # Root facade exposing cached UnmodifiableListView getters
│   │   ├── budgets_controller.dart  # Monthly/category budgets & memoized progress cache
│   │   └── splits_controller.dart   # 1-on-1 splits, friends, legacy debt migration & summaries
│   ├── services/
│   │   ├── bank_alert_service.dart  # MethodChannel bridge for bank SMS/RCS quick-add alerts
│   │   ├── csv_service.dart         # CSV export/share & isolate-backed CSV import
│   │   ├── financial_ai_assistant.dart # On-device NLP engine, predictions, budget & trend calculations
│   │   ├── local_store.dart         # SQLite (ducat.db v5) persistence, legacy migration, delta queues
│   │   ├── refresh_rate_service.dart # Hardware-aware 120Hz/60Hz refresh rate management
│   │   ├── social_directory_service.dart # Immutable @username claiming & privacy-safe user search
│   │   └── sync_service.dart        # Offline delta queue, debounce & batched Firestore sync
│   └── ui/
│       ├── base/                    # Reusable base architectural widgets
│       │   ├── base_card.dart       # Pitch-black GlassCardWidget & SolidCardWidget
│       │   ├── base_dialog.dart     # Frosted glass popups & modal sheets
│       │   ├── base_screen.dart     # Scaffold wrapper with safe area & background handling
│       │   ├── micro_animations.dart # TactileScale & subtle interaction animations
│       │   └── ui_factory.dart      # Standardized headers & empty-state placeholders
│       ├── components/              # Feature-specific interactive components
│       │   ├── budgets/             # Monthly budget card & budget edit dialog
│       │   ├── splits/              # SplitsSection, split modals, Friends dialog
│       │   ├── add_transaction_form.dart # Modal sheet for Expense/Income/Transfer
│       │   ├── ask_your_money_section.dart # AI query bar, suggestion chips, insight cards
│       │   ├── charts.dart          # CustomPainter Concentric Rings, Trend Graph, Bar Chart
│       │   ├── custom_tab_bar.dart  # Single-pass frosted glass floating navigation bar
│       │   ├── dropdown_selector.dart # Frosted dropdown modal picker
│       │   ├── feature_showcase_overlay.dart # 8-step interactive feature tour
│       │   ├── floating_action_button.dart # Morphing quick-add FloatingActionButton
│       │   ├── fluent_emoji.dart    # Local 3D Fluent Emoji renderer & group catalog
│       │   ├── transaction_item.dart # Pitch-black entry card with long-press details
│       │   └── validation_dialog.dart # Alert and confirmation dialogs
│       └── screens/                 # Top-level screen views
│           ├── app_navigator.dart   # Smooth 5-tab shell & feature tour integration
│           ├── dashboard_screen.dart # 48-month horizon picker, balance cards, daily transactions
│           ├── accounts_screen.dart # Reorderable account cards & transfers
│           ├── splits_screen.dart   # Dedicated 1-on-1 Splits & Friends section
│           ├── analytics_screen.dart # Net Worth, budgets, category breakdown, AI integration
│           ├── categories_screen.dart # Category CRUD, 3D emoji picker & category budgets
│           ├── profile_screen.dart  # @username, sync status, Bank Alerts, Replay Tour, CSV import/export
│           ├── login_screen.dart    # Firebase authentication screen
│           └── onboarding_screen.dart # Welcome & introduction walkthrough
└── test/                            # Unit & widget test suites
    ├── bank_alert_service_test.dart # TransactionPrefill safety & malformed payload tests
    ├── budget_test.dart             # Budget progress, safe daily spend & overall budget tests
    ├── csv_parser_test.dart         # Tests for delimiters, BOM removal, quote handling
    ├── currency_format_test.dart    # Number formatting & symbol preservation tests
    ├── feature_showcase_test.dart   # 8-step tour progression & tab-switching widget tests
    ├── financial_ai_assistant_test.dart # NLP, category, debt, budget & prediction engine tests
    ├── fluent_emoji_test.dart       # Offline Fluent Emoji asset & catalog tests
    ├── loading_spinner_test.dart    # Cycle-completion animation tests
    ├── local_store_test.dart        # SQLite CRUD, single-row ops, and JSON migration tests
    ├── models_test.dart             # Model serialization & DebtModel tests
    ├── refresh_rate_service_test.dart # Display/GPU/Battery Saver 120Hz/60Hz tests
    ├── split_feature_test.dart      # 1-on-1 split math, settle up & Bad Debt tests
    └── widget_test.dart             # Component layout & render tree tests
```

---

## 🗃️ Data Models & Schema

### Data Models

| Model | Key Fields | Descriptions |
|---|---|---|
| `AppUser` | `uid`, `email`, `name`, `username`, `photoPath` | Represents authenticated user identity, immutable `@username`, and profile avatar. |
| `Account` | `id`, `name`, `balance`, `createdAt`, `position` | Individual account ledger with draggable order index. |
| `TransactionModel` | `id`, `amount`, `type`, `categoryId`, `accountId`, `toAccountId`, `note`, `date` | Core financial record. `type` can be `expense`, `income`, or `transfer`. |
| `CategoryModel` | `id`, `name`, `icon`, `type` | Classification item. `icon` is a single Unicode emoji; `type` is `expense` or `income`. |
| `SplitEntryModel` | `id`, `friendName`, `kind`, `paidBy`, `totalAmount`, `myShare`, `friendShare`, `splitMethod`, `categoryId`, `accountId`, `note`, `date`, `dueDate`, `linkedTxId` | 1-on-1 split, settlement, or `bad_debt` write-off entry. |
| `BudgetModel` | `id`, `categoryId`, `monthlyLimit`, `excludeBadDebt`, `updatedAt` | Overall (`overall`) or per-category monthly spending limit. |
| `FriendModel` | `id`, `name`, `username`, `email`, `linkedUid`, `createdAt` | Followed Ducat user or manually added friend for quick splits. |
| `DebtModel` | `id`, `personName`, `amount`, `paidAmount`, `type`, `accountId`, `note`, `date`, `dueDate` | Legacy lent/borrowed IOU record migrated into `split_entries`. |
| `CurrencyModel` | `code`, `symbol`, `name` | Active currency settings (e.g., `USD`, `$`, `United States Dollar`). |

### Firestore Schema Layout

```text
users/
└── {uid}/
    ├── (doc): { currency, username, starterSeeded, photoBase64 }
    ├── accounts/
    │   └── {accountId}: { name, balance, position, createdAt }
    ├── categories/
    │   └── {categoryId}: { name, icon, type }
    ├── split_entries/
    │   └── {entryId}: { friendName, kind, paidBy, totalAmount, myShare, friendShare, splitMethod, categoryId, accountId, note, date, dueDate, linkedTxId }
    ├── budgets/
    │   └── {budgetId}: { categoryId, monthlyLimit, excludeBadDebt, updatedAt }
    ├── friends/
    │   └── {friendId}: { name, username, email, linkedUid, createdAt }
    ├── debts/
    │   └── {debtId}: { personName, amount, paidAmount, type, accountId, note, date, dueDate }
    └── transactions/
        └── {transactionId}: { amount, type, categoryId, accountId, toAccountId, note, date }

public_profiles/
└── {uid}: { uid, name, nameLower, username?, usernameLower?, updatedAt } # No financial data or raw email

usernames/
└── {uname}: { uid, username, createdAt } # Unique, immutable (set-once)
```

---

## 🚀 Getting Started

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) `>=3.12.2`
- [Dart SDK](https://dart.dev/get-dart) `^3.12.2`
- Android Studio / VS Code with Flutter and Dart extensions
- A Google Firebase account with Authentication and Cloud Firestore enabled

### Installation & Firebase Setup

#### 1. Clone the repository
```bash
git clone https://github.com/your-username/my_money_flutter.git
cd my_money_flutter
```

#### 2. Install dependencies
```bash
flutter pub get
```

#### 3. Configure Firebase

1. Navigate to the [Firebase Console](https://console.firebase.google.com/) and create a new project.
2. Enable **Authentication** with the following sign-in providers:
   - **Email/Password**
   - **Google Sign-In**
3. Create a **Cloud Firestore** database.
4. **Android Setup**:
   - Register your Android app package name (found in `android/app/build.gradle`).
   - Download `google-services.json` and place it in `android/app/`.
   - Add your SHA-1 fingerprint in the Firebase Console (required for Google Sign-In):
     ```bash
     cd android && ./gradlew signingReport
     ```
5. **iOS Setup**:
   - Register your iOS bundle identifier.
   - Download `GoogleService-Info.plist` and place it in `ios/Runner/` via Xcode.
   - Configure the reversed client ID URL scheme in Xcode under `Info -> URL Types`.

#### 4. Run the Application
```bash
# Run on connected device or emulator
flutter run

# Run on a specific device
flutter run -d chrome
flutter run -d android
flutter run -d ios
```

---

## 🔒 Firestore Security Rules

Ensure multi-tenant isolation by deploying the following security rules in your Firebase Console:

```javascript
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    match /users/{userId}/{document=**} {
      allow read, write: if request.auth != null && request.auth.uid == userId;
    }

    // Minimal public directory for finding & following Ducat users (no financial data or raw email).
    match /public_profiles/{userId} {
      allow read: if request.auth != null;
      allow create, update: if request.auth != null
        && request.auth.uid == userId
        && !('email' in request.resource.data)
        && !('emailLower' in request.resource.data)
        && request.resource.data.uid == userId;
      allow delete: if request.auth != null && request.auth.uid == userId;
    }

    // Unique, immutable (set-once) username registry.
    match /usernames/{uname} {
      allow read: if request.auth != null;
      allow create: if request.auth != null
        && request.resource.data.uid == request.auth.uid
        && !exists(/databases/$(database)/documents/usernames/$(uname));
      allow update, delete: if false;
    }
  }
}
```

---

## 🧪 Testing & Quality Assurance

Ducat includes a comprehensive unit and widget test suite covering models, data parsing, isolate computations, and the on-device AI assistant engine:

```bash
# Run all test suites
flutter test

# Run the Financial AI Assistant engine tests
flutter test test/financial_ai_assistant_test.dart

# Run CSV parser and edge-case tests
flutter test test/csv_parser_test.dart

# Run models and serialization tests
flutter test test/models_test.dart
```

### Test Suite Breakdown

- **`financial_ai_assistant_test.dart` (38 tests)**:
  - Total spending, transaction counts, and singular/plural category matching
  - Same-name category disambiguation (*gifts received* vs *gifts given*) and IOU/debt queries
  - Category spending queries with month-over-month deltas
  - Threshold filtering (e.g. *transactions above ₹1,000*)
  - Category-wise expense and income predictive forecasting
  - Month-end projected expenditure
  - Historical monthly series and savings calculations
  - Intent conflict guards (*"Food every month"* [Historical] vs *"Food next month"* [Prediction])
  - Graceful edge-case handling on blank or malformed inputs
- **`local_store_test.dart`**: SQLite (`sqflite_common_ffi`) CRUD, `O(1)` single-row upserts/deletes, and atomic legacy JSON/`SharedPreferences` migration.
- **`refresh_rate_service_test.dart`**: 120Hz/60Hz selection for display, GPU tier, and Battery Saver.
- **`feature_showcase_test.dart`**: Post-login tour progression, tab-switching, and Skip/Finish flows.
- **`bank_alert_service_test.dart`**: Malformed payload handling for `TransactionPrefill`.
- **`csv_parser_test.dart`**: Delimiter detection (`,`, `;`, `\t`, `|`), quote handling, and BOM stripping.
- **`currency_format_test.dart`**: Locale formatting and Indian numbering system verification.
- **`loading_spinner_test.dart`**: Smooth completion of active spinner cycles.
- **`models_test.dart`**: Null safety, factory constructors, `DebtModel` calculations, and serialization.
- **`widget_test.dart`**: Render tree integrity and navigation validation.

---

## 📱 Platform Support

| Platform | Status | Notes |
|---|---|---|
| **Android** | ✅ Supported | Native ARM/x86_64, Material 3, Haptics |
| **iOS** | ✅ Supported | Full Cupertino support, Haptics, ShareSheet |
| **Web** | 🔧 Partial | Responsive layout, local file exports |
| **Windows / macOS / Linux** | 🔧 Partial | Desktop window frame compatible |

---

## 🤝 Contributing

Contributions are welcome! Please follow these steps:

1. Fork the Project
2. Create your Feature Branch (`git checkout -b feature/AmazingFeature`)
3. Commit your Changes (`git commit -m 'Add some AmazingFeature'`)
4. Ensure all tests pass (`flutter test`)
5. Push to the Branch (`git push origin feature/AmazingFeature`)
6. Open a Pull Request

---

## 📄 License

This project is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.
