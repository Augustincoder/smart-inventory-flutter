import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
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

  StatusPill _syncStatusPill(String status) {
    return switch (status) {
      'synced' => const StatusPill(
        label: AppStringsUz.syncedAll,
        tone: StatusTone.success,
      ),
      'failed' => const StatusPill(
        label: AppStringsUz.statusFailed,
        tone: StatusTone.danger,
      ),
      _ => const StatusPill(
        label: AppStringsUz.statusPending,
        tone: StatusTone.warning,
      ),
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final salesAsync = ref.watch(recentSalesProvider);

    return Column(
      children: [
        Container(
          color: AppColors.surface,
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(
            children: [
              Text(
                AppStringsUz.tabHistory,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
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
        ),
        const Divider(height: 1),
        Expanded(
          child: salesAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Center(child: Text('Xatolik: $err')),
            data: (sales) {
              if (sales.isEmpty) {
                return AppEmptyState(
                  icon: Icons.receipt_long_outlined,
                  title: AppStringsUz.salesHistoryEmpty,
                  subtitle: 'Yakunlangan sotuvlar shu yerda ko\'rinadi',
                  actionLabel: AppStringsUz.writeOffTitle,
                  onAction: () => context.go('/sales/write-off'),
                );
              }

              final grouped = <String, List<LocalSale>>{};
              for (final sale in sales) {
                final key = _dateHeader(sale.soldAt);
                grouped.putIfAbsent(key, () => <LocalSale>[]).add(sale);
              }

              final entries = grouped.entries.toList(growable: false);
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                itemCount: entries.length,
                itemBuilder: (context, groupIndex) {
                  final group = entries[groupIndex];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 8,
                        ),
                        child: Text(
                          group.key,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppColors.inkSecondary,
                              ),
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
                            child: Row(
                              children: [
                                Expanded(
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
                                                fontSize: 15.5,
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
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${DateFormat('HH:mm').format(sale.soldAt.toLocal())}'
                                        '${sale.note != null ? ' • ${sale.note}' : ''}',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: AppColors.inkMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                _syncStatusPill(sale.syncStatus),
                              ],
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
