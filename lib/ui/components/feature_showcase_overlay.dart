import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../base/micro_animations.dart';

class FeatureShowcaseStep {
  final int tabIndex;
  final String badge;
  final String title;
  final String description;
  final List<String> highlights;
  final IconData icon;
  final Color accentColor;

  const FeatureShowcaseStep({
    required this.tabIndex,
    required this.badge,
    required this.title,
    required this.description,
    required this.highlights,
    required this.icon,
    required this.accentColor,
  });
}

const List<FeatureShowcaseStep> kDefaultFeatureShowcaseSteps = [
  FeatureShowcaseStep(
    tabIndex: 0,
    badge: 'DASHBOARD',
    title: 'Quick Add & Timeline',
    description:
        'Log expenses, income, or transfers right away using your starter Bank & Cash accounts and ready-made categories.',
    highlights: [
      'Tap + to add Expense, Income, or Transfer',
      'Swipe the month timeline to jump between months',
      'Tap the search icon to filter by note, category, or account',
    ],
    icon: Icons.add_circle_outline_rounded,
    accentColor: Color(0xFF7306DC),
  ),
  FeatureShowcaseStep(
    tabIndex: 0,
    badge: 'TRANSACTIONS',
    title: 'Long-Press for Details',
    description:
        'Tap and hold any entry card to inspect full details, edit the amount or account, or delete it cleanly.',
    highlights: [
      'Short long-press opens Record Details',
      'Balances update automatically on edit or delete',
    ],
    icon: Icons.touch_app_rounded,
    accentColor: Color(0xFF00FF66),
  ),
  FeatureShowcaseStep(
    tabIndex: 1,
    badge: 'ACCOUNTS',
    title: 'Bank & Cash Balances',
    description:
        'Your Bank and Cash accounts start at 0 — edit opening balances anytime and drag to reorder them.',
    highlights: [
      'Tap Edit on Bank or Cash to set your current balance',
      'Add new wallets, cards, or savings accounts anytime',
    ],
    icon: Icons.account_balance_wallet_outlined,
    accentColor: Color(0xFF00FF66),
  ),
  FeatureShowcaseStep(
    tabIndex: 2,
    badge: 'SPLITS & FRIENDS',
    title: '1-on-1 Splits & Settle Up',
    description:
        'Split expenses with friends, follow users by @username or name, settle up anytime, or log Bad Debt if someone won\'t pay back.',
    highlights: [
      'Tap Friends to find users by @username/name or add manually',
      'Supports equal, exact, %, and pure lent/borrowed IOUs',
      'Mark uncollectible balances as Bad Debt without double-deducting',
    ],
    icon: Icons.call_split_rounded,
    accentColor: Color(0xFF38BDF8),
  ),
  FeatureShowcaseStep(
    tabIndex: 3,
    badge: 'ANALYTICS',
    title: 'True Net Worth & Charts',
    description:
        'Track your real Net Worth (Accounts + To Receive − You Owe) alongside spending trends, Income vs Expense, and category breakdowns.',
    highlights: [
      'Switch between 1W, 1M, 6M, 1Y, and ALL time ranges',
      'Tap any bar or chart point to inspect exact daily/monthly records',
    ],
    icon: Icons.insights_rounded,
    accentColor: Color(0xFFFF2E43),
  ),
  FeatureShowcaseStep(
    tabIndex: 3,
    badge: 'AI ASSISTANT',
    title: 'Ask Your Money',
    description:
        'Ask plain-English questions about your finances and get instant breakdowns, comparisons, and predictions.',
    highlights: [
      'Try "How much did I spend on food this month?"',
      'Try "How is my budget?", "All months rewards", or "Who owes me?"',
    ],
    icon: Icons.auto_awesome_rounded,
    accentColor: Color(0xFFC084FC),
  ),
  FeatureShowcaseStep(
    tabIndex: 3,
    badge: 'BUDGETS',
    title: 'Monthly & Category Budgets',
    description:
        'Set an overall monthly spending limit or per-category budgets to track safe daily spend and avoid overspending.',
    highlights: [
      'Find your Monthly Budget card below Ask Your Money',
      'Get instant alerts when an expense nears or exceeds a limit',
      'Optionally exclude Bad Debt write-offs from budget totals',
    ],
    icon: Icons.savings_outlined,
    accentColor: Color(0xFF00E5FF),
  ),
  FeatureShowcaseStep(
    tabIndex: 4,
    badge: 'CATEGORIES & SYNC',
    title: '3D Emojis, Alerts & Sync',
    description:
        'Customize categories with built-in 3D Fluent Emojis, claim your unique @username in Profile, enable bank SMS/RCS alerts, and stay synced offline-first.',
    highlights: [
      'Pick from offline 3D Fluent Emojis & set category budgets',
      'Claim your one-time @username & enable Bank Alerts in Profile',
    ],
    icon: Icons.notifications_active_outlined,
    accentColor: Color(0xFFFFB020),
  ),
];

/// Interactive post-first-login feature tour overlay that walks users across
/// each tab and highlights Ducat's core capabilities.
class FeatureShowcaseOverlay extends StatefulWidget {
  final ValueChanged<int> onTabChanged;
  final VoidCallback onFinish;
  final List<FeatureShowcaseStep> steps;

