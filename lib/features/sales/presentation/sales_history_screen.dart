import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/business_clock.dart';
import '../../../core/utils/business_date_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/local/daos/sales_dao.dart';
import '../../../data/remote/sales_api.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../pos/domain/pos_models.dart';
import 'sales_controller.dart';

enum _SalesOverflowAction { debts, writeOff }

class _PaymentFilterSelection {
  const _PaymentFilterSelection(this.value);

  final String? value;
}

class SalesHistoryScreen extends ConsumerStatefulWidget {
  const SalesHistoryScreen({
    this.initialPayment,
    this.initialPeriod,
    this.initialDateFrom,
    this.initialDateTo,
    super.key,
  });

  final String? initialPayment;
  final String? initialPeriod;
  final String? initialDateFrom;
  final String? initialDateTo;

  @override
  ConsumerState<SalesHistoryScreen> createState() => _SalesHistoryScreenState();
}

class _SalesHistoryScreenState extends ConsumerState<SalesHistoryScreen> {
  static const int _pageSize = 50;

  final _searchController = TextEditingController();
  Timer? _searchDebounce;

  int _requestSeq = 0;
  int _remoteOffset = 0;

  bool _loadingRemote = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _isOfflineFallback = false;
  String? _errorText;
  List<SaleRecordSummary> _remoteSales = <SaleRecordSummary>[];

