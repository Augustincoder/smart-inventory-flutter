import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_strings_uz.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/decimal_utils.dart';
import '../../../../core/widgets/app_ui_components.dart';
import '../../../../data/remote/reports_api.dart';

/// Executive dark KPI card showing Net Profit / Gross Profit, revenue, cost,
/// and sales count for the selected reporting period.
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
              Text(
                primaryLabel,
                style: const TextStyle(
                  color: Color(0xFF94A3B8),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (showTopDelta) ...[
                StatusPill(
                  label:
                      'Foyda ${profDelta >= Decimal.zero ? '↑ +' : '↓ '}$profDelta%',
                  tone: profDelta >= Decimal.zero
                      ? StatusTone.success
                      : StatusTone.danger,
                ),
                const SizedBox(width: 6),
              ],
              if (marginLabel != null)
                StatusPill(
                  label: marginLabel!,
                  tone: report.grossProfit >= Decimal.zero
                      ? StatusTone.success
                      : StatusTone.danger,
                ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              DecimalUtils.formatUzs(primaryValue),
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
          const SizedBox(height: AppSpacing.md),
          Container(height: 1, color: const Color(0xFF334155)),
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
          if ((hasTrueNet && trueNet != report.grossProfit) ||
              report.averageBasket > Decimal.zero ||
              report.returnsTotal > Decimal.zero ||
              report.writeOffsCost > Decimal.zero ||
              report.totalExpenses > Decimal.zero) ...[
            const SizedBox(height: 10),
            Text(
              [
                if (hasTrueNet && trueNet != report.grossProfit)
                  '${AppStringsUz.grossProfitLabel}: ${DecimalUtils.formatUzs(report.grossProfit)}'
                      '${profDelta != null && hasOperatingDeductions ? ' (${profDelta >= Decimal.zero ? '+' : ''}$profDelta%)' : ''}',
                if (report.averageBasket > Decimal.zero)
                  "O'rtacha chek: ${DecimalUtils.formatUzs(report.averageBasket)}",
                if (report.returnsTotal > Decimal.zero)
                  'Qaytarishlar: ${DecimalUtils.formatUzs(report.returnsTotal)}',
                if (report.writeOffsCost > Decimal.zero)
                  'Hisobdan chiqarish: -${DecimalUtils.formatUzs(report.writeOffsCost)}',
                if (report.totalExpenses > Decimal.zero)
                  'Xarajatlar: -${DecimalUtils.formatUzs(report.totalExpenses)}',
              ].join(' • '),
              style: AppTypography.tabular(
                const TextStyle(
                  color: Color(0xFFCBD5E1),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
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
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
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

/// Compact quick-action navigation tile for the Owner Dashboard.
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
    return AppSurfaceCard(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      borderRadius: AppRadius.md,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 20, color: AppColors.brandSlate),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 12,
              color: AppColors.inkPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