  const FeatureShowcaseOverlay({
    super.key,
    required this.onTabChanged,
    required this.onFinish,
    this.steps = kDefaultFeatureShowcaseSteps,
  });

  @override
  State<FeatureShowcaseOverlay> createState() => _FeatureShowcaseOverlayState();
}

class _FeatureShowcaseOverlayState extends State<FeatureShowcaseOverlay> {
  int _stepIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.steps.isNotEmpty) {
        widget.onTabChanged(widget.steps[0].tabIndex);
      }
    });
  }

  void _goToStep(int nextIndex) {
    if (nextIndex < 0 || nextIndex >= widget.steps.length) return;
    HapticFeedback.selectionClick();
    setState(() => _stepIndex = nextIndex);
    widget.onTabChanged(widget.steps[nextIndex].tabIndex);
  }

  void _completeTour() {
    HapticFeedback.lightImpact();
    widget.onTabChanged(0);
    widget.onFinish();
  }

  @override
  Widget build(BuildContext context) {
    final step = widget.steps[_stepIndex];
    final isFirst = _stepIndex == 0;
    final isLast = _stepIndex == widget.steps.length - 1;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Positioned.fill(
      child: Stack(
        children: [
          // Subtle scrim so the live app tab remains visible behind the card
          GestureDetector(
            onTap: () {},
            child: ColoredBox(
              color: Colors.black.withValues(alpha: 0.45),
              child: const SizedBox.expand(),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, bottomInset > 0 ? 96 : 112),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(28),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: RepaintBoundary(
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.30),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF7306DC).withValues(alpha: 0.28),
                                blurRadius: 32,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                          child: SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: step.accentColor.withValues(alpha: 0.18),
                                          borderRadius: BorderRadius.circular(100),
                                          border: Border.all(
                                            color: step.accentColor.withValues(alpha: 0.45),
                                          ),
                                        ),
                                        child: Text(
                                          step.badge,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.inter(
                                            color: Colors.white,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 1.0,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${_stepIndex + 1} / ${widget.steps.length}',
                                    style: GoogleFonts.inter(
                                      color: Colors.white.withValues(alpha: 0.55),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  TactileScale(
                                    pressedScale: 0.92,
                                    onTap: _completeTour,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 4,
                                      ),
                                      child: Text(
                                        'Skip',
                                        style: GoogleFonts.inter(
                                          color: Colors.white.withValues(alpha: 0.65),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                child: Column(
                                  key: ValueKey<int>(_stepIndex),
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 42,
                                          height: 42,
                                          decoration: BoxDecoration(
                                            color: step.accentColor.withValues(alpha: 0.18),
                                            borderRadius: BorderRadius.circular(14),
                                            border: Border.all(
                                              color: step.accentColor.withValues(alpha: 0.40),
                                            ),
                                          ),
                                          child: Icon(
                                            step.icon,
                                            color: Colors.white,
                                            size: 22,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            step.title,
                                            style: GoogleFonts.inter(
                                              color: Colors.white,
                                              fontSize: 19,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      step.description,
                                      style: GoogleFonts.inter(
                                        color: Colors.white.withValues(alpha: 0.78),
                                        fontSize: 13.5,
                                        height: 1.45,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    ...step.highlights.map(
                                      (line) => Padding(
                                        padding: const EdgeInsets.only(bottom: 7),
                                        child: Row(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Padding(
                                              padding: const EdgeInsets.only(top: 5),
                                              child: Container(
                                                width: 6,
                                                height: 6,
                                                decoration: BoxDecoration(
                                                  color: step.accentColor,
                                                  shape: BoxShape.circle,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                line,
                                                style: GoogleFonts.inter(
                                                  color: Colors.white.withValues(alpha: 0.88),
                                                  fontSize: 13,
                                                  height: 1.35,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  Row(
                                    children: List.generate(
                                      widget.steps.length,
                                      (i) => AnimatedContainer(
                                        duration: const Duration(milliseconds: 220),
                                        margin: const EdgeInsets.only(right: 5),
                                        width: i == _stepIndex ? 18 : 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: i == _stepIndex
                                              ? const Color(0xFF7306DC)
                                              : Colors.white.withValues(alpha: 0.25),
                                          borderRadius: BorderRadius.circular(100),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  if (!isFirst) ...[
                                    TactileScale(
                                      pressedScale: 0.94,
                                      onTap: () => _goToStep(_stepIndex - 1),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(alpha: 0.08),
                                          borderRadius: BorderRadius.circular(100),
                                          border: Border.all(
                                            color: Colors.white.withValues(alpha: 0.18),
                                          ),
                                        ),
                                        child: Text(
                                          'Back',
                                          style: GoogleFonts.inter(
                                            color: Colors.white,
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  TactileScale(
                                    pressedScale: 0.94,
                                    onTap: () {
                                      if (isLast) {
                                        _completeTour();
                                      } else {
                                        _goToStep(_stepIndex + 1);
                                      }
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 18,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF7306DC),
                                        borderRadius: BorderRadius.circular(100),
                                        border: Border.all(
                                          color: Colors.white.withValues(alpha: 0.30),
                                        ),
                                      ),
                                      child: Text(
                                        isLast ? 'Get Started' : 'Next',
                                        style: GoogleFonts.inter(
                                          color: Colors.white,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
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
    );
  }
}
