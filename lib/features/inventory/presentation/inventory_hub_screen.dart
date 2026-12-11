import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/daos/product_dao.dart';

final _inventorySearchQueryProvider =
    NotifierProvider<_InventoryQueryNotifier, String>(
      _InventoryQueryNotifier.new,
    );

class _InventoryQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String value) => state = value;
}

final _inventoryProductsProvider =
    StreamProvider<List<ProductWithEffectiveStock>>((ref) {
      final query = ref.watch(_inventorySearchQueryProvider);
      return ref.watch(appDatabaseProvider).productDao.searchActiveProducts(query);
    });

class InventoryHubScreen extends ConsumerWidget {
  const InventoryHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final productsAsync = ref.watch(_inventoryProductsProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => context.go('/owner/inventory/receipt'),
                  icon: const Icon(Icons.add_box_outlined),
                  label: const Text(AppStringsUz.receiptTitle),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => context.go('/owner/inventory/stocktaking'),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('Reviziya'),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: TextField(
            onChanged:
                (val) =>
                    ref
                        .read(_inventorySearchQueryProvider.notifier)
                        .setQuery(val),
            decoration: const InputDecoration(
              hintText: AppStringsUz.searchProductHint,
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: productsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Center(child: Text('Xatolik: $err')),
            data: (products) {
              if (products.isEmpty) {
                return const Center(
                  child: Text('Omborda mahsulotlar topilmadi'),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: products.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final entry = products[index];
                  final p = entry.product;
                  final isNegative = entry.effectiveStock < Decimal.zero;
                  final isLow = entry.effectiveStock <= p.minStock;
                  return Card(
                    child: ListTile(
                      title: Text(
                        p.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Sotuv: ${DecimalUtils.formatUzs(p.sellingPrice)}'
                        '${p.costPrice != null ? ' • Tannarx: ${DecimalUtils.formatUzs(p.costPrice!)}' : ''}',
                      ),
                      trailing: Chip(
                        label: Text(
                          DecimalUtils.formatQty(
                            entry.effectiveStock,
                            unitType: p.unitType,
                          ),
                          style: TextStyle(
                            color:
                                isNegative
                                    ? Colors.red.shade900
                                    : (isLow
                                        ? Colors.amber.shade900
                                        : Colors.green.shade900),
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                        backgroundColor:
                            isNegative
                                ? Colors.red.shade50
                                : (isLow
                                    ? Colors.amber.shade50
                                    : Colors.green.shade50),
                      ),
                      onTap:
                          () => context.go(
                            '/owner/inventory/stocktaking?productId=${p.id}',
                          ),
                    ),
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
