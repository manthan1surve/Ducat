import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../../core/currency_format.dart';
import '../../../models/models.dart';
import '../../base/base_card.dart';
import '../../base/micro_animations.dart';
import '../../base/ui_factory.dart';
import '../blur_button.dart';
import '../fluent_emoji.dart';
import 'friends_dialog.dart';
import 'split_modals.dart';

/// Unified 1-on-1 Splitwise-style section replacing the legacy Lent & Owed UI.
class SplitsSection extends StatefulWidget {
  final List<SplitEntryModel> splitEntries;
  final List<FriendSplitSummary>? precomputedSummaries;
  final CurrencyModel currency;

  const SplitsSection({
    super.key,
    required this.splitEntries,
    this.precomputedSummaries,
    required this.currency,
  });

  @override
  State<SplitsSection> createState() => _SplitsSectionState();
}

class _SplitsSectionState extends State<SplitsSection> {
  bool _showSettled = false;
  static final DateFormat _dueDateFormat = DateFormat('MMM d');

  @override
  Widget build(BuildContext context) {
    final sym = widget.currency.symbol;
    final summaries = widget.precomputedSummaries ??
        FriendSplitSummary.groupByFriend(widget.splitEntries);

    double totalOwedToMe = 0.0;
    double totalIOwe = 0.0;
    for (final s in summaries) {
      if (s.friendOwesMe) {
        totalOwedToMe += s.netBalance;
      } else if (s.iOweFriend) {
        totalIOwe += s.netBalance.abs();
      }
    }
    final net = totalOwedToMe - totalIOwe;
    final recentFriends = summaries.map((s) => s.displayName).take(6).toList();
    final visible = _showSettled
        ? summaries
        : summaries.where((s) => !s.isSettled).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Summary card
        SolidCardWidget(
          borderRadius: 23.0,
          margin: const EdgeInsets.only(bottom: 20),
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Row(
                children: [
                  _buildStat('Owed to you', totalOwedToMe, sym, const Color(0xFF00FF66)),
                  _buildDivider(),
                  _buildStat('You owe', totalIOwe, sym, const Color(0xFFFF2E43)),
                  _buildDivider(),
                  _buildStat(
                    'Net',
                    net.abs(),
                    sym,
                    net > 0.009
                        ? const Color(0xFF00FF66)
                        : net < -0.009
                            ? const Color(0xFFFF2E43)
                            : Colors.white,
                    prefix: net < -0.009 ? '-' : (net > 0.009 ? '+' : ''),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 136.0),
                      child: BlurButton(
                        text: 'Split',
                        width: double.infinity,
                        height: 50.0,
                        onPressed: () => showAddSplitDialog(
                          context,
                          recentFriends: recentFriends,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 136.0),
                      child: TactileScale(
                        pressedScale: 0.94,
                        onTap: () => showAddOrFollowFriendDialog(context),
                        child: Container(
                          width: double.infinity,
                          height: 50.0,
                          margin: const EdgeInsets.symmetric(vertical: 10.0),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(25.0),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.22),
                            ),
                          ),
                          child: Center(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.person_add_alt_1_rounded,
                                  color: Colors.white,
                                  size: 18,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Friends',
                                  style: GoogleFonts.inter(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        UIComponentFactory.buildSectionHeader(
          title: 'Friends',
          action: summaries.any((s) => s.isSettled)
              ? TactileScale(
                  pressedScale: 0.94,
                  onTap: () => setState(() => _showSettled = !_showSettled),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: Text(
                      _showSettled ? 'Hide history' : 'Show history',
                      style: GoogleFonts.inter(
                        color: Colors.black,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                )
              : null,
        ),
        const SizedBox(height: 6),

        if (visible.isEmpty)
          UIComponentFactory.buildEmptyState(
            message: summaries.isEmpty
                ? 'No 1-on-1 splits yet.\nSplit a bill, log a lent/borrowed IOU, or settle up anytime.'
                : 'All friends are settled up!',
            icon: Icons.handshake_outlined,
          )
        else
          ...visible.map((summary) => _buildFriendCard(summary, sym, recentFriends)),
      ],
    );
  }

  Widget _buildDivider() {
    return Container(
      width: 1,
      height: 32,
      color: Colors.white.withValues(alpha: 0.12),
    );
  }

  Widget _buildStat(
    String label,
    double amount,
    String sym,
    Color color, {
    String prefix = '',
  }) {
    return Expanded(
      child: Column(
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              color: Colors.white54,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '$prefix$sym${amount.formatIndianCurrency()}',
              style: GoogleFonts.inter(
                color: color,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFriendCard(
    FriendSplitSummary summary,
    String sym,
    List<String> recentFriends,
  ) {
    final badgeColor = summary.isSettled
        ? Colors.white54
        : summary.friendOwesMe
            ? const Color(0xFF00FF66)
            : const Color(0xFFFF2E43);
    final statusText = summary.isSettled
        ? 'Settled up'
        : summary.friendOwesMe
            ? 'Owes you $sym${summary.netBalance.formatIndianCurrency()}'
            : 'You owe $sym${summary.netBalance.abs().formatIndianCurrency()}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TactileScale(
        pressedScale: 0.98,
        onTap: () => showFriendLedgerDialog(
          context,
          summary.friendKey,
          summary.displayName,
        ),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.14),
            ),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: FluentEmoji(
                      summary.isSettled
                          ? '🤝'
                          : summary.friendOwesMe
                              ? '💰'
                              : '💳',
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          summary.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          statusText,
                          style: GoogleFonts.inter(
                            color: badgeColor,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (summary.nearestDueDate != null)
                          Text(
                            'Due ${_dueDateFormat.format(DateTime.fromMillisecondsSinceEpoch(summary.nearestDueDate!))}',
                            style: GoogleFonts.inter(
                              color: Colors.white38,
                              fontSize: 11,
                            ),
                          ),
                      ],
                    ),
                  ),
                  TactileScale(
                    pressedScale: 0.88,
                    onTap: () => confirmAndDeleteFriend(context, summary),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF2E43).withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.delete_outline_rounded,
                        color: Color(0xFFFF2E43),
                        size: 18,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: Colors.white.withValues(alpha: 0.4),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _buildActionButton(
                      label: '+ Add Split',
                      background: Colors.white.withValues(alpha: 0.08),
                      textColor: Colors.white,
                      onTap: () => showAddSplitDialog(
                        context,
                        initialFriendName: summary.displayName,
                        recentFriends: recentFriends,
                      ),
                    ),
                  ),
                  if (!summary.isSettled) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildActionButton(
                        label: 'Settle Up',
                        background: badgeColor.withValues(alpha: 0.16),
                        textColor: badgeColor,
                        onTap: () => showSettleUpDialog(context, summary),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionButton({
    required String label,
    required Color background,
    required Color textColor,
    required VoidCallback onTap,
  }) {
    return TactileScale(
      pressedScale: 0.95,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: textColor.withValues(alpha: 0.25),
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: GoogleFonts.inter(
            color: textColor,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
