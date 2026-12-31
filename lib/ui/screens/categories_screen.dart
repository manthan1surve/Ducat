import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../core/currency_format.dart';
import '../../core/theme.dart';
import '../../providers/app_provider.dart';
import '../../models/models.dart';
import '../base/base_screen.dart';
import '../base/base_card.dart';
import '../base/ui_factory.dart';
import '../base/base_dialog.dart';
import '../base/micro_animations.dart';
import '../components/blur_button.dart';
import '../components/budgets/budget_edit_dialog.dart';
import '../components/fluent_emoji.dart';
import '../components/validation_dialog.dart';

class CategoriesScreen extends BaseScreen {
  const CategoriesScreen({super.key});

  @override
  BaseScreenState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends BaseScreenState<CategoriesScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _iconController = TextEditingController();
  String _type = 'expense';
  late final AnimationController _listFadeController;
  late final Animation<double> _listFadeAnimation;

  @override
  bool get hasOwnBackground => false;

  @override
  String? get screenTitle => "Categories";

  static final RegExp _emojiRegex =
      RegExp(r'^[^\x00-\x7F\p{L}\p{N}\p{P}\p{Z}]+$', unicode: true);

  @override
  void initState() {
    super.initState();
    _listFadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 1.0,
    );
    _listFadeAnimation = CurvedAnimation(
      parent: _listFadeController,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _listFadeController.dispose();
    _nameController.dispose();
    _iconController.dispose();
    super.dispose();
  }

  void _switchCategoryType(String nextType) {
    if (_type == nextType) return;
    setState(() => _type = nextType);
    _listFadeController.forward(from: 0.0);
  }

  void _showValidationDialog(String message) {
    showValidationDialog(context, message);
  }

  Future<void> _handleAddCategory() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final name = _nameController.text.trim();
    final icon = _iconController.text.trim();

    if (name.isEmpty && icon.isEmpty) {
      _showValidationDialog('Category name and emoji icon are required.');
      return;
    }
    if (name.isEmpty) {
      _showValidationDialog('Category name is required.');
      return;
    }
    if (icon.isEmpty) {
      _showValidationDialog('Emoji icon is required.');
      return;
    }

    if (!_emojiRegex.hasMatch(icon)) {
      _showValidationDialog('Please enter exactly one valid emoji for the icon.');
      return;
    }

