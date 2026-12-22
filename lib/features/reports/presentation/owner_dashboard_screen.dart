import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/data_snapshot.dart';
import '../../../core/network/failure_mapper.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/business_clock.dart';
import '../../../core/utils/business_date_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/local/catalog_providers.dart';
import '../../../data/remote/reports_api.dart';
import '../../pos/domain/pos_models.dart';
import 'analytics_charts.dart';
import 'widgets/dashboard_financial_cards.dart';
import 'widgets/dead_stock_action_sheet.dart';

final _dashboardProductsProvider = activeProductsProvider;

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

enum _TopSortMode {
  revenue('Tushum'),
  profit('Foyda'),
  qty('Soni');

  const _TopSortMode(this.label);
  final String label;
}

class _OwnerDashboardScreenState extends ConsumerState<OwnerDashboardScreen> {
  _DashboardPeriod _period = _DashboardPeriod.today;
  DateTimeRange? _customRange;
  SummaryReportResponseDto? _report;
  _TopSortMode _topSort = _TopSortMode.revenue;
  bool _loading = true;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  int _loadSeq = 0;

  (DateTime, DateTime) _resolveRange() {
    final today = BusinessClock.todayTashkent();
    return switch (_period) {
      _DashboardPeriod.today => (today, today),
      _DashboardPeriod.yesterday => (
        DateTime(today.year, today.month, today.day - 1),
        DateTime(today.year, today.month, today.day - 1),
      ),
      _DashboardPeriod.days7 => (
        DateTime(today.year, today.month, today.day - 6),
        today,
      ),
      _DashboardPeriod.days30 => (
        DateTime(today.year, today.month, today.day - 29),
        today,
      ),
      _DashboardPeriod.custom => (
        _customRange?.start ?? today,
        _customRange?.end ?? today,
      ),
    };
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _errorText = null;
    });

    final (from, to) = _resolveRange();
    try {
      final resp = await ref
          .read(reportsApiProvider)
          .getSummary(dateFrom: from, dateTo: to);
      if (mounted && seq == _loadSeq) {
        setState(() {
          _report = resp;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted && seq == _loadSeq) {
        setState(() {
          _errorText = FailureMapper.toUserMessage(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _selectPeriod(_DashboardPeriod period) async {
    if (period == _DashboardPeriod.custom) {
      final now = BusinessClock.todayTashkent();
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
    if (report.grossMarginPct > Decimal.zero) {
      return '${report.grossMarginPct}% yalpi marja';
    }
    final pct = DecimalUtils.divideAndRound(
      report.grossProfit * Decimal.fromInt(100),
      report.totalRevenue,
      1,
    );
    return '$pct% yalpi marja';
  }

  AppAlertTone _insightTone(String raw) {
    return switch (raw) {
      'success' => AppAlertTone.success,
      'warning' => AppAlertTone.warning,
      'danger' => AppAlertTone.danger,
      _ => AppAlertTone.info,
    };
  }

  List<TopProductItemDto> _sortedTopProducts(List<TopProductItemDto> items) {
    final copy = List<TopProductItemDto>.from(items);
    switch (_topSort) {
      case _TopSortMode.revenue:
        copy.sort((a, b) => b.totalRevenue.compareTo(a.totalRevenue));
      case _TopSortMode.profit:
        copy.sort((a, b) => b.grossProfit.compareTo(a.grossProfit));
      case _TopSortMode.qty:
        copy.sort((a, b) => b.totalQtySold.compareTo(a.totalQtySold));
    }
    return copy;
  }

  Future<void> _openNegativeProductActions(NegativeStockItemDto item) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                item.name,
                style: Theme.of(sheetCtx).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Hozirgi qoldiq: ${DecimalUtils.formatQty(item.currentStock, unitType: item.unitType)}',
                style: const TextStyle(color: AppColors.crimsonInk),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(
                  Icons.add_box_outlined,
                  color: AppColors.emerald,
                ),
                title: const Text('Kirim qilish'),
                subtitle: const Text('Tovar kelgan bo\'lsa omborga qo\'shish'),
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  context.go(
                    '/owner/inventory/receipt?productId=${item.productId}',
                  );
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.fact_check_outlined,
                  color: AppColors.brandSlate,
                ),
                title: const Text('Reviziya (Qoldiqni tuzatish)'),
                subtitle: const Text('Haqiqiy sanalgan qoldiqni kiritish'),
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  context.go(
                    '/owner/inventory/stocktaking?productId=${item.productId}',
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openDeadStockActions(DeadStockItemDto item) async {
    final updated = await showDeadStockActionSheet(context, item: item);
    if (updated == true && mounted) {
      unawaited(_load());
    }
  }

  @override
  Widget build(BuildContext context) {
    final productsAsync = ref.watch(_dashboardProductsProvider);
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
                  labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  selectedColor: AppColors.brandSlate,
                  backgroundColor: AppColors.surface,
                  side: BorderSide(
                    color: selected ? AppColors.brandSlate : AppColors.border,
                  ),
                  labelStyle: TextStyle(
                    color: selected ? Colors.white : AppColors.inkSecondary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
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
            if (_report!.dataSource == DataSource.cache) ...[
              AppAlertBanner(
                message: [
                  "Oflayn ma'lumot",
                  if (_report!.cachedAt != null)
                    '${DateFormat('HH:mm').format(BusinessClock.toTashkentWallClock(_report!.cachedAt!))} da saqlangan',
                  if (_report!.isStale) "eski bo'lishi mumkin",
                ].join(' • '),
                tone: AppAlertTone.warning,
                icon: Icons.offline_pin_outlined,
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            if (_errorText != null) ...[
              AppAlertBanner(
                message: _errorText!,
                tone: AppAlertTone.danger,
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            DashboardExecutiveCard(
              report: _report!,
              marginLabel: _marginPercentLabel(_report!),
            ),
            if (_report!.insights.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              ..._report!.insights.map(
                (insight) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    onTap:
                        insight.actionRoute == null
                            ? null
                            : () => context.go(insight.actionRoute!),
                    child: AppAlertBanner(
                      message: '${insight.title}: ${insight.detail}',
                      tone: _insightTone(insight.tone),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: DashboardQuickActionTile(
                    icon: Icons.move_to_inbox_outlined,
                    label: 'Kirim',
                    onTap: () => context.go('/owner/inventory/receipt'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DashboardQuickActionTile(
                    icon: Icons.fact_check_outlined,
                    label: 'Reviziya',
                    onTap: () => context.go('/owner/inventory/stocktaking'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DashboardQuickActionTile(
                    icon: Icons.receipt_long_rounded,
                    label: 'Cheklar',
                    onTap: () => context.go('/sales'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DashboardQuickActionTile(
                    icon: Icons.menu_book_outlined,
                    label: 'Nasiya',
                    onTap: () => context.go('/debts'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DashboardQuickActionTile(
                    icon: Icons.account_balance_wallet_outlined,
                    label: 'Moliya',
                    onTap: () => context.go('/owner/finance'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DashboardQuickActionTile(
                    icon: Icons.event_busy_outlined,
                    label: 'Muddat/Qarz',
                    onTap: () => context.go('/owner/inventory/alerts'),
                  ),
                ),
              ],
            ),
            if (_report!.totalReceivableDebt > Decimal.zero ||
                _report!.totalSupplierDebt > Decimal.zero ||
                _report!.totalExpenses > Decimal.zero ||
                _report!.expiringSoonCount > 0) ...[
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (_report!.totalReceivableDebt > Decimal.zero)
                    ActionChip(
                      avatar: const Icon(
                        Icons.menu_book_outlined,
                        size: 16,
                        color: AppColors.amberInk,
                      ),
                      label: Text(
                        'Nasiya: ${DecimalUtils.formatUzs(_report!.totalReceivableDebt)}',
                      ),
                      onPressed: () => context.go('/debts'),
                    ),
                  if (_report!.totalSupplierDebt > Decimal.zero)
                    ActionChip(
                      avatar: const Icon(
                        Icons.local_shipping_outlined,
                        size: 16,
                        color: AppColors.crimson,
                      ),
                      label: Text(
                        'Yetkazib beruvchi qarzi: ${DecimalUtils.formatUzs(_report!.totalSupplierDebt)}',
                      ),
                      onPressed: () => context.go('/owner/inventory/alerts?tab=1'),
                    ),
                  if (_report!.totalExpenses > Decimal.zero)
                    ActionChip(
                      avatar: const Icon(
                        Icons.payments_outlined,
                        size: 16,
                        color: AppColors.crimson,
                      ),
                      label: Text(
                        'Xarajat: ${DecimalUtils.formatUzs(_report!.totalExpenses)}',
                      ),
                      onPressed: () => context.go('/owner/finance?tab=1'),
                    ),
                  if (_report!.expiringSoonCount > 0)
                    ActionChip(
                      avatar: const Icon(
                        Icons.warning_amber_rounded,
                        size: 16,
                        color: AppColors.amberInk,
                      ),
                      label: Text(
                        'Muddati yaqin: ${_report!.expiringSoonCount} ta',
                      ),
                      onPressed: () => context.go('/owner/inventory/alerts?tab=0'),
                    ),
                ],
              ),
            ],
            productsAsync.when(
              data: (allProducts) {
                if (allProducts.isEmpty) return const SizedBox.shrink();
                var lowCount = 0;
                var negCount = 0;
                var positiveCount = 0;
                var valuedCount = 0;
                var totalValue = Decimal.zero;
                for (final entry in allProducts) {
                  final stock = entry.effectiveStock;
                  if (stock < Decimal.zero) negCount++;
                  if (stock <= entry.product.minStock) lowCount++;
                  final cost = entry.product.costPrice;
                  if (stock > Decimal.zero) {
                    positiveCount++;
                    if (cost != null && cost > Decimal.zero) {
                      valuedCount++;
                      totalValue += stock * cost;
                    }
                  }
                }
                final missingCostCount = positiveCount - valuedCount;
                totalValue = DecimalUtils.roundMoney(totalValue);
                return Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  child: AppSurfaceCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    onTap: () => context.go('/owner/inventory'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Ombor holati (tannarxda)',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.inkSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    DecimalUtils.formatUzs(totalValue),
                                    style: AppTypography.tabular(
                                      const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.inkPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                StatusPill(
                                  label: '${allProducts.length} xil tovar',
                                  tone: StatusTone.neutral,
                                ),
                                if (lowCount > 0 || negCount > 0) ...[
                                  const SizedBox(height: 4),
                                  StatusPill(
                                    label:
                                        negCount > 0
                                            ? '$negCount manfiy • $lowCount kam'
                                            : '$lowCount ta kam qolgan',
                                    tone:
                                        negCount > 0
                                            ? StatusTone.danger
                                            : StatusTone.warning,
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                        if (missingCostCount > 0) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Tannarxi mavjud: $valuedCount/$positiveCount • $missingCostCount ta hisobga olinmagan',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.amberInk,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
            ),
            if (_report!.dailySeries.isNotEmpty ||
                _report!.hourlySeries.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              SalesTrendChartCard(
                dailySeries: _report!.dailySeries,
                hourlySeries: _report!.hourlySeries,
              ),
            ],
            if (_report!.categoryBreakdown.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              CategoryBreakdownCard(categories: _report!.categoryBreakdown),
            ],
            if (_report!.paymentBreakdown.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              AppSectionCard(
                title: AppStringsUz.paymentTypeLabel,
                child: Column(
                  children: _report!.paymentBreakdown.entries
                      .map(
                        (e) => InkWell(
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                          onTap: () {
                            final (from, to) = _resolveRange();
                            final params = <String, String>{
                              'payment': e.key,
                              'period': _period.name,
                              if (_period == _DashboardPeriod.custom) ...{
                                'dateFrom':
                                    BusinessDateFormatter.formatIsoDate(from),
                                'dateTo':
                                    BusinessDateFormatter.formatIsoDate(to),
                              },
                            };
                            context.go(
                              Uri(path: '/sales', queryParameters: params)
                                  .toString(),
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 6,
                              horizontal: 2,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _paymentLabel(e.key),
                                    style: const TextStyle(
                                      color: AppColors.inkSecondary,
                                      fontWeight: FontWeight.w500,
                                    ),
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
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: AppColors.inkMuted,
                                ),
                              ],
                            ),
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
                        onTap: () => unawaited(_openNegativeProductActions(item)),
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
            if (_report!.cashierBreakdown.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              AppSectionCard(
                title: 'Sotuvchilar faolligi',
                child: Column(
                  children: _report!.cashierBreakdown
                      .map(
                        (c) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      c.cashierName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.inkPrimary,
                                      ),
                                    ),
                                    Text(
                                      [
                                        '${c.salesCount} ta chek',
                                        if (c.debtAmount > Decimal.zero)
                                          'Nasiya: ${DecimalUtils.formatUzs(c.debtAmount)}',
                                      ].join(' • '),
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                DecimalUtils.formatUzs(c.revenue),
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
            if (_report!.top10Products.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              AppSectionCard(
                title: AppStringsUz.top10ProductsTitle,
                child: Builder(
                  builder: (context) {
                    final sortedTop = _sortedTopProducts(
                      _report!.top10Products,
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSubtle,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: _TopSortMode.values
                                .map((m) {
                                  final selected = _topSort == m;
                                  return Expanded(
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: () => setState(() => _topSort = m),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 7,
                                          horizontal: 6,
                                        ),
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color:
                                              selected
                                                  ? AppColors.surface
                                                  : Colors.transparent,
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                          boxShadow:
                                              selected
                                                  ? [
                                                    BoxShadow(
                                                      color: Colors.black
                                                          .withValues(
                                                            alpha: 0.05,
                                                          ),
                                                      blurRadius: 3,
                                                      offset: const Offset(
                                                        0,
                                                        1,
                                                      ),
                                                    ),
                                                  ]
                                                  : null,
                                        ),
                                        child: Text(
                                          m.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight:
                                                selected
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                            color:
                                                selected
                                                    ? AppColors.inkPrimary
                                                    : AppColors.inkSecondary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                })
                                .toList(growable: false),
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (_topSort != _TopSortMode.revenue) ...[
                          const Padding(
                            padding: EdgeInsets.only(bottom: 6),
                            child: Text(
                              "Tushum bo'yicha TOP-10 ichida saralangan",
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.inkMuted,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                        ...List.generate(sortedTop.length, (i) {
                        final item = sortedTop[i];
                        final marginPct =
                            item.totalRevenue > Decimal.zero
                                ? DecimalUtils.divideAndRound(
                                  item.grossProfit * Decimal.fromInt(100),
                                  item.totalRevenue,
                                  1,
                                )
                                : null;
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
                                      fontSize: 12,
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
                                      [
                                        DecimalUtils.formatQty(
                                          item.totalQtySold,
                                          unitType: item.unitType,
                                        ),
                                        DecimalUtils.formatUzs(item.totalRevenue),
                                        if (marginPct != null) '$marginPct% marja',
                                      ].join(' • '),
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
                              const SizedBox(width: 10),
                              Text(
                                switch (_topSort) {
                                  _TopSortMode.revenue => DecimalUtils.formatUzs(
                                    item.totalRevenue,
                                  ),
                                  _TopSortMode.profit =>
                                    item.grossProfit >= Decimal.zero
                                        ? '+${DecimalUtils.formatUzs(item.grossProfit)}'
                                        : DecimalUtils.formatUzs(
                                          item.grossProfit,
                                        ),
                                  _TopSortMode.qty => DecimalUtils.formatQty(
                                    item.totalQtySold,
                                    unitType: item.unitType,
                                  ),
                                },
                                style: AppTypography.tabular(
                                  TextStyle(
                                    color: switch (_topSort) {
                                      _TopSortMode.profit =>
                                        item.grossProfit >= Decimal.zero
                                            ? AppColors.emeraldInk
                                            : AppColors.crimsonInk,
                                      _ => AppColors.inkPrimary,
                                    },
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                      ],
                    );
                  },
                ),
              ),
            ],
            if (_report!.deadStockProducts.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              AppSectionCard(
                title: 'Muzlagan tovarlar (${_report!.deadStockCount})',
                trailing: StatusPill(
                  label: DecimalUtils.formatUzs(_report!.deadStockTotalValue),
                  tone: StatusTone.warning,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      '30 kunda sotilmagan • Aksiya yoki amal tanlash uchun bosing',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...List.generate(_report!.deadStockProducts.length, (idx) {
                      final item = _report!.deadStockProducts[idx];
                      return Column(
                        children: [
                          if (idx > 0)
                            const Divider(height: 1, color: AppColors.border),
                          InkWell(
                            onTap:
                                () => unawaited(_openDeadStockActions(item)),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      item.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.inkPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    '${DecimalUtils.formatQty(item.currentStock, unitType: item.unitType)} • ${DecimalUtils.formatUzs(item.tiedUpValue)}',
                                    style: AppTypography.tabular(
                                      const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.inkSecondary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    size: 18,
                                    color: AppColors.inkMuted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    }),
                    if (_report!.deadStockCount >
                        _report!.deadStockProducts.length) ...[
                      const Divider(height: 1, color: AppColors.border),
                      InkWell(
                        onTap: () => context.go('/owner/inventory'),
                        child: Padding(
                          padding: const EdgeInsets.only(top: 8, bottom: 2),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Yana ${_report!.deadStockCount - _report!.deadStockProducts.length} ta muzlagan tovar bor — Ombor bo\'limida ko\'ring',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.inkMuted,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: AppColors.inkMuted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
