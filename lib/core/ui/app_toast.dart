import 'dart:async';

import 'package:jiumi_inventory/core/theme/app_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Standard toast durations across mobile and desktop:
/// - Routine success/info feedback: 1.5s (snappy for high-frequency entry)
/// - Errors or actionable notifications: 3.0s
const Duration kToastInfoDuration = Duration(milliseconds: 1500);
const Duration kToastAttentionDuration = Duration(milliseconds: 3000);

VoidCallback? _activeTopToastDismiss;

void _removeActiveTopToast() {
  final dismiss = _activeTopToastDismiss;
  _activeTopToastDismiss = null;
  dismiss?.call();
}

/// Shows a lightweight, platform-appropriate notification:
/// - Mobile (Android/iOS) without an action button: top-centered floating pill
///   just below the top bar so it never blocks the bottom primary CTA, last
///   list item, or soft keyboard.
/// - Desktop (Windows) or notifications with a [SnackBarAction]: floating
///   [SnackBar] with consistent duration (1.5s routine, 3.0s error/action).
void showAppToast(
  BuildContext context,
  String message, {
  bool isError = false,
  SnackBarAction? action,
  Duration? duration,
}) {
  final effectiveDuration =
      duration ??
      ((isError || action != null)
          ? kToastAttentionDuration
          : kToastInfoDuration);

  final theme = Theme.of(context);
  final isMobilePlatform =
      theme.platform == TargetPlatform.android ||
      theme.platform == TargetPlatform.iOS;
  final useTopPill =
      isMobilePlatform &&
      MediaQuery.sizeOf(context).width < 700 &&
      action == null;

  if (useTopPill) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay != null) {
      ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
      _removeActiveTopToast();

      late final OverlayEntry entry;
      var removed = false;
      late final VoidCallback removeEntry;
      removeEntry = () {
        if (removed) return;
        removed = true;
        if (identical(_activeTopToastDismiss, removeEntry)) {
          _activeTopToastDismiss = null;
        }
        entry
          ..remove()
          ..dispose();
      };

      entry = OverlayEntry(
        builder: (overlayContext) => _TopToastBanner(
          message: message,
          isError: isError,
          duration: effectiveDuration,
          onDismissed: removeEntry,
        ),
      );
      _activeTopToastDismiss = removeEntry;
      overlay.insert(entry);
      return;
    }
  }

  _removeActiveTopToast();
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();

  final colorScheme = theme.colorScheme;
  final tokens = theme.extension<AppTokens>();
  final errorBackground =
      tokens?.destructiveTint ?? colorScheme.errorContainer;
  final errorForeground =
      tokens?.onDestructiveTint ?? colorScheme.onErrorContainer;
  final errorBorderColor =
      (tokens?.destructiveFill ?? colorScheme.error).withValues(alpha: 0.35);

  final effectiveAction = (isError && action != null)
      ? SnackBarAction(
          key: action.key,
          label: action.label,
          onPressed: action.onPressed,
          textColor: action.textColor ?? errorForeground,
          disabledTextColor: action.disabledTextColor,
          backgroundColor: action.backgroundColor,
          disabledBackgroundColor: action.disabledBackgroundColor,
        )
      : action;

  messenger.showSnackBar(
    SnackBar(
      backgroundColor: isError ? errorBackground : null,
      shape: isError
          ? RoundedRectangleBorder(
              borderRadius: AppRadius.controlBorder,
              side: BorderSide(color: errorBorderColor),
            )
          : null,
      content: isError
          ? Row(
              children: [
                Icon(Icons.error_outline, size: 18, color: errorForeground),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    message,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: errorForeground,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            )
          : Text(message),
      action: effectiveAction,
      behavior: SnackBarBehavior.floating,
      width: isMobilePlatform && MediaQuery.sizeOf(context).width < 700
          ? null
          : 360,
      duration: effectiveDuration,
    ),
  );
}

class _TopToastBanner extends StatefulWidget {
  const _TopToastBanner({
    required this.message,
    required this.isError,
    required this.duration,
    required this.onDismissed,
  });

  final String message;
  final bool isError;
  final Duration duration;
  final VoidCallback onDismissed;

  @override
  State<_TopToastBanner> createState() => _TopToastBannerState();
}

class _TopToastBannerState extends State<_TopToastBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _offset;
  Timer? _dismissTimer;
  bool _hasStarted = false;
  bool _disableAnimations = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
      reverseDuration: const Duration(milliseconds: 140),
    );
    _opacity = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _offset = Tween<Offset>(
      begin: const Offset(0, -0.3),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

    _dismissTimer = Timer(widget.duration, _beginDismiss);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    _disableAnimations = disableAnimations;
    if (!_hasStarted) {
      _hasStarted = true;
      if (disableAnimations) {
        _controller.value = 1.0;
      } else {
        _controller.forward();
      }
    } else if (disableAnimations && _controller.isAnimating) {
      _controller.value = 1.0;
    }
  }

  Future<void> _beginDismiss() async {
    if (!mounted) return;
    if (_disableAnimations || MediaQuery.disableAnimationsOf(context)) {
      widget.onDismissed();
      return;
    }
    await _controller.reverse();
    if (mounted) {
      widget.onDismissed();
    }
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = theme.extension<AppTokens>();
    final topInset = MediaQuery.paddingOf(context).top;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final backgroundColor = widget.isError
        ? (tokens?.destructiveTint ?? colorScheme.errorContainer)
        : colorScheme.inverseSurface;
    final foregroundColor = widget.isError
        ? (tokens?.onDestructiveTint ?? colorScheme.onErrorContainer)
        : colorScheme.onInverseSurface;

    final pill = Material(
      color: backgroundColor,
      elevation: 4,
      shadowColor: Colors.black26,
      borderRadius: AppRadius.pillBorder,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 9,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              widget.isError
                  ? Icons.error_outline
                  : Icons.check_circle_outline,
              size: 16,
              color: foregroundColor,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                widget.message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: foregroundColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final content = disableAnimations
        ? pill
        : SlideTransition(
            position: _offset,
            child: FadeTransition(opacity: _opacity, child: pill),
          );

    return Positioned(
      top: topInset + 60,
      left: AppSpacing.lg,
      right: AppSpacing.lg,
      child: IgnorePointer(child: Center(child: content)),
    );
  }
}