    try {
      context.read<AppProvider>().addCategory(name, icon, _type);
      _nameController.clear();
      _iconController.clear();
      if (mounted) {
        showSuccessNotification(
          context,
          'Category "$icon $name" Created',
        );
      }
    } catch (e) {
      if (!mounted) return;
      showValidationDialog(context, e.toString());
    }
  }

  @override
  Widget buildBody(BuildContext context) {
    final categories = context.select((AppProvider p) => p.categories);
    final currentDate = context.select((AppProvider p) => p.currentDate);
    final currency = context.select((AppProvider p) => p.currency);
    final progressList = context.select(
      (AppProvider p) => p.getBudgetsProgressForMonth(currentDate),
    );
    final expenseCategories = categories.where((c) => c.type == 'expense').toList();
    final incomeCategories = categories.where((c) => c.type == 'income').toList();
    final activeCategories = _type == 'income' ? incomeCategories : expenseCategories;
    final budgetProgressByCat = <String, BudgetProgress>{
      for (final p in progressList)
        if (p.category case final cat?) cat.id: p,
    };

    return CustomScrollView(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Add Category Form Card using SolidCardWidget
                SolidCardWidget(
                  borderRadius: 23.0,
                  margin: const EdgeInsets.only(bottom: 30),
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "Add New Category",
                        style: AppTypography.sectionTitle,
                      ),
                      const SizedBox(height: 15),
                      _buildInput("Category Name (e.g., Groceries)", _nameController),
                      const SizedBox(height: 12),
                      _buildEmojiPickerField(
                        controller: _iconController,
                        onPick: () => _openEmojiPicker(_iconController, () => setState(() {})),
                      ),
                      const SizedBox(height: 16),
                      Center(
                        child: Container(
                          width: 220,
                          height: 50,
                          decoration: BoxDecoration(
                            color: Colors.black,
                            borderRadius: BorderRadius.circular(30),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
                          ),
                          child: Stack(
                            children: [
                              AnimatedPositioned(
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeOutCubic,
                                left: _type == 'expense' ? 3.0 : 110.0,
                                top: 3,
                                child: Container(
                                  width: 107,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(25),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.2),
                                        blurRadius: 8,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Row(
                                children: [
                                  Expanded(
                                    child: TactileScale(
                                      pressedScale: 0.94,
                                      onTap: () => _switchCategoryType('expense'),
                                      child: Center(
                                        child: AnimatedDefaultTextStyle(
                                          duration: const Duration(milliseconds: 300),
                                          curve: Curves.easeOutCubic,
                                          style: GoogleFonts.inter(
                                            fontSize: 14,
                                            fontWeight: _type == 'expense' ? FontWeight.w700 : FontWeight.w600,
                                            color: _type == 'expense' ? const Color(0xFFFF2E43) : Colors.white.withValues(alpha: 0.65),
                                          ),
                                          child: const Text('Expense'),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: TactileScale(
                                      pressedScale: 0.94,
                                      onTap: () => _switchCategoryType('income'),
                                      child: Center(
                                        child: AnimatedDefaultTextStyle(
                                          duration: const Duration(milliseconds: 300),
                                          curve: Curves.easeOutCubic,
                                          style: GoogleFonts.inter(
                                            fontSize: 14,
                                            fontWeight: _type == 'income' ? FontWeight.w700 : FontWeight.w600,
                                            color: _type == 'income' ? const Color(0xFF00A82D) : Colors.white.withValues(alpha: 0.65),
                                          ),
                                          child: const Text('Income'),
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
                      const SizedBox(height: 20),
                      Center(child: BlurButton(text: "Add Category", onPressed: _handleAddCategory)),
                    ],
                  ),
                ),

                UIComponentFactory.buildSectionHeader(title: "Your Categories"),
                const SizedBox(height: 15),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
          sliver: SliverFadeTransition(
            opacity: _listFadeAnimation,
            sliver: activeCategories.isEmpty
                ? SliverToBoxAdapter(
                    child: SizedBox(
                      key: ValueKey('empty_$_type'),
                      width: double.infinity,
                      child: UIComponentFactory.buildEmptyState(
                        message: 'No $_type categories yet.',
                        icon: Icons.category_outlined,
                      ),
                    ),
                  )
                : SliverList.builder(
                    key: ValueKey('list_$_type'),
                    itemCount: activeCategories.length,
                    itemBuilder: (context, index) {
                      final cat = activeCategories[index];
                      final bp = budgetProgressByCat[cat.id];
                      return _CategoryItemWidget(
                        key: ValueKey(cat.id),
                        category: cat,
                        budgetProgress: bp,
                        currencySymbol: currency.symbol,
                        onEdit: () => _showEditCategoryDialog(cat, context.read<AppProvider>()),
                        onEditBudget: () => showBudgetEditDialog(
                          context,
                          existingBudget: bp?.budget,
                          fixedCategoryId: cat.id,
                        ),
                        onDelete: () {
                          try {
                            context.read<AppProvider>().deleteCategory(cat.id);
                            showSuccessNotification(context, 'Category "${cat.name}" Deleted');
                          } catch (e) {
                            _showValidationDialog(e.toString());
                          }
                        },
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildInput(String hint, TextEditingController controller) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: TextField(
        controller: controller,
        textAlign: TextAlign.center,
        style: GoogleFonts.inter(color: Colors.white, fontSize: 14),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: GoogleFonts.inter(color: Colors.white.withValues(alpha: 0.5), fontSize: 14),
          contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
          border: InputBorder.none,
        ),
      ),
    );
  }

  Widget _buildEmojiPickerField({
    required TextEditingController controller,
    required VoidCallback onPick,
  }) {
    final currentIcon = controller.text.trim();
    final hasIcon = currentIcon.isNotEmpty;

    return TactileScale(
      pressedScale: 0.97,
      onTap: onPick,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 16),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (hasIcon) ...[
              FluentEmoji(currentIcon, size: 24),
              const SizedBox(width: 10),
              Text(
                'Change Icon',
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ] else ...[
              Icon(
                Icons.add_reaction_outlined,
                color: Colors.white.withValues(alpha: 0.6),
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                'Choose Fluent Emoji Icon',
                style: GoogleFonts.inter(
                  color: Colors.white.withValues(alpha: 0.55),
                  fontSize: 14,
                ),
              ),
            ],
            const Spacer(),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.white.withValues(alpha: 0.45),
              size: 18,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openEmojiPicker(
    TextEditingController controller,
    VoidCallback onChanged,
  ) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await showSmoothModalDialog<String>(
      context: context,
      builder: (dialogCtx) => _FluentEmojiPickerDialog(
        selectedEmoji: controller.text.trim(),
      ),
    );
    if (picked != null && picked.isNotEmpty) {
      controller.text = picked;
      onChanged();
    }
  }

  void _showEditCategoryDialog(CategoryModel cat, AppProvider provider) {
    final nameCtrl = TextEditingController(text: cat.name);
    final iconCtrl = TextEditingController(text: cat.icon);

    showSmoothModalDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return GlassModalDialog(
              title: 'Edit Category',
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildInput("Category Name", nameCtrl),
                  const SizedBox(height: 15),
                  _buildEmojiPickerField(
                    controller: iconCtrl,
                    onPick: () => _openEmojiPicker(
                      iconCtrl,
                      () => setDialogState(() {}),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text('Cancel', style: GoogleFonts.inter(color: Colors.white70)),
                ),
                TextButton(
                  onPressed: () async {
                    FocusManager.instance.primaryFocus?.unfocus();
                    final name = nameCtrl.text.trim();
                    final icon = iconCtrl.text.trim();
                    if (name.isEmpty || icon.isEmpty) {
                      _showValidationDialog('Name and icon cannot be empty.');
                      return;
                    }
                    if (!_emojiRegex.hasMatch(icon)) {
                      _showValidationDialog('Please enter exactly one valid emoji for the icon.');
                      return;
                    }

                    try {
                      provider.updateCategory(cat.id, name, icon, cat.type);
                      if (context.mounted) {
                        Navigator.pop(context);
                        showSuccessNotification(
                          context,
                          'Category "$icon $name" Updated',
                        );
                      }
                    } catch (e) {
                      _showValidationDialog(e.toString());
                    }
                  },
                  child: Text('Save', style: GoogleFonts.inter(color: Colors.white)),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(() {
      nameCtrl.dispose();
      iconCtrl.dispose();
    });
  }

}

// ─── Category Item Widget ────────────────────────────────────────────────────

class _CategoryItemWidget extends StatefulWidget {
  final CategoryModel category;
  final BudgetProgress? budgetProgress;
  final String currencySymbol;
  final VoidCallback onEdit;
  final VoidCallback onEditBudget;
  final VoidCallback onDelete;

  const _CategoryItemWidget({
    super.key,
    required this.category,
    this.budgetProgress,
    required this.currencySymbol,
    required this.onEdit,
    required this.onEditBudget,
    required this.onDelete,
  });

  @override
  State<_CategoryItemWidget> createState() => _CategoryItemWidgetState();
}

class _CategoryItemWidgetState extends State<_CategoryItemWidget>
    with SingleTickerProviderStateMixin {
  bool _isDeleteRevealed = false;
  bool _isDismissing = false;

  late final AnimationController _revealController;
  late final Animation<Offset> _slideAnim;
  late final Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _revealController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      reverseDuration: const Duration(milliseconds: 200),
    );
    final curved = CurvedAnimation(
      parent: _revealController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _slideAnim = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-0.24, 0),
    ).animate(curved);
    _fadeAnim = curved;
  }

  @override
  void dispose() {
    _revealController.dispose();
    super.dispose();
  }

  void _toggleDeleteReveal() {
    setState(() => _isDeleteRevealed = !_isDeleteRevealed);
    if (_isDeleteRevealed) {
      _revealController.forward();
    } else {
      _revealController.reverse();
    }
  }

  void _handleRemove() async {
    if (!_isDeleteRevealed || _isDismissing) return;
    setState(() => _isDismissing = true);
    await Future.delayed(const Duration(milliseconds: 250));
    if (mounted) widget.onDelete();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSlide(
      offset: _isDismissing ? const Offset(-1.2, 0) : Offset.zero,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOutCubic,
      child: AnimatedOpacity(
        opacity: _isDismissing ? 0.0 : 1.0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeIn,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4.0),
          child: Stack(
            alignment: Alignment.centerRight,
            children: [
              // Red "Remove" action button revealed behind
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: !_isDeleteRevealed,
                  child: FadeTransition(
                    opacity: _fadeAnim,
                    child: TactileScale(
                      pressedScale: 0.92,
                      onTap: _handleRemove,
                      child: Container(
                        width: 110,
                        margin: const EdgeInsets.symmetric(vertical: 2.0),
                        padding: const EdgeInsets.only(left: 20, right: 16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF2E43),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        alignment: Alignment.centerRight,
                        child: Text(
                          'Remove',
                          style: GoogleFonts.inter(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Foreground category card
              SlideTransition(
                position: _slideAnim,
                child: RepaintBoundary(
                  child: Container(
                    padding: const EdgeInsets.all(16.0),
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.15),
                      ),
                    ),
                    child: Row(
                      children: [
                        FluentEmoji(widget.category.icon, size: 26),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                widget.category.name,
                                style: GoogleFonts.inter(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (widget.category.type == 'expense') ...[
                                const SizedBox(height: 4),
                                GestureDetector(
                                  onTap: widget.onEditBudget,
                                  behavior: HitTestBehavior.opaque,
                                  child: widget.budgetProgress != null
                                      ? _buildMiniBudgetBadge(widget.budgetProgress!)
                                      : Text(
                                          '+ Set monthly budget',
                                          style: GoogleFonts.inter(
                                            color: Colors.white38,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Edit Button
                        TactileScale(
                          pressedScale: 0.88,
                          onTap: widget.onEdit,
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.06),
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Image.asset(
                              'assets/edit1.png',
                              color: Colors.white70,
                              width: 17,
                              height: 17,
                              cacheWidth: 51,
                              cacheHeight: 51,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Toggle Delete Button
                        TactileScale(
                          pressedScale: 0.88,
                          onTap: _toggleDeleteReveal,
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: _isDeleteRevealed
                                  ? const Color(0xFFFF2E43).withValues(alpha: 0.2)
                                  : Colors.white.withValues(alpha: 0.06),
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              _isDeleteRevealed ? Icons.arrow_forward_ios : Icons.close,
                              color: _isDeleteRevealed ? const Color(0xFFFF2E43) : Colors.white70,
                              size: 16,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMiniBudgetBadge(BudgetProgress bp) {
    final color = bp.isOverBudget
        ? const Color(0xFFFF4D5A)
        : bp.isNearLimit
            ? const Color(0xFFFBBF24)
            : const Color(0xFF5DF0A1);
    final sym = widget.currencySymbol;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$sym${bp.spent.formatIndianCurrency()} / $sym${bp.budget.monthlyLimit.formatIndianCurrency()}',
          style: GoogleFonts.inter(
            color: color,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(100),
          child: Container(
            height: 4,
            width: 140,
            color: Colors.white.withValues(alpha: 0.10),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: bp.progress.clamp(0.0, 1.0),
              child: Container(height: 4, color: color),
            ),
          ),
        ),
      ],
    );
  }
}

// ─── Fluent Emoji Picker Modal ───────────────────────────────────────────────

class _FluentEmojiPickerDialog extends StatefulWidget {
  final String selectedEmoji;

  const _FluentEmojiPickerDialog({required this.selectedEmoji});

  @override
  State<_FluentEmojiPickerDialog> createState() =>
      _FluentEmojiPickerDialogState();
}

class _FluentEmojiPickerDialogState extends State<_FluentEmojiPickerDialog> {
  final TextEditingController _customController = TextEditingController();

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.50;

    return GlassModalDialog(
      title: 'Choose Icon',
      showCloseButton: true,
      scrollableContent: false,
      padding: const EdgeInsets.all(20),
      content: SizedBox(
        height: maxHeight,
        width: double.maxFinite,
        child: Column(
          children: [
            Expanded(
              child: CustomScrollView(
                physics: const BouncingScrollPhysics(),
                slivers: [
                  for (final group in kFluentEmojiGroups) ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 8),
                        child: Text(
                          group.label,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.45),
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.only(bottom: 16),
                      sliver: SliverGrid.builder(
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 56,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                        ),
                        itemCount: group.emojis.length,
                        itemBuilder: (context, index) {
                          final emoji = group.emojis[index];
                          final isSelected = emoji == widget.selectedEmoji;
                          return TactileScale(
                            pressedScale: 0.88,
                            onTap: () => Navigator.of(context).pop(emoji),
                            child: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? Colors.white.withValues(alpha: 0.16)
                                    : Colors.white.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isSelected
                                      ? Colors.white.withValues(alpha: 0.55)
                                      : Colors.white.withValues(alpha: 0.10),
                                  width: isSelected ? 1.5 : 1.0,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: FluentEmoji(emoji, size: 28),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                    child: TextField(
                      controller: _customController,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontSize: 14,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Or paste custom emoji',
                        hintStyle: GoogleFonts.inter(
                          color: Colors.white.withValues(alpha: 0.4),
                          fontSize: 13,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 10,
                          horizontal: 12,
                        ),
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () {
                    final custom = _customController.text.trim();
                    if (custom.isNotEmpty) {
                      Navigator.of(context).pop(custom);
                    }
                  },
                  style: TextButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.12),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Use'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}


