import 'package:material_ui/material_ui.dart';

import '../constants/app_strings_uz.dart';
import '../theme/app_tokens.dart';

enum StatusTone { neutral, success, warning, danger, brand }

enum AppAlertTone { info, success, warning, danger }

/// Subtle press-scale feedback for primary CTAs (`emil-design-eng` tactile feel).
class TactilePress extends StatefulWidget {
  const TactilePress({required this.child, this.enabled = true, super.key});

  final Widget child;
  final bool enabled;

  @override
  State<TactilePress> createState() => _TactilePressState();
}

class _TactilePressState extends State<TactilePress> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown:
          widget.enabled ? (_) => setState(() => _pressed = true) : null,
      onPointerUp:
          widget.enabled ? (_) => setState(() => _pressed = false) : null,
      onPointerCancel:
          widget.enabled ? (_) => setState(() => _pressed = false) : null,
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: AppMotion.fast,
        curve: AppMotion.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Crisp flat card with 1px hairline border and optional tap feedback.
class AppSurfaceCard extends StatelessWidget {
  const AppSurfaceCard({
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.backgroundColor = AppColors.surface,
    this.borderColor = AppColors.border,
    this.borderRadius = AppRadius.lg,
    this.onTap,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color backgroundColor;
  final Color borderColor;
  final double borderRadius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final borderRadiusObj = BorderRadius.circular(borderRadius);
    final content = Padding(padding: padding, child: child);

    return Material(
      color: backgroundColor,
      shape: RoundedRectangleBorder(
        borderRadius: borderRadiusObj,
        side: BorderSide(color: borderColor),
      ),
      child:
          onTap == null
              ? content
              : InkWell(
                borderRadius: borderRadiusObj,
                onTap: onTap,
                child: content,
              ),
    );
  }
}

/// Compact semantic badge replacing chunky Material [Chip]s.
class StatusPill extends StatelessWidget {
  const StatusPill({
    required this.label,
    this.tone = StatusTone.neutral,
    this.icon,
    super.key,
  });

  final String label;
  final StatusTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (bg, border, fg) = switch (tone) {
      StatusTone.success => (
        AppColors.emeraldBg,
        AppColors.emeraldBorder,
        AppColors.emeraldInk,
      ),
      StatusTone.warning => (
        AppColors.amberBg,
        AppColors.amberBorder,
        AppColors.amberInk,
      ),
      StatusTone.danger => (
        AppColors.crimsonBg,
        AppColors.crimsonBorder,
        AppColors.crimsonInk,
      ),
      StatusTone.brand => (
        AppColors.brandSlate,
        AppColors.brandSlate,
        Colors.white,
      ),
      StatusTone.neutral => (
        AppColors.surfaceSubtle,
        AppColors.border,
        AppColors.inkSecondary,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.tabular(
                TextStyle(
                  color: fg,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  height: 1.1,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Unified sub-page header bar with back button, title, and optional trailing action.
class AppSubPageHeader extends StatelessWidget {
  const AppSubPageHeader({
    required this.title,
    required this.onBack,
    this.subtitle,
    this.trailing,
    super.key,
  });

  final String title;
  final String? subtitle;
  final VoidCallback onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Orqaga',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.inkPrimary,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.inkMuted,
                    ),
                  ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Titled section container for grouped form fields and dashboard blocks.
class AppSectionCard extends StatelessWidget {
  const AppSectionCard({
    required this.title,
    required this.child,
    this.trailing,
    super.key,
  });

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return AppSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.inkPrimary,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          child,
        ],
      ),
    );
  }
}

/// Purposeful empty state with optional primary CTA.
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    required this.icon,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.border),
              ),
              child: Icon(icon, size: 28, color: AppColors.inkMuted),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.inkPrimary,
              ),
              textAlign: TextAlign.center,
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.inkSecondary,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: AppSpacing.lg),
              FilledButton(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Clear inline error card naming problem and recovery button.
class AppErrorState extends StatelessWidget {
  const AppErrorState({
    required this.message,
    required this.onRetry,
    super.key,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return AppSurfaceCard(
      backgroundColor: AppColors.crimsonBg,
      borderColor: AppColors.crimsonBorder,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: AppColors.crimson,
            size: 28,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.crimsonInk,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text(AppStringsUz.retryEvent),
          ),
        ],
      ),
    );
  }
}

