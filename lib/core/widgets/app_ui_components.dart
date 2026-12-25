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
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown:
          widget.enabled ? (_) => setState(() => _pressed = true) : null,
      onPointerUp:
          widget.enabled ? (_) => setState(() => _pressed = false) : null,
      onPointerCancel:
          widget.enabled ? (_) => setState(() => _pressed = false) : null,
      child: AnimatedScale(
        scale: (reduceMotion || !_pressed) ? 1.0 : 0.97,
        duration: reduceMotion ? Duration.zero : AppMotion.fast,
        curve: AppMotion.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Soft architectural card with ambient lift and whisper hairline border.
class AppSurfaceCard extends StatelessWidget {
  const AppSurfaceCard({
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.backgroundColor = AppColors.surface,
    this.borderColor = AppColors.borderHairline,
    this.borderRadius = AppRadius.lg,
    this.elevated = true,
    this.onTap,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color backgroundColor;
  final Color borderColor;
  final double borderRadius;
  final bool elevated;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final borderRadiusObj = BorderRadius.circular(borderRadius);
    final content = Padding(padding: padding, child: child);
    final useShadow = elevated && backgroundColor == AppColors.surface;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadiusObj,
        boxShadow: useShadow ? AppShadows.card : null,
      ),
      child: Material(
        color: backgroundColor,
        shape: RoundedRectangleBorder(
          borderRadius: borderRadiusObj,
          side: BorderSide(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child:
            onTap == null
                ? content
                : InkWell(
                  borderRadius: borderRadiusObj,
                  onTap: onTap,
                  child: content,
                ),
      ),
    );
  }
}

/// Grouped inset ledger section (`Fold` / `Five Cents` pattern):
/// optional crisp heading above ONE rounded white surface with `0.5px` hairline dividers.
class AppGroupedSection extends StatelessWidget {
  const AppGroupedSection({
    required this.children,
    this.title,
    this.trailing,
    this.dividerIndent = 16,
    this.dividerEndIndent = 16,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  final String? title;
  final Widget? trailing;
  final List<Widget> children;
  final double dividerIndent;
  final double dividerEndIndent;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();

    final divided = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        divided.add(
          Divider(
            height: 0.5,
            thickness: 0.5,
            indent: dividerIndent,
            endIndent: dividerEndIndent,
            color: AppColors.border,
          ),
        );
      }
      divided.add(children[i]);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null || trailing != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Row(
              children: [
                if (title != null)
                  Expanded(
                    child: Text(
                      title!,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontFamily: AppTypography.headingFamily,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.inkSecondary,
                        letterSpacing: -0.1,
                      ),
                    ),
                  ),
                ?trailing,
              ],
            ),
          ),
        ],
        AppSurfaceCard(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: divided,
          ),
        ),
      ],
    );
  }
}

/// Smooth warm pill-track segmented control (`Revolut` / `Five Cents` pattern).
class AppPillTrack<T> extends StatelessWidget {
  const AppPillTrack({
    required this.values,
    required this.selected,
    required this.labelBuilder,
    required this.onChanged,
    this.scrollable = false,
    this.darkActive = false,
    this.padding = const EdgeInsets.all(3),
    super.key,
  });

  final List<T> values;
  final T selected;
  final String Function(T value) labelBuilder;
  final ValueChanged<T> onChanged;
  final bool scrollable;
  final bool darkActive;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    Widget buildItem(T value) {
      final isSelected = value == selected;
      final activeBg = darkActive ? AppColors.inkPrimary : AppColors.surface;
      final activeFg = darkActive ? Colors.white : AppColors.inkPrimary;

      return GestureDetector(
        onTap: () {
          if (!isSelected) onChanged(value);
        },
        behavior: HitTestBehavior.opaque,
        child: Semantics(
          button: true,
          selected: isSelected,
          label: labelBuilder(value),
          child: AnimatedContainer(
            duration: reduceMotion ? Duration.zero : AppMotion.fast,
            curve: AppMotion.easeOut,
            padding: EdgeInsets.symmetric(
              horizontal: scrollable ? 12 : 4,
              vertical: 8,
            ),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isSelected ? activeBg : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.pill),
              boxShadow: isSelected && !darkActive ? AppShadows.subtlePill : null,
            ),
            child: Text(
              labelBuilder(value),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTypography.headingFamily,
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? activeFg : AppColors.inkSecondary,
                letterSpacing: -0.1,
              ),
            ),
          ),
        ),
      );
    }

    final track = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: scrollable
          ? SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: values.map(buildItem).toList(growable: false),
              ),
            )
          : Row(
              children: values
                  .map((v) => Expanded(child: buildItem(v)))
                  .toList(growable: false),
            ),
    );

    return track;
  }
}

/// Presents a floating 4-corner-rounded bottom sheet (`Family` pattern).
Future<T?> showAppFloatingSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useRootNavigator = true,
  bool enableDrag = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    elevation: 0,
    showDragHandle: false,
    isScrollControlled: isScrollControlled,
    useSafeArea: true,
    useRootNavigator: useRootNavigator,
    enableDrag: enableDrag,
    builder: builder,
  );
}

