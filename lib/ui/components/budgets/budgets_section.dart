import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/currency_format.dart';
import '../../../models/models.dart';
import '../../base/base_card.dart';
import '../../base/micro_animations.dart';
import '../fluent_emoji.dart';
import 'budget_edit_dialog.dart';

/// Displays the Overall Monthly Budget and per-category budget progress bars
/// for a selected month inside Analytics.
class BudgetsSection extends StatelessWidget {
  final List<BudgetModel> budgets;
  final List<TransactionModel> transactions;
  final List<CategoryModel> categories;
  final DateTime currentMonth;
  final CurrencyModel currency;
  final List<BudgetProgress>? precomputedProgresses;

  const BudgetsSection({
    super.key,
    required this.budgets,
    required this.transactions,
    required this.categories,
    required this.currentMonth,
    required this.currency,
    this.precomputedProgresses,
  });

  Color _statusColor(BudgetProgress p) {
    if (p.isOverBudget) return const Color(0xFFFF4D5A);
    if (p.isNearLimit) return const Color(0xFFFBBF24);
    return const Color(0xFF5DF0A1);
  }

  @override
  Widget build(BuildContext context) {
    final sym = currency.symbol;
    final progresses = precomputedProgresses ??
        BudgetProgress.computeForMonth(
          budgets: budgets,
          transactions: transactions,
          categories: categories,
          month: currentMonth,
        );

    BudgetProgress? overall;
    final categoryBudgets = <BudgetProgress>[];
    for (final p in progresses) {
      if (p.budget.isOverall) {
        overall = p;
      } else {
        categoryBudgets.add(p);
      }
    }

    final hasUnbudgetedCategories = categories.any(
      (c) =>
          c.type == 'expense' &&
          !budgets.any((b) => !b.isOverall && b.categoryId == c.id),
    );

    return SolidCardWidget(
      borderRadius: 24.0,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const FluentEmoji('📊', size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Monthly Budgets',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (hasUnbudgetedCategories)
                TactileScale(
                  pressedScale: 0.94,
                  onTap: () => showBudgetEditDialog(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(100),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.18),
                      ),
                    ),
                    child: Text(
                      '+ Category',
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (overall != null)
            _buildOverallCard(context, overall, sym)
          else
            TactileScale(
              pressedScale: 0.97,
              onTap: () => showBudgetEditDialog(context, isOverall: true),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.add_circle_outline_rounded,
                      color: Colors.white.withValues(alpha: 0.7),
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Set an overall monthly budget',
                        style: GoogleFonts.inter(
                          color: Colors.white70,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: Colors.white.withValues(alpha: 0.4),
                    ),
                  ],
                ),
              ),
            ),
          if (categoryBudgets.isNotEmpty) ...[
            const SizedBox(height: 14),
            ...categoryBudgets.map((p) => _buildCategoryRow(context, p, sym)),
          ] else if (overall == null) ...[
            const SizedBox(height: 10),
            Text(
              'Track your monthly cap and get alerts at 80% & 100% when adding expenses.',
              style: GoogleFonts.inter(
                color: Colors.white38,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOverallCard(
    BuildContext context,
    BudgetProgress p,
    String sym,
  ) {
    final color = _statusColor(p);
    final pct = (p.progress * 100).round();
    final statusText = p.isOverBudget
        ? 'Over by $sym${p.remaining.abs().formatIndianCurrency()}'
        : p.isCurrentMonth && p.dailySafeSpend > 0
            ? '$sym${p.remaining.formatIndianCurrency()} left · $sym${p.dailySafeSpend.formatIndianCurrency()}/day'
            : '$sym${p.remaining.formatIndianCurrency()} left';

    return TactileScale(
      pressedScale: 0.98,
      onTap: () => showBudgetEditDialog(
        context,
        existingBudget: p.budget,
        isOverall: true,
      ),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.30)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Overall Monthly Cap',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '$pct%',
                  style: GoogleFonts.inter(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '$sym${p.spent.formatIndianCurrency()} / $sym${p.budget.monthlyLimit.formatIndianCurrency()}',
              style: GoogleFonts.inter(
                color: Colors.white70,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 8),
            _buildProgressBar(p.progress, color),
            const SizedBox(height: 8),
            Text(
              statusText,
              style: GoogleFonts.inter(
                color: color,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryRow(
    BuildContext context,
    BudgetProgress p,
    String sym,
  ) {
    final cat = p.category!;
    final color = _statusColor(p);
    final pct = (p.progress * 100).round();

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TactileScale(
        pressedScale: 0.98,
        onTap: () => showBudgetEditDialog(
          context,
          existingBudget: p.budget,
        ),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.03),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  FluentEmoji(cat.icon, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          cat.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$sym${p.spent.formatIndianCurrency()} / $sym${p.budget.monthlyLimit.formatIndianCurrency()}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            color: Colors.white60,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '$pct%',
                      style: GoogleFonts.inter(
                        color: color,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _buildProgressBar(p.progress, color, height: 5),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProgressBar(double progress, Color color, {double height = 7}) {
    final clamped = progress.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(100),
      child: Container(
        height: height,
        width: double.infinity,
        color: Colors.white.withValues(alpha: 0.08),
        alignment: Alignment.centerLeft,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: clamped),
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          builder: (context, value, _) {
            return FractionallySizedBox(
              widthFactor: value,
              child: Container(
                height: height,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(100),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
