import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../data/local/app_database.dart';
import '../../pos/domain/pos_models.dart';
import 'sales_controller.dart';

class SalesHistoryScreen extends ConsumerWidget {
  const SalesHistoryScreen({super.key});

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final salesAsync = ref.watch(recentSalesProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Text(
                AppStringsUz.tabHistory,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              FilledButton.tonalIcon(
                onPressed: () => context.go('/sales/write-off'),
                icon: const Icon(Icons.remove_shopping_cart_outlined),
                label: const Text(AppStringsUz.writeOffTitle),
              ),
            ],
          ),
        ),
        Expanded(
          child: salesAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Center(child: Text('Xatolik: $err')),
            data: (sales) {
              if (sales.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.receipt_long_outlined,
                          size: 56,
                          color: Colors.grey.shade400,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          AppStringsUz.salesHistoryEmpty,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(color: Colors.grey.shade600),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final grouped = <String, List<LocalSale>>{};
              for (final sale in sales) {
                final key = _dateHeader(sale.soldAt);
                grouped.putIfAbsent(key, () => <LocalSale>[]).add(sale);
              }

              final entries = grouped.entries.toList(growable: false);
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                itemCount: entries.length,
                itemBuilder: (context, groupIndex) {
                  final group = entries[groupIndex];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          group.key,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: Colors.grey.shade700,
                              ),
                        ),
                      ),
                      ...group.value.map(
                        (sale) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Card(
                            child: ListTile(
                              onTap: () => context.go('/sales/${sale.id}'),
                              title: Row(
                                children: [
                                  Text(
                                    DecimalUtils.formatUzs(sale.totalAmount),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Chip(
                                    label: Text(
                                      _paymentLabel(sale.paymentType),
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ],
                              ),
                              subtitle: Text(
                                '${DateFormat('HH:mm').format(sale.soldAt.toLocal())}'
                                '${sale.note != null ? ' • ${sale.note}' : ''}',
                              ),
                              trailing: _SyncStatusChip(status: sale.syncStatus),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SyncStatusChip extends StatelessWidget {
  const _SyncStatusChip({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, bg, fg) = switch (status) {
      'synced' => (
        AppStringsUz.syncedAll,
        Colors.green.shade50,
        Colors.green.shade900,
      ),
      'failed' => (
        AppStringsUz.statusFailed,
        Colors.red.shade50,
        Colors.red.shade900,
      ),
      _ => (
        AppStringsUz.statusPending,
        Colors.amber.shade50,
        Colors.amber.shade900,
      ),
    };

    return Chip(
      label: Text(label, style: TextStyle(color: fg, fontSize: 11)),
      backgroundColor: bg,
      visualDensity: VisualDensity.compact,
    );
  }
}