/// Floating inset sheet frame with 28px corners, top drag pill, title, and circular close button.
class AppFloatingSheetFrame extends StatelessWidget {
  const AppFloatingSheetFrame({
    required this.child,
    this.title,
    this.subtitle,
    this.trailing,
    this.showCloseButton = true,
    this.padding = const EdgeInsets.fromLTRB(20, 8, 20, 20),
    this.maxHeightFactor = 0.90,
    super.key,
  });

  final Widget child;
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final bool showCloseButton;
  final EdgeInsetsGeometry padding;
  final double maxHeightFactor;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight =
        (MediaQuery.sizeOf(context).height - bottomInset) * maxHeightFactor;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 8, 12, 12 + bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight.clamp(220.0, 960.0)),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.sheet),
              boxShadow: AppShadows.floatingSheet,
            ),
            child: Material(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.sheet),
              clipBehavior: Clip.antiAlias,
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    margin: const EdgeInsets.only(top: 10, bottom: 4),
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.borderStrong,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                  ),
                ),
                if (title != null || showCloseButton)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 6, 12, 4),
                    child: Row(
                      children: [
                        if (title != null)
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(
                                        fontFamily: AppTypography.headingFamily,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: -0.35,
                                      ),
                                ),
                                if (subtitle != null) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    subtitle!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.tabular(
                                      const TextStyle(
                                        fontSize: 13,
                                        color: AppColors.inkSecondary,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          )
                        else
                          const Spacer(),
                        ?trailing,
                        if (showCloseButton)
                          IconButton(
                            tooltip: 'Yopish',
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: Container(
                              width: 32,
                              height: 32,
                              decoration: const BoxDecoration(
                                color: AppColors.surfaceSubtle,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: AppColors.inkSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: padding,
                    child: child,
                  ),
                ),
              ],
            ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Borderless tonal action row inside floating sheets (`Family` pattern).
class AppTonalActionRow extends StatelessWidget {
  const AppTonalActionRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.destructive = false,
    this.trailing,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool destructive;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final bg = destructive ? AppColors.crimsonBg : AppColors.surfaceSubtle;
    final fg = destructive ? AppColors.crimsonInk : AppColors.inkPrimary;
    final iconColor = destructive ? AppColors.crimson : AppColors.inkPrimary;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(icon, size: 20, color: iconColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontFamily: AppTypography.headingFamily,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: fg,
                          letterSpacing: -0.1,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 1),
                        Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: 12,
                            color: destructive
                                ? AppColors.crimsonInk.withValues(alpha: 0.8)
                                : AppColors.inkSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                trailing ??
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: destructive
                          ? AppColors.crimson.withValues(alpha: 0.7)
                          : AppColors.inkMuted,
                    ),
              ],
            ),
          ),
        ),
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
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: border, width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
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
                  fontWeight: FontWeight.w500,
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

/// Unified sub-page header bar with soft circular back button, title, and trailing action.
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
        color: AppColors.canvas,
        border: Border(bottom: BorderSide(color: AppColors.border, width: 0.5)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Orqaga',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: onBack,
            icon: const DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.surface,
                shape: BoxShape.circle,
                boxShadow: AppShadows.subtlePill,
              ),
              child: SizedBox(
                width: 36,
                height: 36,
                child: Icon(
                  Icons.arrow_back_rounded,
                  size: 19,
                  color: AppColors.inkPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontFamily: AppTypography.headingFamily,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: AppColors.inkPrimary,
                    letterSpacing: -0.3,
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
                    fontFamily: AppTypography.headingFamily,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.inkPrimary,
                    letterSpacing: -0.25,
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
              decoration: const BoxDecoration(
                color: AppColors.surface,
                shape: BoxShape.circle,
                boxShadow: AppShadows.card,
              ),
              child: Icon(icon, size: 28, color: AppColors.inkMuted),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontFamily: AppTypography.headingFamily,
                fontWeight: FontWeight.w600,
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
      elevated: false,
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
    this.trailing,
    super.key,
  });

  final String message;
  final AppAlertTone tone;
  final IconData? icon;
  final Widget? trailing;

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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: border, width: 0.5),
      ),
      child: Row(
        children: [
          Icon(icon ?? defaultIcon, size: 17, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: AppTypography.tabular(
                TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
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
        color: AppColors.surfaceMuted,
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
            colors: [Color(0xFF232320), AppColors.inkPrimary],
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
    canvas.drawPath(leftPath, Paint()..color = const Color(0xFFE7E5DE));

    final rightPath =
        Path()
          ..moveTo(75 * s, 42 * s)
          ..lineTo(55.5 * s, 53.2 * s)
          ..lineTo(55.5 * s, 77 * s)
          ..lineTo(75 * s, 65.8 * s)
          ..close();
    canvas.drawPath(rightPath, Paint()..color = const Color(0xFFD3D0C6));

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
      Paint()..color = AppColors.emeraldBright,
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