/// Non-blocking inline alert banner.
class AppAlertBanner extends StatelessWidget {
  const AppAlertBanner({
    required this.message,
    this.tone = AppAlertTone.info,
    this.icon,
    super.key,
  });

  final String message;
  final AppAlertTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (bg, border, fg, defaultIcon) = switch (tone) {
      AppAlertTone.success => (
        AppColors.emeraldBg,
        AppColors.emeraldBorder,
        AppColors.emeraldInk,
        Icons.check_circle_outline_rounded,
      ),
      AppAlertTone.warning => (
        AppColors.amberBg,
        AppColors.amberBorder,
        AppColors.amberInk,
        Icons.warning_amber_rounded,
      ),
      AppAlertTone.danger => (
        AppColors.crimsonBg,
        AppColors.crimsonBorder,
        AppColors.crimsonInk,
        Icons.error_outline_rounded,
      ),
      AppAlertTone.info => (
        AppColors.infoBg,
        AppColors.infoBorder,
        AppColors.infoInk,
        Icons.info_outline_rounded,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(icon ?? defaultIcon, size: 18, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: fg,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Subtle skeleton placeholder block for loading states.
class AppSkeletonBox extends StatelessWidget {
  const AppSkeletonBox({
    this.width = double.infinity,
    required this.height,
    this.radius = AppRadius.md,
    super.key,
  });

  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppColors.border.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// Custom-painted Smart Ombor emblem matching the Android launcher icon.
class SmartOmborLogo extends StatelessWidget {
  const SmartOmborLogo({this.size = 64, super.key});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _SmartOmborLogoPainter()),
    );
  }
}

class _SmartOmborLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 108.0;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(24 * s),
    );

    final bgPaint =
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.brandSlate, AppColors.inkPrimary],
          ).createShader(rect);
    canvas.drawRRect(rrect, bgPaint);

    Offset p(double x, double y) => Offset(x * s, y * s);

    final topPath =
        Path()
          ..moveTo(54 * s, 27 * s)
          ..lineTo(75 * s, 39 * s)
          ..lineTo(54 * s, 51 * s)
          ..lineTo(33 * s, 39 * s)
          ..close();
    canvas.drawPath(topPath, Paint()..color = Colors.white);

    final leftPath =
        Path()
          ..moveTo(33 * s, 42 * s)
          ..lineTo(52.5 * s, 53.2 * s)
          ..lineTo(52.5 * s, 77 * s)
          ..lineTo(33 * s, 65.8 * s)
          ..close();
    canvas.drawPath(leftPath, Paint()..color = const Color(0xFFE2E8F0));

    final rightPath =
        Path()
          ..moveTo(75 * s, 42 * s)
          ..lineTo(55.5 * s, 53.2 * s)
          ..lineTo(55.5 * s, 77 * s)
          ..lineTo(75 * s, 65.8 * s)
          ..close();
    canvas.drawPath(rightPath, Paint()..color = const Color(0xFFCBD5E1));

    final stripePaint = Paint()..color = AppColors.brandSlate;
    final stripe1 =
        Path()
          ..moveTo(37 * s, 49.5 * s)
          ..lineTo(48.5 * s, 56.1 * s)
          ..lineTo(48.5 * s, 58.6 * s)
          ..lineTo(37 * s, 52 * s)
          ..close();
    canvas.drawPath(stripe1, stripePaint);

    final stripe2 =
        Path()
          ..moveTo(37 * s, 55.5 * s)
          ..lineTo(45.5 * s, 60.4 * s)
          ..lineTo(45.5 * s, 62.9 * s)
          ..lineTo(37 * s, 58 * s)
          ..close();
    canvas.drawPath(stripe2, stripePaint);

    final badgeCenter = p(70, 68);
    canvas.drawCircle(badgeCenter, 13 * s, stripePaint);
    canvas.drawCircle(
      badgeCenter,
      10.5 * s,
      Paint()..color = const Color(0xFF10B981),
    );

    final checkPath =
        Path()
          ..moveTo(65.2 * s, 68.2 * s)
          ..lineTo(68.6 * s, 71.6 * s)
          ..lineTo(75.2 * s, 64.8 * s);
    canvas.drawPath(
      checkPath,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
