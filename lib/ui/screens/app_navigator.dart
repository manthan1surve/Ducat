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
                child: IndexedStack(
                  index: _currentIndex,
                  children: [
                    TickerMode(
                      enabled: _currentIndex == 0,
                      child: const DashboardScreen(),
                    ),
                    _visitedTabs.contains(1)
                        ? TickerMode(
                            enabled: _currentIndex == 1,
                            child: const AccountsScreen(),
                          )
                        : const SizedBox.shrink(),
                    _visitedTabs.contains(2)
                        ? TickerMode(
                            enabled: _currentIndex == 2,
                            child: AnalyticsScreen(isActive: _currentIndex == 2),
                          )
                        : const SizedBox.shrink(),
                    _visitedTabs.contains(3)
                        ? TickerMode(
                            enabled: _currentIndex == 3,
                            child: const CategoriesScreen(),
                          )
                        : const SizedBox.shrink(),
                  ],
                ),
              ),
            ),
            // Layer 2: Frosted Tab Bar
            CustomTabBar(
              currentIndex: _currentIndex,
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
