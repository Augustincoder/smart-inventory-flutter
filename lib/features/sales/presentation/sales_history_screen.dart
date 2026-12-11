import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/local/app_database.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../pos/domain/pos_models.dart';
import 'sales_controller.dart';

class SalesHistoryScreen extends ConsumerStatefulWidget {
  const SalesHistoryScreen({super.key});

  @override
  ConsumerState<SalesHistoryScreen> createState() => _SalesHistoryScreenState();
}

class _SalesHistoryScreenState extends ConsumerState<SalesHistoryScreen> {
  String? _paymentFilter;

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
  Widget build(BuildContext context) {
    final salesAsync = ref.watch(recentSalesProvider);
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
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    ChoiceChip(
                      label: const Text('Barchasi'),
                      selected: _paymentFilter == null,
                      onSelected: (_) => setState(() => _paymentFilter = null),
                    ),
                    ...PaymentType.values.map(
                      (p) => Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: ChoiceChip(
                          label: Text(p.labelUz),
                          selected: _paymentFilter == p.value,
                          onSelected:
                              (_) => setState(() => _paymentFilter = p.value),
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
          child: salesAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Center(child: Text('Xatolik: $err')),
            data: (sales) {
              final filtered =
                  _paymentFilter == null
                      ? sales
                      : sales
                          .where((s) => s.paymentType == _paymentFilter)
                          .toList(growable: false);

              if (filtered.isEmpty) {
                return AppEmptyState(
                  icon: Icons.receipt_long_outlined,
                  title: AppStringsUz.salesHistoryEmpty,
                  subtitle:
                      _paymentFilter == null
                          ? 'Yakunlangan sotuvlar shu yerda ko\'rinadi'
                          : 'Tanlangan to\'lov turi bo\'yicha chek topilmadi',
                  actionLabel:
                      _paymentFilter == null
                          ? AppStringsUz.writeOffTitle
                          : 'Filtrlarni tozalash',
                  onAction: () {
                    if (_paymentFilter != null) {
                      setState(() => _paymentFilter = null);
                    } else {
                      context.go('/sales/write-off');
                    }
                  },
                );
              }

              final grouped = <String, List<LocalSale>>{};
              for (final sale in filtered) {
                final key = _dateHeader(sale.soldAt);
                grouped.putIfAbsent(key, () => <LocalSale>[]).add(sale);
              }

              final entries = grouped.entries.toList(growable: false);
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                itemCount: entries.length,
                itemBuilder: (context, groupIndex) {
                  final group = entries[groupIndex];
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
                              style: Theme.of(context).textTheme.titleSmall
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
