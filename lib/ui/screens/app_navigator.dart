import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../providers/app_provider.dart';
import '../../services/bank_alert_service.dart';
import 'onboarding_screen.dart';
import 'login_screen.dart';
import 'dashboard_screen.dart';
import 'analytics_screen.dart';
import 'accounts_screen.dart';
import 'splits_screen.dart';
import 'categories_screen.dart';
import '../components/custom_tab_bar.dart';
import '../components/dropdown_selector.dart';
import '../components/feature_showcase_overlay.dart';
import '../components/floating_action_button.dart';
import '../components/loading_spinner.dart';
import '../components/app_background.dart';

class AppNavigator extends StatefulWidget {
  const AppNavigator({super.key});

  @override
  State<AppNavigator> createState() => _AppNavigatorState();
}

class _AppNavigatorState extends State<AppNavigator> {
  bool _showingLoader = true;
  bool _finishingLoader = false;
  bool _lastProviderLoading = true;

  @override
  Widget build(BuildContext context) {
    final providerLoading = context.select((AppProvider p) => p.loading);
    final hasSeenOnboarding = context.select((AppProvider p) => p.hasSeenOnboarding);
    final hasUser = context.select((AppProvider p) => p.user != null);

    if (providerLoading && !_lastProviderLoading) {
      // Subsequent loading transition (e.g., login/logout)
      _showingLoader = true;
      _finishingLoader = false;
    } else if (!providerLoading && _showingLoader && !_finishingLoader) {
      // Data is ready; let the current spinner rotation finish cleanly before switching
      _finishingLoader = true;
    }
    _lastProviderLoading = providerLoading;

    Widget content;
    if (_showingLoader) {
      content = Scaffold(
        backgroundColor: AppColors.background,
        key: const ValueKey('loading'),
        body: AppBackground(
          child: LoadingSpinner(
            isFinishing: _finishingLoader,
            onFinishComplete: () {
              if (!mounted) return;
              setState(() {
                _showingLoader = false;
                _finishingLoader = false;
              });
            },
          ),
        ),
      );
    } else if (!hasSeenOnboarding) {
      content = const OnboardingScreen(key: ValueKey('onboarding'));
    } else if (!hasUser) {
      content = const LoginScreen(key: ValueKey('login'));
    } else {
      content = const MainScreen(key: ValueKey('main'));
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 600),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: content,
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  int _currentIndex = 0;
  final Set<int> _visitedTabs = {0};
  bool _currencyPromptOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      BankAlertService.instance.init();
      _maybeShowCurrencyPrompt();
    });
  }

  Future<void> _maybeShowCurrencyPrompt() async {
    if (!mounted || _currencyPromptOpen) return;
    final provider = context.read<AppProvider>();
    if (!provider.shouldSelectCurrency) return;

    _currencyPromptOpen = true;
    try {
      final selected = await showDropdownSelectorModal<Map<String, String>>(
        context: context,
        title: 'Select Currency',
        subtitle: 'Choose your default currency to get started',
        items: kSupportedCurrencies,
        selectedItem: null,
        getName: (c) => '${c['symbol']}  ${c['name']} (${c['code']})',
        getId: (c) => c['id']!,
        barrierDismissible: false,
        showCloseButton: false,
      );
      if (mounted && selected != null) {
        await provider.completeCurrencySelection(CurrencyModel(
          code: selected['code']!,
          symbol: selected['symbol']!,
          name: selected['name']!,
        ));
      }
    } finally {
      _currencyPromptOpen = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      BankAlertService.instance.checkPendingTransaction();
    }
  }

  @override
  Widget build(BuildContext context) {
    final showCurrencyPrompt = context.select((AppProvider p) => p.shouldSelectCurrency);
    final showFeatureTour = context.select((AppProvider p) => p.shouldShowFeatureTour);
    final unsettledSplitsCount = context.select(
      (AppProvider p) => p.unsettledSplitsCount,
    );
    if (showCurrencyPrompt && !_currencyPromptOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowCurrencyPrompt());
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      resizeToAvoidBottomInset: false,
      body: AppBackground(
        child: Stack(
          children: [
            // Layer 1: Screen Content (isolated so scrolling doesn't repaint the frosted tab bar or FAB)
            RepaintBoundary(
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  // Only toggle FAB visibility and quench background ticker for vertical scrolls
                  if (notification.metrics.axis == Axis.vertical) {
                    if (notification is ScrollStartNotification) {
                      AppBackground.isScrollingNotifier.value = true;
                    } else if (notification is ScrollEndNotification) {
                      AppBackground.isScrollingNotifier.value = false;
                    }

                    if (notification.metrics.pixels <= 10.0) {
                      // Always show FAB when at the top of the screen
                      FloatingActionButtonMorph.showNotifier.value = true;
                    } else if (notification is ScrollUpdateNotification) {
                      final delta = notification.scrollDelta ?? 0.0;
                      if (delta > 0.5) {
                        // Scrolling down -> hide FAB
                        FloatingActionButtonMorph.showNotifier.value = false;
                      } else if (delta < -0.5) {
                        // Scrolling up -> show FAB (only if we are not near/at the end of the screen)
                        if (notification.metrics.pixels < notification.metrics.maxScrollExtent - 40.0) {
                          FloatingActionButtonMorph.showNotifier.value = true;
                        }
                      }
                    }
                  }
                  return false; // let the notification bubble up further
                },
                child: _SmoothTabStack(
                  index: _currentIndex,
                  children: [
                    const DashboardScreen(),
                    _visitedTabs.contains(1)
                        ? const AccountsScreen()
                        : const SizedBox.shrink(),
                    _visitedTabs.contains(2)
                        ? const SplitsScreen()
                        : const SizedBox.shrink(),
                    _visitedTabs.contains(3)
                        ? AnalyticsScreen(isActive: _currentIndex == 3)
                        : const SizedBox.shrink(),
                    _visitedTabs.contains(4)
                        ? const CategoriesScreen()
                        : const SizedBox.shrink(),
                  ],
                ),
              ),
            ),
            // Layer 2: Frosted Tab Bar
            CustomTabBar(
              currentIndex: _currentIndex,
              unsettledSplitsCount: unsettledSplitsCount,
              onTap: (index) {
                setState(() {
                  _currentIndex = index;
                  _visitedTabs.add(index);
                });
                // Always reset FAB to visible when switching tabs
                FloatingActionButtonMorph.showNotifier.value = true;
              },
            ),
            // Layer 3: Floating Action Button
            const FloatingActionButtonMorph(),
            // Layer 4: Post-First-Login Feature Showcase (shown after currency selection)
            if (showFeatureTour && !showCurrencyPrompt)
              FeatureShowcaseOverlay(
                onTabChanged: (index) {
                  if (_currentIndex != index) {
                    setState(() {
                      _currentIndex = index;
                      _visitedTabs.add(index);
                    });
                    FloatingActionButtonMorph.showNotifier.value = true;
                  }
                },
                onFinish: () {
                  context.read<AppProvider>().completeFeatureTour();
                },
              ),
          ],
      ),
    ),
  );
}
}