  @override
  void initState() {
    super.initState();
    _searchController.text = ref.read(salesHistoryFilterProvider).searchQuery;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.initialPeriod != null ||
          widget.initialPayment != null ||
          widget.initialDateFrom != null ||
          widget.initialDateTo != null) {
        ref
            .read(salesHistoryFilterProvider.notifier)
            .applyInitialRouteFilters(
              initialPeriod: widget.initialPeriod,
              initialPayment: widget.initialPayment,
              initialDateFrom: widget.initialDateFrom,
              initialDateTo: widget.initialDateTo,
            );
        _searchController.clear();
      }
      unawaited(_loadRemote(reset: true));
    });
  }

  @override
  void didUpdateWidget(covariant SalesHistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed =
        oldWidget.initialPayment != widget.initialPayment ||
        oldWidget.initialPeriod != widget.initialPeriod ||
        oldWidget.initialDateFrom != widget.initialDateFrom ||
        oldWidget.initialDateTo != widget.initialDateTo;
    if (changed &&
        (widget.initialPayment != null ||
            widget.initialPeriod != null ||
            widget.initialDateFrom != null ||
            widget.initialDateTo != null)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref
            .read(salesHistoryFilterProvider.notifier)
            .applyInitialRouteFilters(
              initialPeriod: widget.initialPeriod,
              initialPayment: widget.initialPayment,
              initialDateFrom: widget.initialDateFrom,
              initialDateTo: widget.initialDateTo,
            );
        _searchController.clear();
        unawaited(_loadRemote(reset: true));
      });
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  (DateTime, DateTime) _resolveRange(SalesHistoryFilterState filter) {
    final today = BusinessClock.todayTashkent();
    return switch (filter.period) {
      SalesPeriod.today => (today, today),
      SalesPeriod.yesterday => (
        today.subtract(const Duration(days: 1)),
        today.subtract(const Duration(days: 1)),
      ),
      SalesPeriod.days7 => (today.subtract(const Duration(days: 6)), today),
      SalesPeriod.days30 => (today.subtract(const Duration(days: 29)), today),
      SalesPeriod.custom => (
        filter.customFrom ?? today,
        filter.customTo ?? today,
      ),
    };
  }

  Future<void> _loadRemote({bool reset = true}) async {
    if (reset) {
      setState(() {
        _loadingRemote = true;
        _errorText = null;
      });
    } else {
      setState(() => _loadingMore = true);
    }

    final seq = ++_requestSeq;
    final filter = ref.read(salesHistoryFilterProvider);
    final (from, to) = _resolveRange(filter);
    final offset = reset ? 0 : _remoteOffset;

    try {
      final rows = await ref
          .read(salesApiProvider)
          .listSales(
            dateFrom: from,
            dateTo: to,
            paymentType: filter.paymentFilter,
            search: filter.searchQuery,
            limit: _pageSize,
            offset: offset,
          );
      if (!mounted || seq != _requestSeq) return;
      final mapped = rows
          .map(SaleRecordSummary.fromRemote)
          .toList(growable: false);
      final List<SaleRecordSummary> nextList;
      if (reset) {
        nextList = mapped;
        _remoteOffset = rows.length;
      } else {
        final seenIds = _remoteSales.map((r) => r.id).toSet();
        final deduped = mapped
            .where((r) => seenIds.add(r.id))
            .toList(growable: false);
        nextList = [..._remoteSales, ...deduped];
        _remoteOffset += rows.length;
      }
      setState(() {
        _remoteSales = nextList;
        _hasMore = rows.length >= _pageSize;
        _isOfflineFallback = false;
        _loadingRemote = false;
        _loadingMore = false;
        _errorText = null;
      });
    } on ApiException catch (e) {
      if (!mounted || seq != _requestSeq) return;
      if (!reset) {
        setState(() => _loadingMore = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
        return;
      }
      setState(() {
        _isOfflineFallback = true;
        _errorText = e.message;
        _loadingRemote = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || seq != _requestSeq) return;
      if (!reset) {
        setState(() => _loadingMore = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStringsUz.networkError)),
        );
        return;
      }
      setState(() {
        _isOfflineFallback = true;
        _errorText = AppStringsUz.networkError;
        _loadingRemote = false;
        _loadingMore = false;
      });
    }
  }

  Future<void> _selectPeriod(SalesPeriod period) async {
    final filter = ref.read(salesHistoryFilterProvider);
    DateTime? customFrom;
    DateTime? customTo;
    if (period == SalesPeriod.custom) {
      final now = BusinessClock.todayTashkent();
      final initialRange =
          filter.customFrom != null && filter.customTo != null
          ? DateTimeRange(start: filter.customFrom!, end: filter.customTo!)
          : null;
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(now.year - 2),
        lastDate: now,
        initialDateRange: initialRange,
      );
      if (picked == null || !mounted) return;
      customFrom = picked.start;
      customTo = picked.end;
    }
    ref
        .read(salesHistoryFilterProvider.notifier)
        .setPeriod(period, customFrom: customFrom, customTo: customTo);
    await _loadRemote(reset: true);
  }

  void _onSearchChanged(String val) {
    ref.read(salesHistoryFilterProvider.notifier).setSearchQuery(val);
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) unawaited(_loadRemote(reset: true));
    });
  }

  Future<void> _openPaymentFilter() async {
    final currentPayment = ref.read(salesHistoryFilterProvider).paymentFilter;
    final picked = await showModalBottomSheet<_PaymentFilterSelection>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      'To\'lov turi',
                      style: Theme.of(sheetCtx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.of(
                        sheetCtx,
                      ).pop(const _PaymentFilterSelection(null)),
                      child: const Text('Barchasi'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: PaymentType.values
                      .map(
                        (p) => ChoiceChip(
                          label: Text(p.labelUz),
                          selected: currentPayment == p.value,
                          showCheckmark: false,
                          selectedColor: AppColors.brandSlate,
                          labelStyle: TextStyle(
                            color: currentPayment == p.value
                                ? Colors.white
                                : AppColors.inkSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                          onSelected: (_) => Navigator.of(
                            sheetCtx,
                          ).pop(_PaymentFilterSelection(p.value)),
                        ),
                      )
                      .toList(growable: false),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (picked == null || !mounted) return;
    if (picked.value == currentPayment) return;
    ref
        .read(salesHistoryFilterProvider.notifier)
        .setPaymentFilter(picked.value);
    await _loadRemote(reset: true);
  }

  Future<void> _clearPaymentFilter() async {
    ref.read(salesHistoryFilterProvider.notifier).setPaymentFilter(null);
    await _loadRemote(reset: true);
  }

  Widget _periodChip(SalesPeriod p, SalesHistoryFilterState filter) {
    final selected = filter.period == p;
    final label =
        p == SalesPeriod.custom &&
            filter.customFrom != null &&
            filter.customTo != null
        ? '${DateFormat('dd.MM').format(filter.customFrom!)} – ${DateFormat('dd.MM').format(filter.customTo!)}'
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
        fontSize: 12.5,
      ),
      labelPadding: const EdgeInsets.symmetric(horizontal: 5),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      visualDensity: VisualDensity.compact,
      onSelected: (_) => unawaited(_selectPeriod(p)),
    );
  }

  String _dateHeader(DateTime utc) {
    return BusinessDateFormatter.formatUzDayHeading(utc);
  }

  String _paymentLabel(String raw) {
    for (final p in PaymentType.values) {
      if (p.value == raw) return p.labelUz;
    }
    return raw;
  }

  Widget _syncStatusIcon(String status) {
    return switch (status) {
      'synced' => const Tooltip(
        message: 'Saqlangan',
        child: Icon(
          Icons.cloud_done_outlined,
          size: 16,
          color: AppColors.emerald,
        ),
      ),
      'failed' => const StatusPill(label: 'Xato', tone: StatusTone.danger),
      _ => const Tooltip(
        message: 'Kutilmoqda',
        child: Icon(Icons.schedule_rounded, size: 16, color: AppColors.amber),
      ),
    };
  }

  List<SaleRecordSummary> _mergeSales(
    List<LocalSaleWithStatus> localSales,
    SalesHistoryFilterState filter,
  ) {
    final (from, to) = _resolveRange(filter);
    final startUtc = BusinessClock.tashkentDayStartUtc(from);
    final endUtc = BusinessClock.tashkentDayEndUtc(to);
    final q = filter.searchQuery.trim().toLowerCase();

    bool matchesLocalFilter(LocalSaleWithStatus entry) {
      final s = entry.sale;
      if (filter.paymentFilter != null &&
          s.paymentType != filter.paymentFilter) {
        return false;
      }
      final utcTime = s.soldAt.toUtc();
      if (utcTime.isBefore(startUtc) || utcTime.isAfter(endUtc)) {
        return false;
      }
      if (q.isNotEmpty) {
        final noteMatch = s.note?.toLowerCase().contains(q) ?? false;
        final idMatch = s.id.toLowerCase().contains(q);
        if (!noteMatch && !idMatch) return false;
      }
      return true;
    }

    if (_isOfflineFallback) {
      return localSales
          .where(matchesLocalFilter)
          .map(SaleRecordSummary.fromLocalWithStatus)
          .toList(growable: false);
    }

    final remoteIds = _remoteSales.map((r) => r.id).toSet();
    final pendingLocal = localSales
        .where(
          (entry) =>
              (entry.sale.syncStatus == 'pending' ||
                  entry.sale.syncStatus == 'failed') &&
              !remoteIds.contains(entry.sale.id) &&
              matchesLocalFilter(entry),
        )
        .map(SaleRecordSummary.fromLocalWithStatus)
        .toList(growable: false);

    return [...pendingLocal, ..._remoteSales];
  }

  @override
  Widget build(BuildContext context) {
    final localSalesAsync = ref.watch(recentSalesWithStatusProvider);
    final filter = ref.watch(salesHistoryFilterProvider);
    final isOwner =
        ref.watch(authControllerProvider).user?.role == UserRole.owner;

    return Column(
      children: [
        Container(
          color: AppColors.surface,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      onChanged: _onSearchChanged,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Mijoz yoki chek raqami',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        suffixIcon: filter.searchQuery.isEmpty
                            ? null
                            : IconButton(
                                onPressed: () {
                                  _searchController.clear();
                                  _onSearchChanged('');
                                },
                                icon: const Icon(Icons.clear_rounded, size: 18),
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Badge(
                    isLabelVisible: filter.paymentFilter != null,
                    backgroundColor: AppColors.emerald,
                    smallSize: 9,
                    child: IconButton.outlined(
                      tooltip: 'To\'lov turi bo\'yicha filtr',
                      style: filter.paymentFilter != null
                          ? IconButton.styleFrom(
                              backgroundColor: AppColors.emeraldBg,
                              foregroundColor: AppColors.emeraldInk,
                              side: const BorderSide(
                                color: AppColors.emeraldBorder,
                              ),
                            )
                          : null,
                      onPressed: _openPaymentFilter,
                      icon: const Icon(Icons.filter_list_rounded, size: 20),
                    ),
                  ),
                  const SizedBox(width: 4),
                  PopupMenuButton<_SalesOverflowAction>(
                    tooltip: 'Boshqa amallar',
                    icon: const Icon(Icons.more_vert_rounded),
                    onSelected: (action) {
                      switch (action) {
                        case _SalesOverflowAction.debts:
                          context.go('/debts');
                        case _SalesOverflowAction.writeOff:
                          context.go('/sales/write-off');
                      }
                    },
                    itemBuilder: (menuCtx) => const [
                      PopupMenuItem(
                        value: _SalesOverflowAction.debts,
                        child: Row(
                          children: [
                            Icon(Icons.menu_book_outlined, size: 18),
                            SizedBox(width: 10),
                            Text('Nasiya daftari'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: _SalesOverflowAction.writeOff,
                        child: Row(
                          children: [
                            Icon(Icons.remove_shopping_cart_outlined, size: 18),
                            SizedBox(width: 10),
                            Text(AppStringsUz.writeOffTitle),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    // Active payment filter leads the row so it is always
                    // visible and removable at a glance.
                    if (filter.paymentFilter != null) ...[
                      InputChip(
                        label: Text(_paymentLabel(filter.paymentFilter!)),
                        onDeleted: () => unawaited(_clearPaymentFilter()),
                        backgroundColor: AppColors.emeraldBg,
                        side: const BorderSide(color: AppColors.emeraldBorder),
                        labelStyle: const TextStyle(
                          color: AppColors.emeraldInk,
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5,
                        ),
                        deleteIconColor: AppColors.emeraldInk,
                        visualDensity: VisualDensity.compact,
                      ),
                      const SizedBox(width: 8),
                    ],
                    for (final p in SalesPeriod.values) ...[
                      if (p != SalesPeriod.values.first)
                        const SizedBox(width: 8),
                      _periodChip(p, filter),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: localSalesAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Center(child: Text('Xatolik: $err')),
            data: (localSales) {
              if (_loadingRemote && _remoteSales.isEmpty) {
                return ListView(
                  padding: const EdgeInsets.all(12),
                  children: const [
                    AppSkeletonBox(height: 76, radius: AppRadius.lg),
                    SizedBox(height: 10),
                    AppSkeletonBox(height: 76, radius: AppRadius.lg),
                    SizedBox(height: 10),
                    AppSkeletonBox(height: 76, radius: AppRadius.lg),
                  ],
                );
              }

              final merged = _mergeSales(localSales, filter);
              var periodTotal = Decimal.zero;
              var periodCost = Decimal.zero;
              var pendingCount = 0;
              var pendingTotal = Decimal.zero;
              var failedCount = 0;
              var validRevenueCount = 0;
              final byPayment = <String, Decimal>{};
              // Profit is only shown when every valid receipt in the period has a
              // known cost snapshot; otherwise it would silently overstate.
              var allCostsKnown = true;
              for (final s in merged) {
                if (s.syncStatus == 'failed') {
                  failedCount++;
                  continue;
                }
                if (s.isReturned) continue;
                validRevenueCount++;
                periodTotal += s.totalAmount;
                if (s.syncStatus == 'pending') {
                  pendingCount++;
                  pendingTotal += s.totalAmount;
                }
                byPayment[s.paymentType] =
                    (byPayment[s.paymentType] ?? Decimal.zero) + s.totalAmount;
                final cost = s.totalCost;
                if (cost == null) {
                  allCostsKnown = false;
                } else {
                  periodCost += cost;
                }
              }
              periodTotal = DecimalUtils.roundMoney(periodTotal);
              pendingTotal = DecimalUtils.roundMoney(pendingTotal);
              final periodProfit = DecimalUtils.roundMoney(
                periodTotal - periodCost,
              );
              final showProfit =
                  isOwner && allCostsKnown && validRevenueCount > 0;
              final periodLabel =
                  filter.period == SalesPeriod.custom &&
                      filter.customFrom != null &&
                      filter.customTo != null
                  ? '${DateFormat('dd.MM').format(filter.customFrom!)} – ${DateFormat('dd.MM').format(filter.customTo!)}'
                  : filter.period.label;
              final summaryHeader =
                  _isOfflineFallback
                      ? 'Oflayn • ${merged.length} ta chek ($periodLabel)'
                      : (_hasMore
                          ? 'Yuklangan ${merged.length} ta chek summasi ($periodLabel)'
                          : '$periodLabel • ${merged.length} ta chek');
              final paymentBreakdown =
                  filter.paymentFilter == null && byPayment.length >= 2
                  ? byPayment.entries
                        .map(
                          (e) =>
                              '${_paymentLabel(e.key)}: ${DecimalUtils.formatUzs(DecimalUtils.roundMoney(e.value), withSuffix: false)}',
                        )
                        .join(' • ')
                  : null;

              final grouped = <String, List<SaleRecordSummary>>{};
              for (final sale in merged) {
                final key = _dateHeader(sale.soldAt);
                grouped.putIfAbsent(key, () => <SaleRecordSummary>[]).add(sale);
              }
              final entries = grouped.entries.toList(growable: false);

              // Flatten headers, day groups, and sale rows so ListView.builder renders lazily (PERF-05).
              final rows = <Object>[];
              if (_loadingRemote) rows.add(_SalesRowToken.loading);
              if (_isOfflineFallback && _errorText != null) {
                rows.add(_SalesRowToken.offlineBanner);
              }
              if (merged.isNotEmpty) rows.add(_SalesRowToken.summaryCard);
              if (merged.isEmpty) {
                rows.add(_SalesRowToken.emptyState);
              } else {
                for (final group in entries) {
                  var dayTotal = Decimal.zero;
                  for (final sale in group.value) {
                    if (!sale.isReturned && sale.syncStatus != 'failed') {
                      dayTotal += sale.totalAmount;
                    }
                  }
                  rows.add(
                    _SalesDayHeaderRow(
                      label: group.key,
                      count: group.value.length,
                      total: DecimalUtils.roundMoney(dayTotal),
                    ),
                  );
                  rows.addAll(group.value);
                }
              }
              if (_hasMore && !_isOfflineFallback) {
                rows.add(_SalesRowToken.loadMore);
              }

              return RefreshIndicator(
                onRefresh: () => _loadRemote(reset: true),
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
                  itemCount: rows.length,
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    if (row == _SalesRowToken.loading) {
                      return const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: ClipRRect(
                          borderRadius: BorderRadius.all(Radius.circular(4)),
                          child: LinearProgressIndicator(
                            minHeight: 2,
                            color: AppColors.emerald,
                          ),
                        ),
                      );
                    }
                    if (row == _SalesRowToken.offlineBanner) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Tooltip(
                          message: _errorText!,
                          child: const AppAlertBanner(
                            message:
                                'Internet yo\'q — oxirgi saqlangan cheklar ko\'rsatilmoqda',
                            tone: AppAlertTone.warning,
                            icon: Icons.offline_pin_outlined,
                          ),
                        ),
                      );
                    }
                    if (row == _SalesRowToken.summaryCard) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.inkPrimary,
                            borderRadius: BorderRadius.circular(AppRadius.lg),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                summaryHeader,
                                style: const TextStyle(
                                  color: Color(0xFF94A3B8),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  DecimalUtils.formatUzs(periodTotal),
                                  style: AppTypography.tabular(
                                    const TextStyle(
                                      color: Colors.white,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                              if (paymentBreakdown != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  paymentBreakdown,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.tabular(
                                    const TextStyle(
                                      color: Color(0xFFCBD5E1),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                              if (pendingCount > 0 || failedCount > 0) ...[
                                const SizedBox(height: 6),
                                Text(
                                  [
                                    if (pendingCount > 0)
                                      'Kutilmoqda: $pendingCount ta (${DecimalUtils.formatUzs(pendingTotal)})',
                                    if (failedCount > 0)
                                      'Xato: $failedCount ta (tushumga qo\'shilmadi)',
                                  ].join(' • '),
                                  style: AppTypography.tabular(
                                    const TextStyle(
                                      color: Color(0xFFFCD34D),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                              if (showProfit) ...[
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Icon(
                                      periodProfit >= Decimal.zero
                                          ? Icons.trending_up_rounded
                                          : Icons.trending_down_rounded,
                                      size: 14,
                                      color: periodProfit >= Decimal.zero
                                          ? const Color(0xFF6EE7B7)
                                          : const Color(0xFFFCA5A5),
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        periodProfit >= Decimal.zero
                                            ? 'Foyda: +${DecimalUtils.formatUzs(periodProfit)}'
                                            : 'Foyda: ${DecimalUtils.formatUzs(periodProfit)}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.tabular(
                                          TextStyle(
                                            color: periodProfit >= Decimal.zero
                                                ? const Color(0xFF6EE7B7)
                                                : const Color(0xFFFCA5A5),
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    }
                    if (row == _SalesRowToken.emptyState) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 32),
                        child: AppEmptyState(
                          icon: Icons.receipt_long_outlined,
                          title: AppStringsUz.salesHistoryEmpty,
                          subtitle:
                              filter.paymentFilter != null ||
                                  filter.searchQuery.isNotEmpty
                              ? 'Tanlangan filtr bo\'yicha chek topilmadi'
                              : 'Yakunlangan sotuvlar shu yerda ko\'rinadi',
                          actionLabel:
                              filter.paymentFilter != null ||
                                  filter.searchQuery.isNotEmpty
                              ? 'Filtrlarni tozalash'
                              : 'Sotuvga o\'tish',
                          onAction: () {
                            if (filter.paymentFilter != null ||
                                filter.searchQuery.isNotEmpty) {
                              _searchController.clear();
                              ref
                                  .read(salesHistoryFilterProvider.notifier)
                                  .clearFilters();
                              unawaited(_loadRemote(reset: true));
                            } else {
                              context.go('/pos');
                            }
                          },
                        ),
                      );
                    }
                    if (row == _SalesRowToken.loadMore) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: OutlinedButton(
                          onPressed: _loadingMore
                              ? null
                              : () => unawaited(_loadRemote(reset: false)),
                          child: _loadingMore
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Ko\'proq yuklash'),
                        ),
                      );
                    }
                    if (row is _SalesDayHeaderRow) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                row.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.inkSecondary,
                                    ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${row.count} ta • ${DecimalUtils.formatUzs(row.total)}',
                              style: AppTypography.tabular(
                                const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.inkMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    final sale = row as SaleRecordSummary;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AppSurfaceCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        borderColor: sale.isReturned
                            ? AppColors.crimsonBorder
                            : AppColors.border,
                        onTap: () => context.go('/sales/${sale.id}'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    DecimalUtils.formatUzs(sale.totalAmount),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.tabular(
                                      const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16,
                                        color: AppColors.inkPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                StatusPill(
                                  label: _paymentLabel(sale.paymentType),
                                ),
                                const SizedBox(width: 6),
                                _syncStatusIcon(sale.syncStatus),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    [
                                      DateFormat('HH:mm').format(
                                        BusinessClock.toTashkentWallClock(
                                          sale.soldAt,
                                        ),
                                      ),
                                      sale.shortId,
                                      if (sale.cashierName != null)
                                        sale.cashierName!,
                                      if (sale.itemCount != null)
                                        '${sale.itemCount} xil',
                                    ].join(' • '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.inkSecondary,
                                    ),
                                  ),
                                ),
                                if (sale.isReturned) ...[
                                  const SizedBox(width: 8),
                                  const StatusPill(
                                    label: 'Qaytarilgan',
                                    tone: StatusTone.danger,
                                  ),
                                ] else if (sale.hasPartialReturn) ...[
                                  const SizedBox(width: 8),
                                  const StatusPill(
                                    label: 'Qisman',
                                    tone: StatusTone.warning,
                                  ),
                                ],
                              ],
                            ),
                            if (sale.note != null &&
                                sale.note!.trim().isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                'Izoh: ${sale.note!.trim()}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.inkMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

enum _SalesRowToken { loading, offlineBanner, summaryCard, emptyState, loadMore }

class _SalesDayHeaderRow {
  const _SalesDayHeaderRow({
    required this.label,
    required this.count,
    required this.total,
  });

  final String label;
  final int count;
  final Decimal total;
}
