import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../../core/currency_format.dart';
import '../../../models/models.dart';
import '../../../providers/app_provider.dart';
import '../../base/base_dialog.dart';
import '../../base/micro_animations.dart';
import '../dropdown_selector.dart';
import '../validation_dialog.dart';

/// Opens a frosted modal to create, edit, or remove an Overall or
/// per-category monthly budget.
Future<void> showBudgetEditDialog(
  BuildContext context, {
  BudgetModel? existingBudget,
  String? fixedCategoryId,
  bool isOverall = false,
}) {
  return showSmoothModalDialog<void>(
    context: context,
    builder: (dialogCtx) => _BudgetEditDialog(
      existingBudget: existingBudget,
      fixedCategoryId: fixedCategoryId,
      isOverall: isOverall ||
          (existingBudget?.isOverall ?? false) ||
          fixedCategoryId == kOverallBudgetCategoryId,
    ),
  );
}

class _BudgetEditDialog extends StatefulWidget {
  final BudgetModel? existingBudget;
  final String? fixedCategoryId;
  final bool isOverall;

  const _BudgetEditDialog({
    this.existingBudget,
    this.fixedCategoryId,
    required this.isOverall,
  });

  @override
  State<_BudgetEditDialog> createState() => _BudgetEditDialogState();
}

