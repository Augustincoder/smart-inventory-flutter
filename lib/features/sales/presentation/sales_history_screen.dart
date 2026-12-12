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
import '../../../data/local/app_database.dart';
import '../../../data/remote/sales_api.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../pos/domain/pos_models.dart';
import 'sales_controller.dart';

enum _SalesPeriod {
  today('Bugun'),
  yesterday('Kecha'),
  days7('7 kun'),
  days30('30 kun'),
  custom('Ixtiyoriy');

  const _SalesPeriod(this.label);
  final String label;
}

class SalesHistoryScreen extends ConsumerStatefulWidget {
  const SalesHistoryScreen({
    this.initialPayment,
    this.initialPeriod,
    super.key,
  });

  final String? initialPayment;
  final String? initialPeriod;

  @override
  ConsumerState<SalesHistoryScreen> createState() => _SalesHistoryScreenState();
}

class _SalesHistoryScreenState extends ConsumerState<SalesHistoryScreen> {
  static const int _pageSize = 50;

  final _searchController = TextEditingController();
  Timer? _searchDebounce;

  _SalesPeriod _period = _SalesPeriod.today;
  DateTimeRange? _customRange;
  String? _paymentFilter;
  String _searchQuery = '';

  bool _loadingRemote = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _isOfflineFallback = false;
  String? _errorText;
  List<SaleRecordSummary> _remoteSales = <SaleRecordSummary>[];

  _SalesPeriod _parsePeriod(String? raw) {
    for (final p in _SalesPeriod.values) {
      if (p.name == raw) return p;
    }
    return _SalesPeriod.today;
  }