/// Keeps all visited tabs alive like [IndexedStack] while smoothly sliding
/// between the outgoing and incoming screens using pure GPU transforms
/// (zero [Opacity] / `saveLayer` overhead) and preserving tab state.
class _SmoothTabStack extends StatefulWidget {
  final int index;
  final List<Widget> children;

  const _SmoothTabStack({
    required this.index,
    required this.children,
  });

  @override
  State<_SmoothTabStack> createState() => _SmoothTabStackState();
}

class _SmoothTabStackState extends State<_SmoothTabStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curved;
  int? _previousIndex;
  double _direction = 1.0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _previousIndex = null);
      }
    });
  }

  @override
  void didUpdateWidget(covariant _SmoothTabStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _previousIndex = oldWidget.index;
      _direction = widget.index > oldWidget.index ? 1.0 : -1.0;
      _controller.value = 0.0;
      // Start sliding on the next frame so a newly-built tab doesn't eat
      // the animation duration on its first build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _previousIndex != null) {
          _controller.forward(from: 0.0);
        }
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAnimating = _previousIndex != null;

    return ClipRect(
      child: AnimatedBuilder(
        animation: _curved,
        builder: (context, _) {
          final t = _curved.value;
          return Stack(
            fit: StackFit.expand,
            children: [
              for (int i = 0; i < widget.children.length; i++)
                _buildChild(i, isAnimating, t),
            ],
          );
        },
      ),
    );
  }

  Widget _buildChild(int i, bool isAnimating, double t) {
    final isActive = i == widget.index;
    final isOutgoing = isAnimating && i == _previousIndex;
    final isVisible = isActive || isOutgoing;

    final Offset translation;
    if (isAnimating && isActive) {
      translation = Offset((1.0 - t) * _direction, 0);
    } else if (isOutgoing) {
      translation = Offset(-t * _direction, 0);
    } else {
      translation = Offset.zero;
    }

    return Offstage(
      key: ValueKey<int>(i),
      offstage: !isVisible,
      child: IgnorePointer(
        ignoring: !isActive,
        child: FractionalTranslation(
          translation: translation,
          child: TickerMode(
            enabled: isActive,
            child: RepaintBoundary(
              child: widget.children[i],
            ),
          ),
        ),
      ),
    );
  }
}
