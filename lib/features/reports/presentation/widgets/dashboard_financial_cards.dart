import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_strings_uz.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/decimal_utils.dart';
import '../../../../data/remote/reports_api.dart';

/// Warm obsidian executive KPI card (`#141413` with subtle warm sheen)
/// showing Net/Gross profit, margin pill, revenue, cost, and receipt count.
class DashboardExecutiveCard extends StatelessWidget {
  const DashboardExecutiveCard({
    required this.report,
    this.marginLabel,
    super.key,
  });

  final SummaryReportResponseDto report;
  final String? marginLabel;

  @override
  Widget build(BuildContext context) {
    final profDelta = report.profitChangePct;
    final revDelta = report.revenueChangePct;
    final trueNet = report.trueNetProfit;
    final hasTrueNet = trueNet != null;
    final hasOperatingDeductions =
        report.totalExpenses > Decimal.zero ||
        report.writeOffsCost > Decimal.zero;
    final primaryLabel = hasTrueNet
        ? AppStringsUz.netProfitLabel
        : AppStringsUz.grossProfitLabel;
    final primaryValue = hasTrueNet ? trueNet : report.grossProfit;
    final showTopDelta = profDelta != null && !hasOperatingDeductions;
    final isPositiveProfit = report.grossProfit >= Decimal.zero;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF201F1C), AppColors.inkPrimary],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x22141413),
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                primaryLabel,
                style: const TextStyle(
                  fontFamily: AppTypography.bodyFamily,
                  color: AppColors.inkOnDarkMuted,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (showTopDelta)
                    _DarkMetricPill(
                      label:
                          'Foyda ${profDelta >= Decimal.zero ? '↑ +' : '↓ '}$profDelta% oldingi davrga',
                      positive: profDelta >= Decimal.zero,
                    ),
                  if (marginLabel != null)
                    _DarkMetricPill(
                      label: marginLabel!,
                      positive: isPositiveProfit,
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              DecimalUtils.formatUzs(primaryValue),
              style: AppTypography.displayFigure(
                32,
                color: Colors.white,
                weight: FontWeight.w700,
              ),
            ),
          ),
          if (!hasTrueNet) ...[
            const SizedBox(height: 4),
            const Text(
              "Sof foyda ma'lumoti serverdan kelmadi",
              style: TextStyle(
                color: Color(0xFFFCD34D),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Container(height: 0.5, color: const Color(0x26FFFFFF)),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _DarkStatColumn(
                  label: revDelta != null
                      ? '${AppStringsUz.totalRevenueLabel} (${revDelta >= Decimal.zero ? '+' : ''}$revDelta%)'
                      : AppStringsUz.totalRevenueLabel,
                  value: DecimalUtils.formatUzs(report.totalRevenue),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _DarkStatColumn(
                  label: AppStringsUz.totalCostLabel,
                  value: DecimalUtils.formatUzs(report.totalCost),
                ),
              ),
              const SizedBox(width: 8),
              _DarkStatColumn(
                label: AppStringsUz.salesCountLabel,
                value: '${report.salesCount} ta',
                alignEnd: true,
              ),
            ],
          ),
          if ((hasTrueNet && trueNet != report.grossProfit) ||
              report.averageBasket > Decimal.zero ||
              report.returnsTotal > Decimal.zero ||
              report.writeOffsCost > Decimal.zero ||
              report.totalExpenses > Decimal.zero) ...[
            const SizedBox(height: 12),
            Text(
              [
                if (hasTrueNet && trueNet != report.grossProfit)
                  '${AppStringsUz.grossProfitLabel}: ${DecimalUtils.formatUzs(report.grossProfit)}'
                      '${profDelta != null && hasOperatingDeductions ? ' (${profDelta >= Decimal.zero ? '+' : ''}$profDelta%)' : ''}',
                if (report.averageBasket > Decimal.zero)
                  "O'rtacha chek: ${DecimalUtils.formatUzs(DecimalUtils.roundHalfUp(report.averageBasket, 0))}",
                if (report.returnsTotal > Decimal.zero)
                  'Qaytarishlar: ${DecimalUtils.formatUzs(report.returnsTotal)}',
                if (report.writeOffsCost > Decimal.zero)
                  'Hisobdan chiqarish: -${DecimalUtils.formatUzs(report.writeOffsCost)}',
                if (report.totalExpenses > Decimal.zero)
                  'Xarajatlar: -${DecimalUtils.formatUzs(report.totalExpenses)}',
              ].join(' • '),
              style: AppTypography.tabular(
                const TextStyle(
                  color: AppColors.inkOnDarkSubtle,
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DarkMetricPill extends StatelessWidget {
  const _DarkMetricPill({
    required this.label,
    required this.positive,
  });

  final String label;
  final bool positive;

  @override
  Widget build(BuildContext context) {
    final bg = positive ? const Color(0x2E168362) : const Color(0x33B42318);
    final fg = positive ? const Color(0xFF7CE8C1) : const Color(0xFFFCA5A5);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.tabular(
          TextStyle(
            color: fg,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            height: 1.1,
          ),
        ),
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
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.tabular(
            const TextStyle(color: AppColors.inkOnDarkMuted, fontSize: 11.5),
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
          child: Text(
            value,
            style: AppTypography.tabular(
              const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Compact quick-action button used inside the unified Owner Dashboard action card.
class DashboardQuickActionTile extends StatelessWidget {
  const DashboardQuickActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 19, color: AppColors.inkPrimary),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: AppTypography.headingFamily,
                fontWeight: FontWeight.w500,
                fontSize: 12,
                color: AppColors.inkPrimary,
                letterSpacing: -0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
