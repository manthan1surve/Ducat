import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/currency_format.dart';
import '../../../models/models.dart';
import '../../../providers/app_provider.dart';
import '../../base/base_dialog.dart';
import '../../base/micro_animations.dart';
import '../add_transaction_form.dart' show IndianCurrencyFormatter;
import '../dropdown_selector.dart';
import '../fluent_emoji.dart';
import '../validation_dialog.dart';
import 'friends_dialog.dart';

final DateFormat _splitDateFormat = DateFormat('MMM d, yyyy');

T? _findById<T>(Iterable<T> items, String? id, String Function(T) getId) {
  if (id == null || id.isEmpty) return null;
  for (final item in items) {
    if (getId(item) == id) return item;
  }
  return null;
}

const FriendModel _addNewFriendSentinel = FriendModel(
  id: 'action_add_or_follow_friend',
  name: '+ Follow user or add new name',
  createdAt: 0,
);

Widget _splitInput({
  required String hint,
  required TextEditingController controller,
  bool isNumber = false,
  TextAlign textAlign = TextAlign.center,
  ValueChanged<String>? onChanged,
}) {
  return Container(
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.05),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
    ),
    child: TextField(
      controller: controller,
      keyboardType: isNumber
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      textAlign: textAlign,
      onChanged: onChanged,
      style: GoogleFonts.inter(color: Colors.white, fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: GoogleFonts.inter(
          color: Colors.white.withValues(alpha: 0.35),
          fontSize: 13,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: InputBorder.none,
      ),
    ),
  );
}

/// Opens the frosted modal to add a 1-on-1 split expense (including pure
/// lent/borrowed IOUs, equal, exact, or percentage splits).
Future<void> showAddSplitDialog(
  BuildContext context, {
  String? initialFriendName,
  List<String> recentFriends = const [],
}) {
  return showSmoothModalDialog<void>(
    context: context,
    builder: (dialogCtx) => _AddSplitDialog(
      initialFriendName: initialFriendName,
      recentFriends: recentFriends,
    ),
  );
}

/// Opens the Settle Up modal for [summary] with two modes:
/// - **Paid back**: records a full or partial settlement payment.
/// - **Won't pay back (Bad Debt)** (only when friend owes you): clears the
///   owed balance and automatically logs a `Bad Debt` (`💸`) Expense
///   transaction without double-deducting any account balance.
Future<void> showSettleUpDialog(
  BuildContext context,
  FriendSplitSummary summary,
) {
  return showSmoothModalDialog<void>(
    context: context,
    builder: (dialogCtx) => _SettleUpDialog(summary: summary),
  );
}

