import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/remote/reports_api.dart';
import '../../pos/domain/pos_models.dart';

enum _DashboardPeriod {
  today('Bugun'),
  yesterday('Kecha'),
  days7('7 kun'),
  days30('30 kun'),
  custom('Ixtiyoriy');

  const _DashboardPeriod(this.label);

  final String label;
}

class OwnerDashboardScreen extends ConsumerStatefulWidget {
  const OwnerDashboardScreen({super.key});

  @override
  ConsumerState<OwnerDashboardScreen> createState() =>
      _OwnerDashboardScreenState();
}

class _OwnerDashboardScreenState extends ConsumerState<OwnerDashboardScreen> {
  _DashboardPeriod _period = _DashboardPeriod.today;
  DateTimeRange? _customRange;
  SummaryReportResponseDto? _report;
  bool _loading = true;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  (DateTime, DateTime) _resolveRange() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return switch (_period) {
      _DashboardPeriod.today => (today, today),
      _DashboardPeriod.yesterday => (
        today.subtract(const Duration(days: 1)),
        today.subtract(const Duration(days: 1)),
      ),
      _DashboardPeriod.days7 => (
        today.subtract(const Duration(days: 6)),
        today,
      ),
      _DashboardPeriod.days30 => (
        today.subtract(const Duration(days: 29)),
        today,
      ),
      _DashboardPeriod.custom => (
        _customRange?.start ?? today,
        _customRange?.end ?? today,
      ),
    };
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _errorText = null;
    });

    final (from, to) = _resolveRange();
    try {
      final resp = await ref
          .read(reportsApiProvider)
          .getSummary(dateFrom: from, dateTo: to);
      if (mounted) {
        setState(() {
          _report = resp;
          _loading = false;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _errorText = e.message;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorText = AppStringsUz.unknownError;
          _loading = false;
        });
      }
    }
  }

  Future<void> _selectPeriod(_DashboardPeriod period) async {
    if (period == _DashboardPeriod.custom) {
      final now = DateTime.now();
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(now.year - 2),
        lastDate: now,
        initialDateRange: _customRange,
      );
      if (picked == null || !mounted) return;
      _customRange = picked;
    }
    setState(() => _period = period);
    await _load();
  }

  String _paymentLabel(String key) {
    for (final p in PaymentType.values) {
      if (p.value == key) return p.labelUz;
    }
    return key;
  }

  String? _marginPercentLabel(SummaryReportResponseDto report) {
    if (report.totalRevenue <= Decimal.zero) return null;
    final pct = DecimalUtils.divideAndRound(
      report.grossProfit * Decimal.fromInt(100),
      report.totalRevenue,
      1,
    );
    return '$pct% marja';
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _DashboardPeriod.values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final p = _DashboardPeriod.values[index];
                final selected = _period == p;
                final label =
                    p == _DashboardPeriod.custom && _customRange != null
                        ? '${DateFormat('dd.MM').format(_customRange!.start)} – ${DateFormat('dd.MM').format(_customRange!.end)}'
                        : p.label;
                return ChoiceChip(
                  label: Text(label),
                  selected: selected,
                  showCheckmark: false,
                  selectedColor: AppColors.brandSlate,
                  backgroundColor: AppColors.surface,
                  side: BorderSide(
                    color: selected ? AppColors.brandSlate : AppColors.border,
                  ),
                  labelStyle: TextStyle(
                    color: selected ? Colors.white : AppColors.inkSecondary,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                  onSelected: (_) => unawaited(_selectPeriod(p)),
                );
              },
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (_loading && _report == null) ...[
            const AppSkeletonBox(height: 156, radius: AppRadius.lg),
            const SizedBox(height: AppSpacing.md),
            const Row(
              children: [
                Expanded(child: AppSkeletonBox(height: 46)),
                SizedBox(width: 8),
                Expanded(child: AppSkeletonBox(height: 46)),
                SizedBox(width: 8),
                Expanded(child: AppSkeletonBox(height: 46)),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            const AppSkeletonBox(height: 140, radius: AppRadius.lg),
          ] else if (_errorText != null && _report == null)
            AppErrorState(message: _errorText!, onRetry: _load)
          else if (_report != null) ...[
            if (_loading) ...[
              const ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(4)),
                child: LinearProgressIndicator(
                  minHeight: 2,
                  color: AppColors.emerald,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            if (_errorText != null) ...[
              AppAlertBanner(
                message: _errorText!,
                tone: AppAlertTone.danger,
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            _ExecutiveFinancialCard(
              report: _report!,
              marginLabel: _marginPercentLabel(_report!),
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: _QuickActionTile(
                    icon: Icons.add_box_outlined,
                    label: 'Kirim',
                    onTap: () => context.go('/owner/inventory/receipt'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _QuickActionTile(
                    icon: Icons.fact_check_outlined,
                    label: 'Reviziya',
                    onTap: () => context.go('/owner/inventory/stocktaking'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _QuickActionTile(
                    icon: Icons.receipt_long_rounded,
                    label: 'Cheklar',
                    onTap: () => context.go('/sales'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _QuickActionTile(
                    icon: Icons.people_outline_rounded,
                    label: 'Xodimlar',
                    onTap: () => context.go('/owner/users'),
                  ),
                ),
              ],
            ),
            if (_report!.paymentBreakdown.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              AppSectionCard(
                title: AppStringsUz.paymentTypeLabel,
                child: Column(
                  children: _report!.paymentBreakdown.entries
                      .map(
                        (e) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _paymentLabel(e.key),
                                style: const TextStyle(
                                  color: AppColors.inkSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              Text(
                                DecimalUtils.formatUzs(e.value),
                                style: AppTypography.tabular(
                                  const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.inkPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(growable: false),
                ),
              ),
            ],
            if (_report!.negativeStockProducts.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              AppSurfaceCard(
                backgroundColor: AppColors.crimsonBg,
                borderColor: AppColors.crimsonBorder,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          size: 18,
                          color: AppColors.crimson,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            AppStringsUz.negativeStockTitle,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.crimsonInk,
                                ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ..._report!.negativeStockProducts.map(
                      (item) => InkWell(
                        onTap:
                            () => context.go(
                              '/owner/inventory/stocktaking?productId=${item.productId}',
                            ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.inkPrimary,
                                  ),
                                ),
                              ),
                              StatusPill(
                                label: DecimalUtils.formatQty(
                                  item.currentStock,
                                  unitType: item.unitType,
                                ),
                                tone: StatusTone.danger,
                              ),
                              const SizedBox(width: 6),
                              const Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: AppColors.crimsonInk,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_report!.top10Products.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              AppSectionCard(
                title: AppStringsUz.top10ProductsTitle,
                child: Column(
                  children: List.generate(_report!.top10Products.length, (i) {
                    final item = _report!.top10Products[i];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: AppColors.surfaceSubtle,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Text(
                              '${i + 1}',
                              style: AppTypography.tabular(
                                const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.inkSecondary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.inkPrimary,
                                  ),
                                ),
                                Text(
                                  '${DecimalUtils.formatQty(item.totalQtySold, unitType: item.unitType)} • '
                                  '${DecimalUtils.formatUzs(item.totalRevenue)}',
                                  style: AppTypography.tabular(
                                    const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.inkMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '+${DecimalUtils.formatUzs(item.grossProfit)}',
                            style: AppTypography.tabular(
                              const TextStyle(
                                color: AppColors.emeraldInk,
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ExecutiveFinancialCard extends StatelessWidget {
  const _ExecutiveFinancialCard({
    required this.report,
    this.marginLabel,
  });

  final SummaryReportResponseDto report;
  final String? marginLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.inkPrimary,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                AppStringsUz.grossProfitLabel,
                style: TextStyle(
                  color: Color(0xFF94A3B8),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (marginLabel != null)
                StatusPill(
                  label: marginLabel!,
                  tone: StatusTone.success,
                ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              DecimalUtils.formatUzs(report.grossProfit),
              style: AppTypography.tabular(
                const TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Container(height: 1, color: const Color(0xFF334155)),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _DarkStatColumn(
                  label: AppStringsUz.totalRevenueLabel,
                  value: DecimalUtils.formatUzs(report.totalRevenue),
                ),
              ),
              Expanded(
                child: _DarkStatColumn(
                  label: AppStringsUz.totalCostLabel,
                  value: DecimalUtils.formatUzs(report.totalCost),
                ),
              ),
              _DarkStatColumn(
                label: AppStringsUz.salesCountLabel,
                value: '${report.salesCount} ta',
                alignEnd: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DarkStatColumn extends StatelessWidget {
  const _DarkStatColumn({
    required this.label,
    required this.value,
    this.alignEnd = false,
  });

  final String label;
  final String value;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment:
          alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFF94A3B8),
            fontSize: 11.5,
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
          child: Text(
            value,
            style: AppTypography.tabular(
              const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppSurfaceCard(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      borderRadius: AppRadius.md,
      onTap: onTap,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 18, color: AppColors.brandSlate),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: AppColors.inkPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
