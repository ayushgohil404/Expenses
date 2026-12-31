import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';

/// Live-region accessible error banner using WCAG-compliant `errorContainer` /
/// `onErrorContainer` colors and optional Retry or Upgrade actions.
class AccessibleErrorBanner extends StatelessWidget {
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const AccessibleErrorBanner({
    super.key,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.errorContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.error_outline,
                        size: 18,
                        color: theme.colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      message,
                      style: TextStyle(
                        color: theme.colorScheme.onErrorContainer,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: onAction,
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.onErrorContainer,
                    ),
                    child: Text(actionLabel!),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Live-region accessible positive/confirmation status banner.
class AccessibleStatusBanner extends StatelessWidget {
  final String message;
  final bool isSuccess;

  const AccessibleStatusBanner({
    super.key,
    required this.message,
    required this.isSuccess,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = isSuccess
        ? AppTheme.positiveColor(theme)
        : theme.colorScheme.onErrorContainer;
    final bg = isSuccess
        ? AppTheme.positiveBannerBackground(theme)
        : theme.colorScheme.errorContainer;

    return MergeSemantics(
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Icon(
                  isSuccess ? Icons.check_circle_outline : Icons.error_outline,
                  size: 18,
                  color: fg,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dedicated rate-limit cooldown banner showing a live countdown and Upgrade CTA.
class RateLimitCooldownBanner extends StatefulWidget {
  final String message;
  final Duration? retryAfter;
  final bool showUpgradeCta;
  final VoidCallback? onUpgradeTap;
  final VoidCallback? onManualFallback;

  const RateLimitCooldownBanner({
    super.key,
    required this.message,
    this.retryAfter,
    this.showUpgradeCta = false,
    this.onUpgradeTap,
    this.onManualFallback,
  });

  @override
  State<RateLimitCooldownBanner> createState() =>
      _RateLimitCooldownBannerState();
}

class _RateLimitCooldownBannerState extends State<RateLimitCooldownBanner> {
  Timer? _timer;
  late int _secondsRemaining;

  @override
  void initState() {
    super.initState();
    _initCountdown();
  }

  @override
  void didUpdateWidget(covariant RateLimitCooldownBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.retryAfter != widget.retryAfter ||
        oldWidget.message != widget.message) {
      _timer?.cancel();
      _initCountdown();
    }
  }

  void _initCountdown() {
    final secs = widget.retryAfter?.inSeconds ?? 0;
    _secondsRemaining = secs > 0 && secs <= 3600 ? secs : 0;
    if (_secondsRemaining > 0) {
      _timer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        if (_secondsRemaining <= 1) {
          setState(() => _secondsRemaining = 0);
          t.cancel();
        } else {
          setState(() => _secondsRemaining -= 1);
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Icons.hourglass_bottom_rounded,
                      size: 18,
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.message,
                      style: TextStyle(
                        color: theme.colorScheme.onSecondaryContainer,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              if (_secondsRemaining > 0) ...[
                const SizedBox(height: 6),
                Text(
                  'Cooldown active: retry in ${_secondsRemaining}s',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
              if (widget.showUpgradeCta || widget.onManualFallback != null) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (widget.showUpgradeCta && widget.onUpgradeTap != null)
                      FilledButton.tonal(
                        onPressed: widget.onUpgradeTap,
                        child: const Text('Upgrade to Pro'),
                      ),
                    if (widget.onManualFallback != null)
                      TextButton(
                        onPressed: widget.onManualFallback,
                        child: const Text('Enter Manually'),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