  @override
  void initState() {
    super.initState();
    _paymentFilter =
        widget.initialPayment != null && widget.initialPayment!.isNotEmpty
            ? widget.initialPayment
            : null;
    _period = _parsePeriod(widget.initialPeriod);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_loadRemote(reset: true));
    });
  }

  @override
  void didUpdateWidget(covariant SalesHistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialPayment != widget.initialPayment ||
        oldWidget.initialPeriod != widget.initialPeriod) {
      setState(() {
        _paymentFilter =
            widget.initialPayment != null && widget.initialPayment!.isNotEmpty
                ? widget.initialPayment
                : null;
        _period = _parsePeriod(widget.initialPeriod);
      });
      unawaited(_loadRemote(reset: true));
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  (DateTime, DateTime) _resolveRange() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return switch (_period) {
      _SalesPeriod.today => (today, today),
      _SalesPeriod.yesterday => (
        today.subtract(const Duration(days: 1)),
        today.subtract(const Duration(days: 1)),
      ),
      _SalesPeriod.days7 => (
        today.subtract(const Duration(days: 6)),
        today,
      ),
      _SalesPeriod.days30 => (
        today.subtract(const Duration(days: 29)),
        today,
      ),
      _SalesPeriod.custom => (
        _customRange?.start ?? today,
        _customRange?.end ?? today,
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

    final (from, to) = _resolveRange();
    final offset = reset ? 0 : _remoteSales.length;

    try {
      final rows = await ref
          .read(salesApiProvider)
          .listSales(
            dateFrom: from,
            dateTo: to,
            paymentType: _paymentFilter,
            search: _searchQuery,
            limit: _pageSize,
            offset: offset,
          );
      if (!mounted) return;
      final mapped = rows
          .map(SaleRecordSummary.fromRemote)
          .toList(growable: false);
      setState(() {
        _remoteSales = reset ? mapped : [..._remoteSales, ...mapped];
        _hasMore = rows.length >= _pageSize;
        _isOfflineFallback = false;
        _loadingRemote = false;
        _loadingMore = false;
        _errorText = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isOfflineFallback = true;
        _errorText = e.message;
        _loadingRemote = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isOfflineFallback = true;
        _errorText = AppStringsUz.networkError;
        _loadingRemote = false;
        _loadingMore = false;
      });
    }
  }

  Future<void> _selectPeriod(_SalesPeriod period) async {
    if (period == _SalesPeriod.custom) {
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
    await _loadRemote(reset: true);
  }

  void _onSearchChanged(String val) {
    setState(() => _searchQuery = val);
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) unawaited(_loadRemote(reset: true));
    });
  }

  String _dateHeader(DateTime utc) {
    final local = utc.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(local.year, local.month, local.day);
    if (target == today) return AppStringsUz.todayLabel;
    if (target == today.subtract(const Duration(days: 1))) {
      return AppStringsUz.yesterdayLabel;
    }
    return DateFormat('dd.MM.yyyy').format(local);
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
          Icons.done_all_rounded,
          size: 16,
          color: AppColors.emerald,
        ),
      ),
      'failed' => const StatusPill(
        label: 'Xato',
        tone: StatusTone.danger,
      ),
      _ => const Tooltip(
        message: 'Kutilmoqda',
        child: Icon(
          Icons.schedule_rounded,
          size: 16,
          color: AppColors.amber,
        ),
      ),
    };
  }

  List<SaleRecordSummary> _mergeSales(List<LocalSale> localSales) {
    final (from, to) = _resolveRange();
    final startLocal = DateTime(from.year, from.month, from.day);
    final endLocal = DateTime(to.year, to.month, to.day, 23, 59, 59, 999);
    final q = _searchQuery.trim().toLowerCase();

    bool matchesLocalFilter(LocalSale s) {
      if (_paymentFilter != null && s.paymentType != _paymentFilter) {
        return false;
      }
      final localTime = s.soldAt.toLocal();
      if (localTime.isBefore(startLocal) || localTime.isAfter(endLocal)) {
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
          .map((s) => SaleRecordSummary.fromLocal(s))
          .toList(growable: false);
    }

    final remoteIds = _remoteSales.map((r) => r.id).toSet();
    final pendingLocal = localSales
        .where(
          (s) =>
              (s.syncStatus == 'pending' || s.syncStatus == 'failed') &&
              !remoteIds.contains(s.id) &&
              matchesLocalFilter(s),
        )
        .map((s) => SaleRecordSummary.fromLocal(s))
        .toList(growable: false);

    return [...pendingLocal, ..._remoteSales];
  }

  @override
  Widget build(BuildContext context) {
    final localSalesAsync = ref.watch(recentSalesProvider);
    final isOwner =
        ref.watch(authControllerProvider).user?.role == UserRole.owner;

    return Column(
      children: [
        Container(
          color: AppColors.surface,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            children: [
              Row(
                children: [
                  if (isOwner)
                    IconButton(
                      onPressed: () => context.go('/pos'),
                      icon: const Icon(Icons.arrow_back_rounded),
                    )
                  else
                    const SizedBox(width: 4),
                  Text(
                    AppStringsUz.tabHistory,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: () => context.go('/debts'),
                    icon: const Icon(
                      Icons.menu_book_outlined,
                      size: 18,
                    ),
                    label: const Text('Nasiya'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => context.go('/sales/write-off'),
                    icon: const Icon(
                      Icons.remove_shopping_cart_outlined,
                      size: 18,
                    ),
                    label: const Text(AppStringsUz.writeOffTitle),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _SalesPeriod.values.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, idx) {
                    final p = _SalesPeriod.values[idx];
                    final selected = _period == p;
                    final label =
                        p == _SalesPeriod.custom && _customRange != null
                            ? '${DateFormat('dd.MM').format(_customRange!.start)} – ${DateFormat('dd.MM').format(_customRange!.end)}'
                            : p.label;
                    return ChoiceChip(
                      label: Text(label),
                      selected: selected,
                      showCheckmark: false,
                      selectedColor: AppColors.brandSlate,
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
              const SizedBox(height: 8),
              TextField(
                controller: _searchController,
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  hintText: 'Mijoz ismi, izoh yoki chek #...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon:
                      _searchQuery.isEmpty
                          ? null
                          : IconButton(
                            onPressed: () {
                              _searchController.clear();
                              _onSearchChanged('');
                            },
                            icon: const Icon(Icons.clear_rounded),
                          ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    ChoiceChip(
                      label: const Text('Barchasi'),
                      selected: _paymentFilter == null,
                      onSelected: (_) {
                        setState(() => _paymentFilter = null);
                        unawaited(_loadRemote(reset: true));
                      },
                    ),
                    ...PaymentType.values.map(
                      (p) => Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: ChoiceChip(
                          label: Text(p.labelUz),
                          selected: _paymentFilter == p.value,
                          onSelected: (_) {
                            setState(() => _paymentFilter = p.value);
                            unawaited(_loadRemote(reset: true));
                          },
                        ),
                      ),
                    ),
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

              final merged = _mergeSales(localSales);
              var periodTotal = Decimal.zero;
              var periodCost = Decimal.zero;
              var hasAnyCost = false;
              for (final s in merged) {
                periodTotal += s.totalAmount;
                if (s.totalCost != null) {
                  periodCost += s.totalCost!;
                  hasAnyCost = true;
                }
              }
              periodTotal = DecimalUtils.roundMoney(periodTotal);
              final periodProfit = DecimalUtils.roundMoney(
                periodTotal - periodCost,
              );

              final grouped = <String, List<SaleRecordSummary>>{};
              for (final sale in merged) {
                final key = _dateHeader(sale.soldAt);
                grouped.putIfAbsent(key, () => <SaleRecordSummary>[]).add(sale);
              }
              final entries = grouped.entries.toList(growable: false);

              return RefreshIndicator(
                onRefresh: () => _loadRemote(reset: true),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
                  children: [
                    if (_loadingRemote) ...[
                      const ClipRRect(
                        borderRadius: BorderRadius.all(Radius.circular(4)),
                        child: LinearProgressIndicator(
                          minHeight: 2,
                          color: AppColors.emerald,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (_isOfflineFallback && _errorText != null) ...[
                      AppAlertBanner(
                        message:
                            'Lokal cheklar ko\'rsatilmoqda (${_errorText!})',
                        tone: AppAlertTone.warning,
                        icon: Icons.offline_pin_outlined,
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (merged.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.inkPrimary,
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${merged.length} ta chek',
                                    style: const TextStyle(
                                      color: Color(0xFF94A3B8),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    DecimalUtils.formatUzs(periodTotal),
                                    style: AppTypography.tabular(
                                      const TextStyle(
                                        color: Colors.white,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isOwner && hasAnyCost)
                              StatusPill(
                                label:
                                    'Foyda: +${DecimalUtils.formatUzs(periodProfit)}',
                                tone: StatusTone.success,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (merged.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 32),
                        child: AppEmptyState(
                          icon: Icons.receipt_long_outlined,
                          title: AppStringsUz.salesHistoryEmpty,
                          subtitle:
                              _paymentFilter != null || _searchQuery.isNotEmpty
                                  ? 'Tanlangan filtr bo\'yicha chek topilmadi'
                                  : 'Yakunlangan sotuvlar shu yerda ko\'rinadi',
                          actionLabel:
                              _paymentFilter != null || _searchQuery.isNotEmpty
                                  ? 'Filtrlarni tozalash'
                                  : AppStringsUz.writeOffTitle,
                          onAction: () {
                            if (_paymentFilter != null ||
                                _searchQuery.isNotEmpty) {
                              _searchController.clear();
                              setState(() {
                                _paymentFilter = null;
                                _searchQuery = '';
                              });
                              unawaited(_loadRemote(reset: true));
                            } else {
                              context.go('/sales/write-off');
                            }
                          },
                        ),
                      )
                    else
                      ...entries.map((group) {
                        var dayTotal = Decimal.zero;
                        for (final sale in group.value) {
                          dayTotal += sale.totalAmount;
                        }
                        dayTotal = DecimalUtils.roundMoney(dayTotal);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  Text(
                                    group.key,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.inkSecondary,
                                        ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    '${group.value.length} ta • ${DecimalUtils.formatUzs(dayTotal)}',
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
                            ),
                            ...group.value.map(
                              (sale) => Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: AppSurfaceCard(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  onTap: () => context.go('/sales/${sale.id}'),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            DecimalUtils.formatUzs(
                                              sale.totalAmount,
                                            ),
                                            style: AppTypography.tabular(
                                              const TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 16,
                                                color: AppColors.inkPrimary,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          StatusPill(
                                            label: _paymentLabel(
                                              sale.paymentType,
                                            ),
                                          ),
                                          const Spacer(),
                                          if (sale.isReturned)
                                            const Padding(
                                              padding: EdgeInsets.only(
                                                right: 6,
                                              ),
                                              child: StatusPill(
                                                label: 'Qaytarilgan',
                                                tone: StatusTone.danger,
                                              ),
                                            )
                                          else if (sale.hasPartialReturn)
                                            const Padding(
                                              padding: EdgeInsets.only(
                                                right: 6,
                                              ),
                                              child: StatusPill(
                                                label: 'Qisman',
                                                tone: StatusTone.warning,
                                              ),
                                            ),
                                          _syncStatusIcon(sale.syncStatus),
                                        ],
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        [
                                          sale.shortId,
                                          DateFormat(
                                            'HH:mm',
                                          ).format(sale.soldAt.toLocal()),
                                          if (sale.cashierName != null)
                                            sale.cashierName!,
                                          if (sale.itemCount != null)
                                            '${sale.itemCount} xil',
                                          if (sale.note != null &&
                                              sale.note!.isNotEmpty)
                                            sale.note!,
                                        ].join(' • '),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: AppColors.inkSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      }),
                    if (_hasMore && !_isOfflineFallback) ...[
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed:
                            _loadingMore
                                ? null
                                : () => unawaited(_loadRemote(reset: false)),
                        child:
                            _loadingMore
                                ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                                : const Text('Ko\'proq yuklash'),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