/// Prompts for confirmation and deletes [summary]'s friend record and all
/// of their 1-on-1 split entries without modifying existing account balances.
Future<bool> confirmAndDeleteFriend(
  BuildContext context,
  FriendSplitSummary summary,
) async {
  final entryCount = summary.entries.length;
  final confirmed = await showSmoothModalDialog<bool>(
    context: context,
    builder: (dlgCtx) => GlassModalDialog(
      title: 'Delete ${summary.displayName}?',
      content: Text(
        'This removes ${summary.displayName} and $entryCount split ${entryCount == 1 ? 'entry' : 'entries'} from Splits. '
        'Your existing account balances and transactions will not be changed.',
        textAlign: TextAlign.center,
        style: GoogleFonts.inter(
          color: Colors.white70,
          fontSize: 13.5,
          height: 1.4,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dlgCtx, false),
          child: Text('Cancel', style: GoogleFonts.inter(color: Colors.white70)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dlgCtx, true),
          child: Text(
            'Delete',
            style: GoogleFonts.inter(
              color: const Color(0xFFFF2E43),
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );

  if (confirmed == true && context.mounted) {
    await context.read<AppProvider>().deleteFriendAndSplits(summary.friendKey);
    if (context.mounted) {
      showSuccessNotification(context, 'Deleted ${summary.displayName}');
    }
    return true;
  }
  return false;
}

/// Opens a chronological 1-on-1 ledger modal showing all expenses,
/// settlements, and bad-debt write-offs for [friendKey].
Future<void> showFriendLedgerDialog(
  BuildContext context,
  String friendKey,
  String fallbackName,
) {
  return showSmoothModalDialog<void>(
    context: context,
    builder: (dialogCtx) => _FriendLedgerDialog(
      friendKey: friendKey,
      fallbackName: fallbackName,
    ),
  );
}

// ─── Add Split Dialog ────────────────────────────────────────────────────────

class _AddSplitDialog extends StatefulWidget {
  final String? initialFriendName;
  final List<String> recentFriends;

  const _AddSplitDialog({
    this.initialFriendName,
    required this.recentFriends,
  });

  @override
  State<_AddSplitDialog> createState() => _AddSplitDialogState();
}

class _AddSplitDialogState extends State<_AddSplitDialog> {
  late final TextEditingController _friendCtrl;
  final TextEditingController _totalCtrl = TextEditingController();
  final TextEditingController _customACtrl = TextEditingController();
  final TextEditingController _customBCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();

  String _paidBy = 'me'; // 'me' | 'friend'
  String _splitMethod = 'equal'; // 'equal' | 'exact' | 'percent' | 'full_friend' | 'full_me'
  String? _selectedCategoryId;
  String? _selectedAccountId;
  bool _updateBalance = true;
  bool _logPersonalShare = true;
  bool _showMoreOptions = false;
  DateTime? _dueDate;
  bool _saving = false;

  bool get _isFullSplit =>
      _splitMethod == 'full_friend' || _splitMethod == 'full_me';

  void _selectPaidBy(String who) {
    setState(() {
      _paidBy = who;
      if (_isFullSplit) {
        _splitMethod = who == 'me' ? 'full_friend' : 'full_me';
      }
    });
  }

  void _selectSplitTab(String tab) {
    setState(() {
      if (tab == 'full') {
        _splitMethod = _paidBy == 'me' ? 'full_friend' : 'full_me';
      } else {
        _splitMethod = tab;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _friendCtrl = TextEditingController(text: widget.initialFriendName ?? '');
    final provider = context.read<AppProvider>();
    if (provider.accounts.isNotEmpty) {
      _selectedAccountId = provider.accounts.first.id;
    }
  }

  @override
  void dispose() {
    _friendCtrl.dispose();
    _totalCtrl.dispose();
    _customACtrl.dispose();
    _customBCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  ({double myShare, double friendShare, String? error}) _computeShares() {
    final total = double.tryParse(_totalCtrl.text.trim().replaceAll(',', '')) ?? 0.0;
    if (total <= 0) {
      return (myShare: 0, friendShare: 0, error: 'Enter a valid amount.');
    }
    switch (_splitMethod) {
      case 'full_friend':
        return (myShare: 0.0, friendShare: total, error: null);
      case 'full_me':
        return (myShare: total, friendShare: 0.0, error: null);
      case 'exact':
        final my = double.tryParse(_customACtrl.text.trim()) ?? -1;
        final friend = double.tryParse(_customBCtrl.text.trim()) ?? -1;
        if (my < 0 || friend < 0) {
          return (
            myShare: 0,
            friendShare: 0,
            error: 'Enter valid amounts for both shares.',
          );
        }
        if ((my + friend - total).abs() > 0.05) {
          return (
            myShare: my,
            friendShare: friend,
            error: 'Both shares must add up to the total amount.',
          );
        }
        return (myShare: my, friendShare: friend, error: null);
      case 'percent':
        final myPct = double.tryParse(_customACtrl.text.trim()) ?? -1;
        final friendPct = double.tryParse(_customBCtrl.text.trim()) ?? -1;
        if (myPct < 0 || friendPct < 0 || (myPct + friendPct - 100).abs() > 0.1) {
          return (
            myShare: 0,
            friendShare: 0,
            error: 'Percentages must add up to 100%.',
          );
        }
        return (
          myShare: total * (myPct / 100.0),
          friendShare: total * (friendPct / 100.0),
          error: null,
        );
      case 'equal':
      default:
        final half = total / 2.0;
        return (myShare: half, friendShare: half, error: null);
    }
  }

  Future<void> _pickDueDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueDate ?? now.add(const Duration(days: 7)),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null && mounted) {
      setState(() => _dueDate = picked);
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    FocusManager.instance.primaryFocus?.unfocus();

    final friend = _friendCtrl.text.trim();
    if (friend.isEmpty) {
      showValidationDialog(context, 'Please enter a friend name.');
      return;
    }

    final shares = _computeShares();
    if (shares.error != null) {
      showValidationDialog(context, shares.error!);
      return;
    }

    final total = double.parse(_totalCtrl.text.trim().replaceAll(',', ''));
    final provider = context.read<AppProvider>();

    setState(() => _saving = true);
    try {
      await provider.addSplitExpense(
        friendName: friend,
        paidBy: _paidBy,
        totalAmount: total,
        myShare: shares.myShare,
        friendShare: shares.friendShare,
        splitMethod: _splitMethod,
        categoryId: _selectedCategoryId ?? '',
        accountId: _selectedAccountId ?? '',
        note: _noteCtrl.text.trim(),
        date: DateTime.now().millisecondsSinceEpoch,
        dueDate: _dueDate?.millisecondsSinceEpoch,
        updateAccountBalance: _updateBalance,
        logPersonalShareAsExpense: _logPersonalShare &&
            shares.myShare > 0.009 &&
            (_selectedCategoryId?.isNotEmpty ?? false),
      );
      final rootCtx = Navigator.of(context, rootNavigator: true).context;
      if (mounted) {
        Navigator.of(context).pop();
        if (rootCtx.mounted) {
          showSuccessNotification(rootCtx, 'Split added with $friend');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showValidationDialog(context, e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = context.select((AppProvider p) => p.accounts);
    final expenseCategories = context
        .select((AppProvider p) => p.categories)
        .where((c) => c.type == 'expense')
        .toList();
    final friendChoices =
        context.select((AppProvider p) => p.allSplitFriendChoices);
    final sym = context.select((AppProvider p) => p.currency.symbol);

    final selectedAccount = _findById(accounts, _selectedAccountId, (a) => a.id);
    final selectedCategory =
        _findById(expenseCategories, _selectedCategoryId, (c) => c.id);

    final maxHeight = MediaQuery.sizeOf(context).height * 0.64;
    final activeTab = _isFullSplit ? 'full' : _splitMethod;

    return GlassModalDialog(
      title: 'Split',
      showCloseButton: true,
      scrollableContent: false,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: maxHeight,
          minWidth: double.infinity,
        ),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // 1. Hero Amount (matching AddTransactionForm style)
              Column(
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      ListenableBuilder(
                        listenable: _totalCtrl,
                        builder: (context, _) {
                          final hasAmount = _totalCtrl.text.trim().isNotEmpty;
                          return Text(
                            sym,
                            style: GoogleFonts.inter(
                              fontSize: 48,
                              fontWeight: FontWeight.w600,
                              color: hasAmount
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: 0.3),
                            ),
                          );
                        },
                      ),
                      IntrinsicWidth(
                        child: ConstrainedBox(
                          constraints:
                              const BoxConstraints(minWidth: 48, maxWidth: 240),
                          child: TextField(
                            controller: _totalCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [IndianCurrencyFormatter()],
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(
                              fontSize: 48,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                            decoration: InputDecoration(
                              hintText: '0',
                              hintStyle: GoogleFonts.inter(
                                fontSize: 48,
                                fontWeight: FontWeight.w600,
                                color: Colors.white.withValues(alpha: 0.3),
                              ),
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 8),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Container(
                    height: 1,
                    color: Colors.white.withValues(alpha: 0.1),
                    width: 230,
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // 2. Friend selector dropdown (followed Ducat users + saved names + add new)
              Builder(
                builder: (context) {
                  final dropdownItems = [...friendChoices, _addNewFriendSentinel];
                  final currentKey = _friendCtrl.text.trim().toLowerCase();
                  final selectedFriend = _findById(
                    friendChoices,
                    currentKey,
                    (f) => f.friendKey,
                  );

                  return DropdownSelector<FriendModel>(
                    label: 'FRIEND',
                    items: dropdownItems,
                    selectedItem: selectedFriend,
                    placeholder: 'Choose friend or add new',
                    getId: (f) => f.id,
                    getName: (f) => f.id == _addNewFriendSentinel.id
                        ? f.name
                        : (f.isAppUser ? '${f.name} (Ducat)' : f.name),
                    getIcon: (f) => f.id == _addNewFriendSentinel.id
                        ? '➕'
                        : (f.isAppUser ? '🤝' : '👤'),
                    onSelect: (picked) async {
                      if (picked.id == _addNewFriendSentinel.id) {
                        final added = await showAddOrFollowFriendDialog(
                          context,
                          returnOnAdd: true,
                        );
                        if (added != null && mounted) {
                          setState(() => _friendCtrl.text = added.name);
                        }
                      } else {
                        setState(() => _friendCtrl.text = picked.name);
                      }
                    },
                  );
                },
              ),
              const SizedBox(height: 6),

              // 3. Who paid capsule
              _buildSectionLabel('PAID BY'),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(100),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: Row(
                  children: [
                    _buildSegmentItem(
                      label: 'You paid',
                      selected: _paidBy == 'me',
                      onTap: () => _selectPaidBy('me'),
                    ),
                    _buildSegmentItem(
                      label: 'Friend paid',
                      selected: _paidBy == 'friend',
                      onTap: () => _selectPaidBy('friend'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 4. Split method — single clean row (4 options)
              _buildSectionLabel('SPLIT'),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(100),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: Row(
                  children: [
                    _buildSegmentItem(
                      label: 'Equal',
                      selected: activeTab == 'equal',
                      onTap: () => _selectSplitTab('equal'),
                    ),
                    _buildSegmentItem(
                      label: 'Exact',
                      selected: activeTab == 'exact',
                      onTap: () => _selectSplitTab('exact'),
                    ),
                    _buildSegmentItem(
                      label: '%',
                      selected: activeTab == 'percent',
                      onTap: () => _selectSplitTab('percent'),
                    ),
                    _buildSegmentItem(
                      label: 'Full',
                      selected: activeTab == 'full',
                      onTap: () => _selectSplitTab('full'),
                    ),
                  ],
                ),
              ),

              if (_splitMethod == 'exact' || _splitMethod == 'percent') ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _splitInput(
                        hint: _splitMethod == 'percent' ? 'You %' : 'Your share',
                        controller: _customACtrl,
                        isNumber: true,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _splitInput(
                        hint: _splitMethod == 'percent'
                            ? 'Friend %'
                            : 'Friend share',
                        controller: _customBCtrl,
                        isNumber: true,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
              ],

              // Live balance preview (rebuilds ONLY when amount/custom share/friend changes)
              ListenableBuilder(
                listenable: Listenable.merge([
                  _totalCtrl,
                  _customACtrl,
                  _customBCtrl,
                  _friendCtrl,
                ]),
                builder: (context, _) {
                  final total = double.tryParse(
                        _totalCtrl.text.trim().replaceAll(',', ''),
                      ) ??
                      0.0;
                  if (total <= 0) return const SizedBox.shrink();
                  final preview = _computeShares();
                  if (preview.error != null) return const SizedBox.shrink();
                  final friendDelta =
                      _paidBy == 'me' ? preview.friendShare : -preview.myShare;
                  final friendLabel = _friendCtrl.text.trim().isEmpty
                      ? 'Friend'
                      : _friendCtrl.text.trim();
                  final color = friendDelta >= 0
                      ? const Color(0xFF00FF66)
                      : const Color(0xFFFF2E43);

                  return Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: color.withValues(alpha: 0.35)),
                      ),
                      child: Text(
                        friendDelta.abs() <= 0.009
                            ? 'No balance change'
                            : friendDelta > 0
                                ? '$friendLabel owes you $sym${friendDelta.formatIndianCurrency()}'
                                : 'You owe $friendLabel $sym${friendDelta.abs().formatIndianCurrency()}',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          color: color,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  );
                },
              ),

              const SizedBox(height: 14),

              // 5. Primary Account selector
              if (accounts.isNotEmpty) ...[
                DropdownSelector<Account>(
                  label: 'ACCOUNT',
                  items: accounts,
                  selectedItem: selectedAccount,
                  onSelect: (a) => setState(() => _selectedAccountId = a.id),
                  placeholder: 'Select account',
                  getName: (a) => a.name,
                  getId: (a) => a.id,
                ),
                _buildToggleRow(
                  label: _paidBy == 'me'
                      ? 'Deduct total from account'
                      : (_splitMethod == 'full_me'
                          ? 'Add borrowed cash to account'
                          : 'Account balance unchanged'),
                  value: _paidBy == 'me' || _splitMethod == 'full_me'
                      ? _updateBalance
                      : false,
                  enabled: _paidBy == 'me' || _splitMethod == 'full_me',
                  onChanged: (v) => setState(() => _updateBalance = v),
                ),
                const SizedBox(height: 10),
              ],

              // 6. Collapsible "More options"
              TactileScale(
                pressedScale: 0.97,
                onTap: () => setState(() => _showMoreOptions = !_showMoreOptions),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.10),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        color: Colors.white.withValues(alpha: 0.65),
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'More options',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            color: Colors.white70,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Icon(
                        _showMoreOptions
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        color: Colors.white54,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),

              if (_showMoreOptions) ...[
                const SizedBox(height: 12),
                if (expenseCategories.isNotEmpty &&
                    _splitMethod != 'full_friend') ...[
                  DropdownSelector<CategoryModel>(
                    label: 'CATEGORY (YOUR SHARE)',
                    items: expenseCategories,
                    selectedItem: selectedCategory,
                    onSelect: (c) => setState(() => _selectedCategoryId = c.id),
                    placeholder: 'Optional — log your share',
                    getName: (c) => c.name,
                    getIcon: (c) => c.icon,
                    getId: (c) => c.id,
                  ),
                  if (selectedCategory != null)
                    _buildToggleRow(
                      label: 'Log only your share in Analytics',
                      value: _logPersonalShare,
                      enabled: true,
                      onChanged: (v) => setState(() => _logPersonalShare = v),
                    ),
                ],
                const SizedBox(height: 6),
                _splitInput(
                  hint: 'Note (e.g., Dinner, Goa hotel)',
                  controller: _noteCtrl,
                  textAlign: TextAlign.left,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 10),
                TactileScale(
                  pressedScale: 0.96,
                  onTap: _pickDueDate,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.event_outlined,
                          color: Colors.white70,
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _dueDate == null
                              ? 'Optional due date'
                              : 'Due: ${_splitDateFormat.format(_dueDate!)}',
                          style: GoogleFonts.inter(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Cancel', style: GoogleFonts.inter(color: Colors.white60)),
        ),
        const SizedBox(width: 8),
        TactileScale(
          pressedScale: 0.94,
          onTap: _saving ? null : _submit,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(100),
            ),
            child: Text(
              _saving ? 'Saving...' : 'Add Split',
              style: GoogleFonts.inter(
                color: Colors.black,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.45),
          fontSize: 10,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _buildSegmentItem({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: TactileScale(
        pressedScale: 0.95,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(100),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: GoogleFonts.inter(
              color: selected ? Colors.black : Colors.white60,
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToggleRow({
    required String label,
    required bool value,
    required bool enabled,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: GoogleFonts.inter(
                color: enabled ? Colors.white70 : Colors.white38,
                fontSize: 12,
              ),
            ),
          ),
          Switch(
            value: value,
            onChanged: enabled ? onChanged : null,
            activeThumbColor: Colors.white,
          ),
        ],
      ),
    );
  }
}

// ─── Settle Up Dialog (with Automatic Bad Debt Option) ───────────────────────

class _SettleUpDialog extends StatefulWidget {
  final FriendSplitSummary summary;

  const _SettleUpDialog({required this.summary});

  @override
  State<_SettleUpDialog> createState() => _SettleUpDialogState();
}

class _SettleUpDialogState extends State<_SettleUpDialog> {
  late final TextEditingController _amountCtrl;
  final TextEditingController _noteCtrl = TextEditingController();
  bool _isBadDebt = false;
  bool _updateBalance = true;
  String? _selectedAccountId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _amountCtrl = TextEditingController(
      text: widget.summary.netBalance.abs().toStringAsFixed(2),
    );
    final provider = context.read<AppProvider>();
    if (provider.accounts.isNotEmpty) {
      _selectedAccountId = provider.accounts.first.id;
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    FocusManager.instance.primaryFocus?.unfocus();

    final amount = double.tryParse(_amountCtrl.text.trim().replaceAll(',', ''));
    if (amount == null || amount <= 0) {
      showValidationDialog(context, 'Enter a valid amount greater than 0.');
      return;
    }

    final provider = context.read<AppProvider>();
    final rootCtx = Navigator.of(context, rootNavigator: true).context;
    setState(() => _saving = true);

    try {
      if (_isBadDebt && widget.summary.friendOwesMe) {
        await provider.writeOffSplitBadDebt(
          friendName: widget.summary.displayName,
          amount: amount,
          accountId: _selectedAccountId ?? '',
          note: _noteCtrl.text.trim(),
        );
        if (mounted) {
          Navigator.of(context).pop();
          if (rootCtx.mounted) {
            showSuccessNotification(
              rootCtx,
              'Marked as Bad Debt — expense logged automatically',
            );
          }
        }
      } else {
        await provider.settleUpWithFriend(
          friendName: widget.summary.displayName,
          amount: amount,
          paidBy: widget.summary.friendOwesMe ? 'friend' : 'me',
          accountId: _selectedAccountId ?? '',
          note: _noteCtrl.text.trim(),
          updateAccountBalance: _updateBalance,
        );
        if (mounted) {
          Navigator.of(context).pop();
          if (rootCtx.mounted) {
            showSuccessNotification(
              rootCtx,
              'Settled up with ${widget.summary.displayName}',
            );
          }
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showValidationDialog(context, e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = context.select((AppProvider p) => p.accounts);
    final sym = context.select((AppProvider p) => p.currency.symbol);
    final summary = widget.summary;

    final selectedAccount = _findById(accounts, _selectedAccountId, (a) => a.id);

    final directionText = summary.friendOwesMe
        ? '${summary.displayName} owes you $sym${summary.netBalance.formatIndianCurrency()}'
        : 'You owe ${summary.displayName} $sym${summary.netBalance.abs().formatIndianCurrency()}';

    return GlassModalDialog(
      title: 'Settle Up',
      showCloseButton: true,
      scrollableContent: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            directionText,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              color: summary.friendOwesMe
                  ? const Color(0xFF00FF66)
                  : const Color(0xFFFF2E43),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (summary.friendOwesMe) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TactileScale(
                    pressedScale: 0.95,
                    onTap: () => setState(() => _isBadDebt = false),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: !_isBadDebt
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        'Paid Back',
                        style: GoogleFonts.inter(
                          color: !_isBadDebt ? Colors.black : Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TactileScale(
                    pressedScale: 0.95,
                    onTap: () => setState(() => _isBadDebt = true),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: _isBadDebt
                            ? const Color(0xFFFF4D5A).withValues(alpha: 0.85)
                            : Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const FluentEmoji('💸', size: 15),
                          const SizedBox(width: 4),
                          Text(
                            'Bad Debt',
                            style: GoogleFonts.inter(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          _splitInput(
            hint: 'Amount ($sym)',
            controller: _amountCtrl,
            isNumber: true,
          ),
          const SizedBox(height: 10),
          _splitInput(
            hint: _isBadDebt
                ? 'Reason (optional, e.g., Unreachable)'
                : 'Note (optional, e.g., UPI)',
            controller: _noteCtrl,
            textAlign: TextAlign.left,
          ),
          const SizedBox(height: 12),
          if (_isBadDebt)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFF4D5A).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFFFF4D5A).withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                'Clears this balance and automatically logs a "Bad Debt" expense. Your account balance will NOT be deducted again.',
                style: GoogleFonts.inter(
                  color: const Color(0xFFFFABB1),
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            )
          else if (accounts.isNotEmpty) ...[
            DropdownSelector<Account>(
              label: summary.friendOwesMe ? 'DEPOSIT TO ACCOUNT' : 'PAY FROM ACCOUNT',
              items: accounts,
              selectedItem: selectedAccount,
              onSelect: (a) => setState(() => _selectedAccountId = a.id),
              placeholder: 'Select account',
              getName: (a) => a.name,
              getId: (a) => a.id,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Update account balance',
                  style: GoogleFonts.inter(color: Colors.white70, fontSize: 12),
                ),
                Switch(
                  value: _updateBalance,
                  onChanged: (v) => setState(() => _updateBalance = v),
                  activeThumbColor: Colors.white,
                ),
              ],
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Cancel', style: GoogleFonts.inter(color: Colors.white70)),
        ),
        TextButton(
          onPressed: _saving ? null : _submit,
          child: Text(
            _saving
                ? 'Saving...'
                : (_isBadDebt ? 'Log Bad Debt' : 'Settle Up'),
            style: GoogleFonts.inter(
              color: _isBadDebt ? const Color(0xFFFF6B76) : Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

// ─── Friend Ledger Dialog ────────────────────────────────────────────────────

class _FriendLedgerDialog extends StatelessWidget {
  final String friendKey;
  final String fallbackName;

  const _FriendLedgerDialog({
    required this.friendKey,
    required this.fallbackName,
  });

  @override
  Widget build(BuildContext context) {
    final sym = context.select((AppProvider p) => p.currency.symbol);
    final summaries =
        context.select((AppProvider p) => p.friendSplitSummaries);
    final summary = _findById(summaries, friendKey, (s) => s.friendKey);

    final displayName = summary?.displayName ?? fallbackName;
    final entries = summary?.entries ?? const <SplitEntryModel>[];
    final net = summary?.netBalance ?? 0.0;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.48;

    return GlassModalDialog(
      title: displayName,
      showCloseButton: true,
      scrollableContent: false,
      padding: const EdgeInsets.all(20),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: maxHeight,
          minWidth: double.infinity,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                net.abs() <= 0.009
                    ? 'All settled up'
                    : net > 0
                        ? 'Owes you $sym${net.formatIndianCurrency()}'
                        : 'You owe $sym${net.abs().formatIndianCurrency()}',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  color: net.abs() <= 0.009
                      ? Colors.white70
                      : net > 0
                          ? const Color(0xFF00FF66)
                          : const Color(0xFFFF2E43),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: entries.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        'No entries yet.',
                        style: GoogleFonts.inter(color: Colors.white54),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      physics: const BouncingScrollPhysics(),
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => Divider(
                        color: Colors.white.withValues(alpha: 0.08),
                        height: 1,
                      ),
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        final delta = entry.balanceDelta;
                        final isBadDebt = entry.kind == 'bad_debt';
                        final isSettlement = entry.kind == 'settlement';
                        final emoji = isBadDebt
                            ? '💸'
                            : isSettlement
                                ? '🤝'
                                : (entry.paidBy == 'me' ? '🧾' : '💳');
                        final title = entry.note.isNotEmpty
                            ? entry.note
                            : isBadDebt
                                ? 'Bad Debt write-off'
                                : isSettlement
                                    ? 'Settle Up'
                                    : (entry.paidBy == 'me'
                                        ? 'You paid $sym${entry.totalAmount.formatIndianCurrency()}'
                                        : '$displayName paid $sym${entry.totalAmount.formatIndianCurrency()}');
                        final deltaLabel = delta >= 0
                            ? '+$sym${delta.formatIndianCurrency()}'
                            : '-$sym${delta.abs().formatIndianCurrency()}';

                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              FluentEmoji(emoji, size: 22),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        color: Colors.white,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    Text(
                                      _splitDateFormat.format(
                                        DateTime.fromMillisecondsSinceEpoch(
                                          entry.date,
                                        ),
                                      ),
                                      style: GoogleFonts.inter(
                                        color: Colors.white38,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                deltaLabel,
                                style: GoogleFonts.inter(
                                  color: delta >= 0
                                      ? const Color(0xFF00FF66)
                                      : const Color(0xFFFF2E43),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 6),
                              GestureDetector(
                                onTap: () async {
                                  final appProvider = context.read<AppProvider>();
                                  final linkedTxId = entry.linkedTxId;
                                  final hasLinkedTx =
                                      linkedTxId != null && linkedTxId.isNotEmpty;
                                  final hasAcc = entry.accountId.isNotEmpty;
                                  final details = <String>[
                                    if (hasAcc)
                                      'Its account balance change will be reversed.',
                                    if (hasLinkedTx)
                                      entry.kind == 'bad_debt'
                                          ? 'The linked Bad Debt expense will also be removed.'
                                          : 'The linked expense entry will also be removed.',
                                  ].join(' ');
                                  final confirmed =
                                      await showSmoothModalDialog<bool>(
                                    context: context,
                                    builder: (dlgCtx) => GlassModalDialog(
                                      title: 'Delete Entry?',
                                      content: Text(
                                        details.isEmpty
                                            ? 'Remove "$title" from $displayName\'s ledger?'
                                            : 'Remove "$title"? $details',
                                        textAlign: TextAlign.center,
                                        style: GoogleFonts.inter(
                                          color: Colors.white70,
                                          fontSize: 13.5,
                                          height: 1.4,
                                        ),
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(dlgCtx, false),
                                          child: Text(
                                            'Cancel',
                                            style: GoogleFonts.inter(
                                              color: Colors.white70,
                                            ),
                                          ),
                                        ),
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(dlgCtx, true),
                                          child: Text(
                                            'Delete',
                                            style: GoogleFonts.inter(
                                              color: const Color(0xFFFF6B76),
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (confirmed == true) {
                                    await appProvider.deleteSplitEntry(entry.id);
                                  }
                                },
                                behavior: HitTestBehavior.opaque,
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(
                                    Icons.delete_outline,
                                    color: Colors.white.withValues(alpha: 0.45),
                                    size: 18,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        if (summary != null)
          TextButton(
            onPressed: () async {
              final s = summary!;
              final deleted = await confirmAndDeleteFriend(context, s);
              if (deleted && context.mounted) {
                Navigator.of(context).pop();
              }
            },
            child: Text(
              'Delete',
              style: GoogleFonts.inter(
                color: const Color(0xFFFF2E43),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        if (summary != null && !summary.isSettled)
          TextButton(
            onPressed: () {
              final s = summary!;
              Navigator.of(context).pop();
              showSettleUpDialog(context, s);
            },
            child: Text(
              'Settle Up',
              style: GoogleFonts.inter(
                color: const Color(0xFF00FF66),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
            showAddSplitDialog(
              context,
              initialFriendName: displayName,
              recentFriends: [displayName],
            );
          },
          child: Text(
            '+ Add Split',
            style: GoogleFonts.inter(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}
