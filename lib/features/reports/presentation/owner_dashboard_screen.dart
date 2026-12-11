import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/decimal_utils.dart';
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

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          SizedBox(
            height: 42,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _DashboardPeriod.values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final p = _DashboardPeriod.values[index];
                return ChoiceChip(
                  label: Text(p.label),
                  selected: _period == p,
                  onSelected: (_) => unawaited(_selectPeriod(p)),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => context.go('/owner/inventory/receipt'),
                  icon: const Icon(Icons.add_box_outlined),
                  label: const Text('Kirim'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => context.go('/owner/inventory/stocktaking'),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('Reviziya'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => context.go('/owner/users'),
                  icon: const Icon(Icons.people_outline_rounded),
                  label: const Text('Xodimlar'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading && _report == null)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_errorText != null && _report == null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Text(_errorText!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _load,
                      child: const Text(AppStringsUz.retryEvent),
                    ),
                  ],
                ),
              ),
            )
          else if (_report != null) ...[
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.75,
              children: [
                _KpiCard(
                  title: AppStringsUz.totalRevenueLabel,
                  value: DecimalUtils.formatUzs(_report!.totalRevenue),
                  color: Colors.teal.shade700,
                ),
                _KpiCard(
                  title: AppStringsUz.totalCostLabel,
                  value: DecimalUtils.formatUzs(_report!.totalCost),
                  color: Colors.blueGrey.shade700,
                ),
                _KpiCard(
                  title: AppStringsUz.grossProfitLabel,
                  value: DecimalUtils.formatUzs(_report!.grossProfit),
                  color: Colors.green.shade700,
                ),
                _KpiCard(
                  title: AppStringsUz.salesCountLabel,
                  value: '${_report!.salesCount} ta',
                  color: Colors.indigo.shade700,
                ),
              ],
            ),
            if (_report!.paymentBreakdown.isNotEmpty) ...[
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppStringsUz.paymentTypeLabel,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ..._report!.paymentBreakdown.entries.map(
                        (e) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(_paymentLabel(e.key)),
                              Text(
                                DecimalUtils.formatUzs(e.value),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (_report!.negativeStockProducts.isNotEmpty) ...[
              const SizedBox(height: 12),
              Card(
                color: Colors.red.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppStringsUz.negativeStockTitle,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: Colors.red.shade900,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ..._report!.negativeStockProducts.map(
                        (item) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(item.name),
                          trailing: Text(
                            DecimalUtils.formatQty(
                              item.currentStock,
                              unitType: item.unitType,
                            ),
                            style: TextStyle(
                              color: Colors.red.shade900,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onTap:
                              () => context.go(
                                '/owner/inventory/stocktaking?productId=${item.productId}',
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (_report!.top10Products.isNotEmpty) ...[
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppStringsUz.top10ProductsTitle,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ..._report!.top10Products.map(
                        (item) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            item.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            'Sotildi: ${DecimalUtils.formatQty(item.totalQtySold, unitType: item.unitType)} • '
                            'Tushum: ${DecimalUtils.formatUzs(item.totalRevenue)}',
                          ),
                          trailing: Text(
                            '+${DecimalUtils.formatUzs(item.grossProfit)}',
                            style: TextStyle(
                              color: Colors.green.shade800,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.title,
    required this.value,
    required this.color,
  });

  final String title;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Colors.grey.shade700,
              ),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