class _BudgetEditDialogState extends State<_BudgetEditDialog> {
  late final TextEditingController _limitCtrl;
  String? _selectedCategoryId;
  bool _excludeBadDebt = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _limitCtrl = TextEditingController(
      text: widget.existingBudget?.monthlyLimit.toStringAsFixed(0) ?? '',
    );
    _excludeBadDebt = widget.existingBudget?.excludeBadDebt ?? true;
    _selectedCategoryId = widget.isOverall
        ? kOverallBudgetCategoryId
        : (widget.existingBudget?.categoryId ?? widget.fixedCategoryId);
  }

  @override
  void dispose() {
    _limitCtrl.dispose();
    super.dispose();
  }

  double _lastMonthSpend(AppProvider provider, String catId) {
    final now = provider.currentDate;
    final prev = DateTime(now.year, now.month - 1, 1);
    double sum = 0.0;
    for (final tx in provider.transactions) {
      if (tx.type != 'expense') continue;
      final d = DateTime.fromMillisecondsSinceEpoch(tx.date);
      if (d.year == prev.year && d.month == prev.month) {
        if (catId == kOverallBudgetCategoryId || tx.categoryId == catId) {
          sum += tx.amount;
        }
      }
    }
    return sum;
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusManager.instance.primaryFocus?.unfocus();

    final catId = _selectedCategoryId;
    if (catId == null || catId.isEmpty) {
      showValidationDialog(context, 'Please choose an expense category.');
      return;
    }

    final limit = double.tryParse(_limitCtrl.text.trim());
    if (limit == null || limit <= 0) {
      showValidationDialog(context, 'Enter a valid monthly limit above 0.');
      return;
    }

    setState(() => _saving = true);
    try {
      await context.read<AppProvider>().setBudget(
            catId,
            limit,
            excludeBadDebt: widget.isOverall ? _excludeBadDebt : true,
          );
      if (mounted) {
        Navigator.of(context).pop();
        showSuccessNotification(context, 'Monthly budget saved');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showValidationDialog(context, e.toString());
      }
    }
  }

  Future<void> _remove() async {
    final catId = widget.existingBudget?.categoryId ?? _selectedCategoryId;
    if (catId == null) return;
    setState(() => _saving = true);
    await context.read<AppProvider>().removeBudget(catId);
    if (mounted) {
      Navigator.of(context).pop();
      showSuccessNotification(context, 'Budget removed');
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final sym = provider.currency.symbol;
    final expenseCategories =
        provider.categories.where((c) => c.type == 'expense').toList();

    final existingCategoryIds = {
      for (final b in provider.budgets)
        if (!b.isOverall) b.categoryId,
    };

    final selectableCategories = widget.existingBudget != null ||
            widget.fixedCategoryId != null
        ? expenseCategories
        : expenseCategories
            .where((c) => !existingCategoryIds.contains(c.id))
            .toList();

    CategoryModel? selectedCat;
    if (!widget.isOverall && _selectedCategoryId != null) {
      for (final c in expenseCategories) {
        if (c.id == _selectedCategoryId) {
          selectedCat = c;
          break;
        }
      }
    }

    final targetId = _selectedCategoryId ?? '';
    final lastMonth = targetId.isNotEmpty
        ? _lastMonthSpend(provider, targetId)
        : 0.0;

    final title = widget.isOverall
        ? 'Overall Monthly Budget'
        : (widget.existingBudget != null
            ? 'Edit Category Budget'
            : 'Add Category Budget');

    return GlassModalDialog(
      title: title,
      showCloseButton: true,
      scrollableContent: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!widget.isOverall &&
              widget.existingBudget == null &&
              widget.fixedCategoryId == null) ...[
            DropdownSelector<CategoryModel>(
              label: 'EXPENSE CATEGORY',
              items: selectableCategories,
              selectedItem: selectedCat,
              onSelect: (c) => setState(() => _selectedCategoryId = c.id),
              placeholder: selectableCategories.isEmpty
                  ? 'All categories budgeted'
                  : 'Select category',
              getName: (c) => c.name,
              getIcon: (c) => c.icon,
              getId: (c) => c.id,
            ),
            const SizedBox(height: 4),
          ] else if (selectedCat != null) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                selectedCat.name,
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          Container(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            ),
            child: TextField(
              controller: _limitCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
              decoration: InputDecoration(
                hintText: 'Monthly limit ($sym)',
                hintStyle: GoogleFonts.inter(
                  color: Colors.white.withValues(alpha: 0.35),
                  fontSize: 14,
                  fontWeight: FontWeight.normal,
                ),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                border: InputBorder.none,
              ),
            ),
          ),
          if (lastMonth > 0) ...[
            const SizedBox(height: 10),
            Text(
              'Last month spend: $sym${lastMonth.formatIndianCurrency()}',
              style: GoogleFonts.inter(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _buildPresetChip(
                  'Match ($sym${lastMonth.round()})',
                  lastMonth.round().toString(),
                ),
                _buildPresetChip(
                  '-10% ($sym${(lastMonth * 0.9).round()})',
                  (lastMonth * 0.9).round().toString(),
                ),
                _buildPresetChip(
                  '+10% ($sym${(lastMonth * 1.1).round()})',
                  (lastMonth * 1.1).round().toString(),
                ),
              ],
            ),
          ],
          if (widget.isOverall) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Exclude Bad Debt (💸) write-offs',
                    style: GoogleFonts.inter(
                      color: Colors.white70,
                      fontSize: 12,
                    ),
                  ),
                ),
                Switch(
                  value: _excludeBadDebt,
                  onChanged: (v) => setState(() => _excludeBadDebt = v),
                  activeThumbColor: Colors.white,
                ),
              ],
            ),
          ],
        ],
      ),
      actions: [
        if (widget.existingBudget != null)
          TextButton(
            onPressed: _saving ? null : _remove,
            child: Text(
              'Remove',
              style: GoogleFonts.inter(color: const Color(0xFFFF6B76)),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Cancel', style: GoogleFonts.inter(color: Colors.white70)),
        ),
        TextButton(
          onPressed: _saving ? null : _save,
          child: Text(
            _saving ? 'Saving...' : 'Save',
            style: GoogleFonts.inter(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPresetChip(String label, String value) {
    return TactileScale(
      pressedScale: 0.94,
      onTap: () => setState(() => _limitCtrl.text = value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(color: Colors.white70, fontSize: 11),
        ),
      ),
    );
  }
}
