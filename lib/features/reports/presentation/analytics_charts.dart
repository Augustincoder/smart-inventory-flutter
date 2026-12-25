import 'dart:math' as math;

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

  void _scrubToPosition(double localX, double totalWidth, int count) {
    if (count <= 0 || totalWidth <= 0) return;
    final ratio = (localX / totalWidth).clamp(0.0, 1.0);
    final idx = (ratio * (count - 1)).round().clamp(0, count - 1);
    if (idx != _selectedIndex) {
      setState(() => _selectedIndex = idx);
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
    final revValues = items.map((e) => e.revenue.toDouble()).toList();
    final avgRev =
        revValues.reduce((a, b) => a + b) / math.max(1, revValues.length);

    return AppSectionCard(
      title: 'Soatlik faollik',
      trailing: StatusPill(
        label:
            '${selected.hour.toString().padLeft(2, '0')}:00 • ${selected.salesCount} ta chek',
        tone: activeIdx == peakIdx ? StatusTone.success : StatusTone.neutral,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _LegendReadoutRow(
            dotColor: AppColors.emerald,
            label: 'Tanlangan soat',
            value: DecimalUtils.formatUzs(selected.revenue),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = math.max(constraints.maxWidth, 240.0);
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _scrubToPosition(
                  d.localPosition.dx,
                  width,
                  items.length,
                ),
                onHorizontalDragUpdate: (d) => _scrubToPosition(
                  d.localPosition.dx,
                  width,
                  items.length,
                ),
                child: SizedBox(
                  height: 128,
                  width: width,
                  child: CustomPaint(
                    painter: _FoldTrendLinePainter(
                      primarySeries: revValues,
                      selectedIndex: activeIdx,
                      baselineValue: avgRev,
                      primaryColor: AppColors.emerald,
                      fillColor: AppColors.emeraldBright.withValues(
                        alpha: 0.12,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          _AlignedChartXAxis(
            count: items.length,
            activeIndex: activeIdx,
            labelBuilder: (idx) => items[idx].hour.toString().padLeft(2, '0'),
            semanticBuilder: (idx) {
              final pt = items[idx];
              final label = pt.hour.toString().padLeft(2, '0');
              return '$label:00, tushum ${DecimalUtils.formatUzs(pt.revenue)}, ${pt.salesCount} ta chek';
            },
            isLossBuilder: (_) => false,
            onTapIndex: (idx) => setState(() => _selectedIndex = idx),
          ),
        ],
      ),
    );
  }

  Widget _buildDailyCard() {
    final items = widget.dailySeries;
    var maxRev = Decimal.zero;
    var maxLoss = Decimal.zero;
    var peakIdx = 0;
    for (var i = 0; i < items.length; i++) {
      if (items[i].revenue > maxRev) {
        maxRev = items[i].revenue;
        peakIdx = i;
      }
      if (items[i].profit < Decimal.zero) {
        final loss = -items[i].profit;
        if (loss > maxLoss) {
          maxLoss = loss;
        }
      }
    }
    if (maxRev <= Decimal.zero && maxLoss <= Decimal.zero) {
      return const SizedBox.shrink();
    }

    final activeIdx =
        (_selectedIndex != null && _selectedIndex! < items.length)
            ? _selectedIndex!
            : peakIdx;
    final selected = items[activeIdx];
    final revValues = items.map((e) => e.revenue.toDouble()).toList();
    final profValues = items.map((e) => e.profit.toDouble()).toList();
    final avgRev =
        revValues.reduce((a, b) => a + b) / math.max(1, revValues.length);
    final isLoss = selected.profit < Decimal.zero;

    return AppSectionCard(
      title: 'Kunlik tushum va foyda',
      trailing: StatusPill(
        label: '${selected.label} • ${selected.salesCount} ta',
        tone: isLoss ? StatusTone.danger : StatusTone.neutral,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              _LegendReadoutRow(
                dotColor: AppColors.inkPrimary,
                label: 'Tushum',
                value: DecimalUtils.formatUzs(selected.revenue),
              ),
              _LegendReadoutRow(
                dotColor: isLoss ? AppColors.crimson : AppColors.emerald,
                label: isLoss ? 'Zarar' : 'Foyda',
                value: selected.profit >= Decimal.zero
                    ? '+${DecimalUtils.formatUzs(selected.profit)}'
                    : DecimalUtils.formatUzs(selected.profit),
                valueColor: isLoss
                    ? AppColors.crimsonInk
                    : AppColors.emeraldInk,
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = math.max(constraints.maxWidth, 240.0);
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _scrubToPosition(
                  d.localPosition.dx,
                  width,
                  items.length,
                ),
                onHorizontalDragUpdate: (d) => _scrubToPosition(
                  d.localPosition.dx,
                  width,
                  items.length,
                ),
                child: SizedBox(
                  height: 148,
                  width: width,
                  child: CustomPaint(
                    painter: _FoldTrendLinePainter(
                      primarySeries: revValues,
                      secondarySeries: profValues,
                      selectedIndex: activeIdx,
                      baselineValue: avgRev,
                      primaryColor: AppColors.inkPrimary,
                      secondaryColor: AppColors.emerald,
                      negativeColor: AppColors.crimson,
                      fillColor: AppColors.inkPrimary.withValues(alpha: 0.06),
                      secondaryFillColor: AppColors.emeraldBright.withValues(
                        alpha: 0.12,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          _AlignedChartXAxis(
            count: items.length,
            activeIndex: activeIdx,
            labelBuilder: (idx) => items[idx].label,
            semanticBuilder: (idx) {
              final pt = items[idx];
              final ptLoss = pt.profit < Decimal.zero;
              return '${pt.label}, tushum ${DecimalUtils.formatUzs(pt.revenue)}, ${ptLoss ? 'zarar' : 'foyda'} ${DecimalUtils.formatUzs(pt.profit)}, ${pt.salesCount} ta chek';
            },
            isLossBuilder: (idx) => items[idx].profit < Decimal.zero,
            onTapIndex: (idx) => setState(() => _selectedIndex = idx),
          ),
        ],
      ),
    );
  }
}

class _AlignedChartXAxis extends StatelessWidget {
  const _AlignedChartXAxis({
    required this.count,
    required this.activeIndex,
    required this.labelBuilder,
    required this.semanticBuilder,
    required this.isLossBuilder,
    required this.onTapIndex,
  });

  final int count;
  final int activeIndex;
  final String Function(int index) labelBuilder;
  final String Function(int index) semanticBuilder;
  final bool Function(int index) isLossBuilder;
  final ValueChanged<int> onTapIndex;

  List<int> _visibleIndices() {
    if (count <= 6) {
      return List<int>.generate(count, (i) => i);
    }
    final set = <int>{0, activeIndex, count - 1};
    final step = (count - 1) / 4;
    for (var i = 1; i <= 3; i++) {
      final candidate = (i * step).round().clamp(0, count - 1);
      if (set.every((existing) => (existing - candidate).abs() >= 2)) {
        set.add(candidate);
      }
    }
    final sorted = set.toList()..sort();
    return sorted;
  }

  @override
  Widget build(BuildContext context) {
    final indices = _visibleIndices();
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: indices.map((idx) {
        final isSelected = idx == activeIndex;
        final isLoss = isLossBuilder(idx);
        return Semantics(
          button: true,
          selected: isSelected,
          label: semanticBuilder(idx),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            onTap: () => onTapIndex(idx),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: isSelected
                    ? (isLoss ? AppColors.crimson : AppColors.inkPrimary)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              child: Text(
                labelBuilder(idx),
                maxLines: 1,
                style: AppTypography.tabular(
                  TextStyle(
                    fontSize: 11.5,
                    fontWeight:
                        isSelected ? FontWeight.w600 : FontWeight.w400,
                    color: isSelected
                        ? Colors.white
                        : (isLoss
                              ? AppColors.crimsonInk
                              : AppColors.inkMuted),
                  ),
                ),
              ),
            ),
          ),
        );
      }).toList(growable: false),
    );
  }
}

class _LegendReadoutRow extends StatelessWidget {
  const _LegendReadoutRow({
    required this.dotColor,
    required this.label,
    required this.value,
    this.valueColor = AppColors.inkPrimary,
  });

  final Color dotColor;
  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$label: ',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.inkMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                TextSpan(
                  text: value,
                  style: AppTypography.tabular(
                    TextStyle(
                      fontSize: 12.5,
                      color: valueColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// Custom curved area + dual-line painter with dashed average baseline,
/// hollow data markers, vertical snap crosshair, and active halo dot.
class _FoldTrendLinePainter extends CustomPainter {
  const _FoldTrendLinePainter({
    required this.primarySeries,
    required this.selectedIndex,
    required this.primaryColor,
    required this.fillColor,
    this.secondarySeries,
    this.secondaryColor = AppColors.emerald,
    this.negativeColor = AppColors.crimson,
    this.secondaryFillColor,
    this.baselineValue,
  });

  final List<double> primarySeries;
  final List<double>? secondarySeries;
  final int selectedIndex;
  final double? baselineValue;
  final Color primaryColor;
  final Color secondaryColor;
  final Color negativeColor;
  final Color fillColor;
  final Color? secondaryFillColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (primarySeries.isEmpty) return;

    const topPad = 14.0;
    const bottomPad = 12.0;
    const sidePad = 8.0;
    final plotW = math.max(1.0, size.width - sidePad * 2);
    final plotH = math.max(1.0, size.height - topPad - bottomPad);

    var minVal = 0.0;
    var maxVal = 0.0;
    for (final v in primarySeries) {
      if (v > maxVal) maxVal = v;
      if (v < minVal) minVal = v;
    }
    if (secondarySeries != null) {
      for (final v in secondarySeries!) {
        if (v > maxVal) maxVal = v;
        if (v < minVal) minVal = v;
      }
    }
    final range = math.max(1.0, maxVal - minVal);

    double xFor(int idx) {
      if (primarySeries.length == 1) return sidePad + plotW / 2;
      return sidePad + (idx / (primarySeries.length - 1)) * plotW;
    }

    double yFor(double val) {
      return topPad + (1.0 - (val - minVal) / range) * plotH;
    }

    final zeroY = yFor(0);

    // Subtle horizontal grid / zero line
    final axisPaint = Paint()
      ..color = AppColors.border
      ..strokeWidth = 0.8;
    canvas.drawLine(
      Offset(sidePad, zeroY),
      Offset(size.width - sidePad, zeroY),
      axisPaint,
    );

    // Dashed average baseline (`Revolut` style)
    if (baselineValue != null && baselineValue! > 0) {
      final by = yFor(baselineValue!);
      final dashPaint = Paint()
        ..color = AppColors.borderStrong
        ..strokeWidth = 1.0;
      var x = sidePad;
      while (x < size.width - sidePad) {
        final endX = math.min(x + 4, size.width - sidePad);
        canvas.drawLine(Offset(x, by), Offset(endX, by), dashPaint);
        x += 8;
      }
    }

    // Build point lists
    final pPts = <Offset>[
      for (var i = 0; i < primarySeries.length; i++)
        Offset(xFor(i), yFor(primarySeries[i])),
    ];
    final sPts = secondarySeries == null
        ? null
        : <Offset>[
            for (var i = 0; i < secondarySeries!.length; i++)
              Offset(xFor(i), yFor(secondarySeries![i])),
          ];

    // Draw vertical snap crosshair line (`Fold` style)
    final safeIdx = selectedIndex.clamp(0, pPts.length - 1);
    final cx = pPts[safeIdx].dx;
    canvas.drawLine(
      Offset(cx, 2),
      Offset(cx, size.height - 2),
      Paint()
        ..color = AppColors.borderStrong
        ..strokeWidth = 1.2,
    );

    void drawSmoothSeries(
      List<Offset> pts,
      Color stroke,
      Color areaColor, {
      List<double>? valuesForSign,
    }) {
      if (pts.length == 1) {
        canvas.drawCircle(pts.first, 4, Paint()..color = stroke);
        return;
      }

      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 0; i < pts.length - 1; i++) {
        final p0 = pts[i];
        final p1 = pts[i + 1];
        final ctrlX = (p0.dx + p1.dx) / 2;
        path.cubicTo(ctrlX, p0.dy, ctrlX, p1.dy, p1.dx, p1.dy);
      }

      final fillPath = Path.from(path)
        ..lineTo(pts.last.dx, zeroY)
        ..lineTo(pts.first.dx, zeroY)
        ..close();

      canvas.drawPath(
        fillPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [areaColor, areaColor.withValues(alpha: 0.0)],
          ).createShader(Rect.fromLTWH(0, topPad, size.width, plotH)),
      );

      canvas.drawPath(
        path,
        Paint()
          ..color = stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.1
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );

      // Subtle ring dots when series has <= 16 points
      if (pts.length <= 16) {
        for (var i = 0; i < pts.length; i++) {
          final isNeg = valuesForSign != null && valuesForSign[i] < 0;
          final dotColor = isNeg ? negativeColor : stroke;
          canvas.drawCircle(pts[i], 3.0, Paint()..color = AppColors.surface);
          canvas.drawCircle(
            pts[i],
            3.0,
            Paint()
              ..color = dotColor
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6,
          );
        }
      }
    }

    drawSmoothSeries(pPts, primaryColor, fillColor);
    if (sPts != null) {
      drawSmoothSeries(
        sPts,
        secondaryColor,
        secondaryFillColor ?? secondaryColor.withValues(alpha: 0.10),
        valuesForSign: secondarySeries,
      );
    }

    // Active point halo dot on primary series
    final activePrimary = pPts[safeIdx];
    canvas.drawCircle(
      activePrimary,
      8,
      Paint()..color = primaryColor.withValues(alpha: 0.14),
    );
    canvas.drawCircle(activePrimary, 4.5, Paint()..color = AppColors.surface);
    canvas.drawCircle(activePrimary, 3.2, Paint()..color = primaryColor);

    if (sPts != null && safeIdx < sPts.length) {
      final activeSec = sPts[safeIdx];
      final isNeg = secondarySeries![safeIdx] < 0;
      final dotColor = isNeg ? negativeColor : secondaryColor;
      canvas.drawCircle(
        activeSec,
        7,
        Paint()..color = dotColor.withValues(alpha: 0.18),
      );
      canvas.drawCircle(activeSec, 4.2, Paint()..color = AppColors.surface);
      canvas.drawCircle(activeSec, 3.0, Paint()..color = dotColor);
    }
  }

  @override
  bool shouldRepaint(covariant _FoldTrendLinePainter old) {
    return old.primarySeries != primarySeries ||
        old.secondarySeries != secondarySeries ||
        old.selectedIndex != selectedIndex ||
        old.primaryColor != primaryColor;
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
          final isLoss = cat.profit < Decimal.zero;
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        cat.categoryName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: AppTypography.headingFamily,
                          fontWeight: FontWeight.w500,
                          fontSize: 13.5,
                          color: AppColors.inkPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${DecimalUtils.formatUzs(cat.revenue)} (${cat.sharePct}%)',
                      style: AppTypography.tabular(
                        const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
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
                    minHeight: 5,
                    backgroundColor: AppColors.surfaceSubtle,
                    color: isLoss ? AppColors.crimson : AppColors.emerald,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Foyda: ${cat.profit >= Decimal.zero ? '+${DecimalUtils.formatUzs(cat.profit)}' : DecimalUtils.formatUzs(cat.profit)} • ${cat.marginPct}% marja',
                  style: AppTypography.tabular(
                    TextStyle(
                      fontSize: 12,
                      color: isLoss ? AppColors.crimsonInk : AppColors.inkMuted,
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
