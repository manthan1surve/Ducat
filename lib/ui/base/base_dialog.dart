import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Abstract base class for popups and dialogs using the Template Method Pattern.
abstract class BaseModalDialog extends StatelessWidget {
  final String title;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final bool isCentered;
  final bool scrollableContent;
  final double blurSigma;
  final Color? backgroundColor;
  final Color? borderColor;
  final double borderWidth;
  final bool showCloseButton;

  const BaseModalDialog({
    super.key,
    required this.title,
    this.borderRadius = 28.0,
    this.padding = const EdgeInsets.all(24.0),
    this.isCentered = true,
    this.scrollableContent = true,
    this.blurSigma = 5.0,
    this.backgroundColor,
    this.borderColor,
    this.borderWidth = 1.5,
    this.showCloseButton = false,
  });

  /// Abstract Method: Subclasses implement this to render specific modal content.
  Widget buildDialogContent(BuildContext context);

  /// Template Method: Optional action buttons displayed at the footer of the modal.
  List<Widget>? buildDialogActions(BuildContext context) => null;

  /// Hook: Optional icon displayed next to the dialog title.
  Widget? buildTitleIcon(BuildContext context) => null;

  /// Template Method: Standardized dialog header row.
  Widget buildDialogHeader(BuildContext context) {
    final titleIcon = buildTitleIcon(context);
    if (isCentered) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (titleIcon != null) ...[
            titleIcon,
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      );
    }

    return Row(
      children: [
        if (titleIcon != null) ...[
          titleIcon,
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Text(
            title,
            style: GoogleFonts.inter(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        if (showCloseButton)
          Transform.translate(
            offset: const Offset(6, -4),
            child: GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.close, color: Colors.white, size: 18),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final actions = buildDialogActions(context);

    Widget dialogBody = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor ?? const Color(0x0DFFFFFF),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: borderColor ?? const Color(0x4DFFFFFF),
          width: borderWidth,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: isCentered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          buildDialogHeader(context),
          Flexible(
            child: Builder(
              builder: (context) {
                final content = buildDialogContent(context);
                if (content is SizedBox &&
                    (content.width == 0 || content.width == null) &&
                    (content.height == 0 || content.height == null)) {
                  return const SizedBox.shrink();
                }
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: isCentered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 14),
                    Flexible(
                      child: RepaintBoundary(
                        child: scrollableContent
                            ? SingleChildScrollView(child: content)
                            : content,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          if (actions != null && actions.isNotEmpty) ...[
            const SizedBox(height: 28),
            Row(
              mainAxisAlignment: isCentered ? MainAxisAlignment.center : MainAxisAlignment.end,
              children: actions,
            ),
          ],
        ],
      ),
    );

    if (blurSigma > 0) {
      dialogBody = Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          dialogBody,
        ],
      );
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      elevation: 0,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 24,
              spreadRadius: 0,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: dialogBody,
        ),
      ),
    );
  }
}

/// A concrete implementation of BaseModalDialog for quick usage.
class GlassModalDialog extends BaseModalDialog {
  final Widget content;
  final List<Widget>? actions;
  final Widget? titleIcon;

  const GlassModalDialog({
    super.key,
    required super.title,
    required this.content,
    this.actions,
    this.titleIcon,
    super.isCentered = false,
    super.borderRadius = 28.0,
    super.padding = const EdgeInsets.all(24.0),
    super.scrollableContent = true,
    super.blurSigma = 5.0,
    super.backgroundColor,
    super.borderColor,
    super.borderWidth = 1.5,
    super.showCloseButton = false,
  });

  @override
  Widget buildDialogContent(BuildContext context) => content;

  @override
  List<Widget>? buildDialogActions(BuildContext context) => actions;

  @override
  Widget? buildTitleIcon(BuildContext context) => titleIcon;
}

/// Displays a modal dialog with a silky smooth scale transition.
Future<T?> showSmoothModalDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Duration duration = const Duration(milliseconds: 160),
  Color? barrierColor,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: barrierColor ?? Colors.black.withValues(alpha: 0.30),
    transitionDuration: duration,
    pageBuilder: (context, animation, secondaryAnimation) => builder(context),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return _SmoothScaleTransition(animation: animation, child: child);
    },
  );
}

class _SmoothScaleTransition extends StatefulWidget {
  final Animation<double> animation;
  final Widget child;

  const _SmoothScaleTransition({
    required this.animation,
    required this.child,
  });

  @override
  State<_SmoothScaleTransition> createState() => _SmoothScaleTransitionState();
}

class _SmoothScaleTransitionState extends State<_SmoothScaleTransition> {
  late CurvedAnimation _curved;
  late Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _setupAnimation(widget.animation);
  }

  void _setupAnimation(Animation<double> parent) {
    _curved = CurvedAnimation(
      parent: parent,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _scale = Tween<double>(begin: 0.94, end: 1.0).animate(_curved);
  }

  @override
  void didUpdateWidget(covariant _SmoothScaleTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      _curved.dispose();
      _setupAnimation(widget.animation);
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(scale: _scale, child: widget.child);
  }
}
