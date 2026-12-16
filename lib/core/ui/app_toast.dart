import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Standard toast durations across mobile and desktop:
/// - Routine success/info feedback: 1.5s (snappy for high-frequency entry)
/// - Errors or actionable notifications: 3.0s
const Duration kToastInfoDuration = Duration(milliseconds: 1500);
const Duration kToastAttentionDuration = Duration(milliseconds: 3000);

OverlayEntry? _activeTopToastEntry;

void _removeActiveTopToast() {
  final existing = _activeTopToastEntry;
  _activeTopToastEntry = null;
  if (existing != null && existing.mounted) {
    existing.remove();
  }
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
      entry = OverlayEntry(
        builder: (overlayContext) => _TopToastBanner(
          message: message,
          isError: isError,
          duration: effectiveDuration,
          onDismissed: () {
            if (_activeTopToastEntry == entry) {
              _activeTopToastEntry = null;
            }
            if (entry.mounted) {
              entry.remove();
            }
          },
        ),
      );
      _activeTopToastEntry = entry;
      overlay.insert(entry);
      return;
    }
  }

  _removeActiveTopToast();
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      action: action,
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

    _controller.forward();
    _dismissTimer = Timer(widget.duration, _beginDismiss);
  }

  Future<void> _beginDismiss() async {
    if (!mounted) return;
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
    final topInset = MediaQuery.paddingOf(context).top;

    final backgroundColor = widget.isError
        ? colorScheme.errorContainer
        : colorScheme.inverseSurface;
    final foregroundColor = widget.isError
        ? colorScheme.onErrorContainer
        : colorScheme.onInverseSurface;

    return Positioned(
      top: topInset + 60,
      left: 16,
      right: 16,
      child: IgnorePointer(
        child: Center(
          child: SlideTransition(
            position: _offset,
            child: FadeTransition(
              opacity: _opacity,
              child: Material(
                color: backgroundColor,
                elevation: 4,
                shadowColor: Colors.black26,
                borderRadius: BorderRadius.circular(999),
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
              ),
            ),
          ),
        ),
      ),
    );
  }
}
