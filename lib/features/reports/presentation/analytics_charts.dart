import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/remote/reports_api.dart';

class SalesTrendChartCard extends StatefulWidget {
  const SalesTrendChartCard({
    required this.dailySeries,
    required this.hourlySeries,
    super.key,
  });

  final List<DailyTrendPointDto> dailySeries;
  final List<HourlyActivityPointDto> hourlySeries;

  @override
  State<SalesTrendChartCard> createState() => _SalesTrendChartCardState();
}

class _SalesTrendChartCardState extends State<SalesTrendChartCard> {
  int? _selectedIndex;

  bool get _isHourlyMode => widget.dailySeries.length <= 1;

  @override
  void didUpdateWidget(covariant SalesTrendChartCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dailySeries != widget.dailySeries ||
        oldWidget.hourlySeries != widget.hourlySeries) {
      _selectedIndex = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isHourlyMode) {
      if (widget.hourlySeries.isEmpty) return const SizedBox.shrink();
      return _buildHourlyCard();
    }
    if (widget.dailySeries.isEmpty) return const SizedBox.shrink();
    return _buildDailyCard();
  }

  Widget _buildHourlyCard() {
    final items = widget.hourlySeries;
    var maxRev = Decimal.zero;
    var peakIdx = 0;
    for (var i = 0; i < items.length; i++) {
      if (items[i].revenue > maxRev) {
        maxRev = items[i].revenue;
        peakIdx = i;
      }
    }
    if (maxRev <= Decimal.zero) return const SizedBox.shrink();

    final activeIdx =
        (_selectedIndex != null && _selectedIndex! < items.length)
            ? _selectedIndex!
            : peakIdx;
    final selected = items[activeIdx];
    final maxDouble = maxRev.toDouble();

    return AppSectionCard(
      title: 'Soatlik faollik',
      trailing: StatusPill(
        label: '${selected.hour.toString().padLeft(2, '0')}:00 • ${selected.salesCount} ta chek',
        tone: activeIdx == peakIdx ? StatusTone.success : StatusTone.neutral,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Tanlangan soat: ${DecimalUtils.formatUzs(selected.revenue)}',
            style: AppTypography.tabular(
              const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.inkSecondary,
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 128,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, idx) {
                final pt = items[idx];
                final ratio =
                    maxDouble > 0 ? (pt.revenue.toDouble() / maxDouble) : 0.0;
                final barHeight =
                    pt.revenue > Decimal.zero
                        ? (8 + ratio * 84).clamp(8.0, 92.0)
                        : 4.0;
                final isSelected = idx == activeIdx;
                final isPeak = idx == peakIdx;

                return GestureDetector(
                  onTap: () => setState(() => _selectedIndex = idx),
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox(
                    width: 28,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        AnimatedContainer(
                          duration: AppMotion.fast,
                          width: 16,
                          height: barHeight,
                          decoration: BoxDecoration(
                            color:
                                isSelected
                                    ? AppColors.emerald
                                    : (isPeak
                                        ? AppColors.emerald.withValues(alpha: 0.7)
                                        : AppColors.brandSlate.withValues(
                                          alpha: 0.25,
                                        )),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          pt.hour.toString().padLeft(2, '0'),
                          style: AppTypography.tabular(
                            TextStyle(
                              fontSize: 10.5,
                              fontWeight:
                                  isSelected ? FontWeight.w800 : FontWeight.w500,
                              color:
                                  isSelected
                                      ? AppColors.inkPrimary
                                      : AppColors.inkMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDailyCard() {
    final items = widget.dailySeries;
    var maxRev = Decimal.zero;
    var peakIdx = 0;
    for (var i = 0; i < items.length; i++) {
      if (items[i].revenue > maxRev) {
        maxRev = items[i].revenue;
        peakIdx = i;
      }
    }
    if (maxRev <= Decimal.zero) return const SizedBox.shrink();

    final activeIdx =
        (_selectedIndex != null && _selectedIndex! < items.length)
            ? _selectedIndex!
            : peakIdx;
    final selected = items[activeIdx];
    final maxDouble = maxRev.toDouble();

    return AppSectionCard(
      title: 'Kunlik tushum va foyda',
      trailing: StatusPill(
        label: '${selected.label} • ${selected.salesCount} ta',
        tone: StatusTone.neutral,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Tushum: ${DecimalUtils.formatUzs(selected.revenue)} • Foyda: ${selected.profit >= Decimal.zero ? '+${DecimalUtils.formatUzs(selected.profit)}' : DecimalUtils.formatUzs(selected.profit)}',
            style: AppTypography.tabular(
              const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.inkSecondary,
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 132,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final pt = items[idx];
                final revRatio =
                    maxDouble > 0 ? (pt.revenue.toDouble() / maxDouble) : 0.0;
                final profRatio =
                    maxDouble > 0 && pt.profit > Decimal.zero
                        ? (pt.profit.toDouble() / maxDouble)
                        : 0.0;
                final revH =
                    pt.revenue > Decimal.zero
                        ? (8 + revRatio * 84).clamp(8.0, 92.0)
                        : 4.0;
                final profH =
                    pt.profit > Decimal.zero
                        ? (4 + profRatio * 84).clamp(4.0, revH)
                        : 0.0;
                final isSelected = idx == activeIdx;

                return GestureDetector(
                  onTap: () => setState(() => _selectedIndex = idx),
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox(
                    width: 36,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Stack(
                          alignment: Alignment.bottomCenter,
                          children: [
                            AnimatedContainer(
                              duration: AppMotion.fast,
                              width: 18,
                              height: revH,
                              decoration: BoxDecoration(
                                color:
                                    isSelected
                                        ? AppColors.brandSlate
                                        : AppColors.brandSlate.withValues(
                                          alpha: 0.25,
                                        ),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            if (profH > 0)
                              AnimatedContainer(
                                duration: AppMotion.fast,
                                width: 18,
                                height: profH,
                                decoration: BoxDecoration(
                                  color: AppColors.emerald.withValues(
                                    alpha: isSelected ? 0.95 : 0.75,
                                  ),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          pt.label,
                          style: AppTypography.tabular(
                            TextStyle(
                              fontSize: 10,
                              fontWeight:
                                  isSelected ? FontWeight.w800 : FontWeight.w500,
                              color:
                                  isSelected
                                      ? AppColors.inkPrimary
                                      : AppColors.inkMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class CategoryBreakdownCard extends StatelessWidget {
  const CategoryBreakdownCard({required this.categories, super.key});

  final List<CategoryPerformanceDto> categories;

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty) return const SizedBox.shrink();

    return AppSectionCard(
      title: 'Toifalar bo\'yicha savdo',
      child: Column(
        children: categories.map((cat) {
          final shareRatio = (cat.sharePct.toDouble() / 100.0).clamp(0.0, 1.0);
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        cat.categoryName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                          color: AppColors.inkPrimary,
                        ),
                      ),
                    ),
                    Text(
                      '${DecimalUtils.formatUzs(cat.revenue)} (${cat.sharePct}%)',
                      style: AppTypography.tabular(
                        const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  child: LinearProgressIndicator(
                    value: shareRatio,
                    minHeight: 6,
                    backgroundColor: AppColors.surfaceSubtle,
                    color: AppColors.emerald,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Foyda: ${cat.profit >= Decimal.zero ? '+${DecimalUtils.formatUzs(cat.profit)}' : DecimalUtils.formatUzs(cat.profit)} • ${cat.marginPct}% marja',
                  style: AppTypography.tabular(
                    const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.inkMuted,
                    ),
                  ),
                ),
              ],
            ),
          );
        }).toList(growable: false),
      ),
    );
  }
}
