import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/app_provider.dart';
import '../base/base_screen.dart';
import '../components/splits/splits_section.dart';

/// Dedicated top-level section for 1-on-1 expense splitting, Settle Up,
/// and automatic Bad Debt write-offs.
class SplitsScreen extends BaseScreen {
  const SplitsScreen({super.key});

  @override
  BaseScreenState<SplitsScreen> createState() => _SplitsScreenState();
}

class _SplitsScreenState extends BaseScreenState<SplitsScreen> {
  @override
  bool get hasOwnBackground => false;

  @override
  String? get screenTitle => 'Splits';

  @override
  Widget buildBody(BuildContext context) {
    final splitEntries = context.select((AppProvider p) => p.splitEntries);
    final friendSummaries =
        context.select((AppProvider p) => p.friendSplitSummaries);
    final currency = context.select((AppProvider p) => p.currency);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 120),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: SplitsSection(
        splitEntries: splitEntries,
        precomputedSummaries: friendSummaries,
        currency: currency,
      ),
    );
  }
}
