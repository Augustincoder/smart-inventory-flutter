import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../scanner/presentation/android_camera_scanner.dart';

final _catalogCategoriesProvider = StreamProvider<List<LocalCategory>>((ref) {
  return ref.watch(appDatabaseProvider).productDao.watchActiveCategories();
});

final _catalogProductsProvider =
    StreamProvider<List<ProductWithEffectiveStock>>((ref) {
      return ref.watch(appDatabaseProvider).productDao.watchActiveProducts();
    });

class ProductCatalogScreen extends ConsumerStatefulWidget {
  const ProductCatalogScreen({super.key});

  @override
  ConsumerState<ProductCatalogScreen> createState() =>
      _ProductCatalogScreenState();
}

class _ProductCatalogScreenState extends ConsumerState<ProductCatalogScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  String? _selectedCategoryId;
  bool _onlyLowStock = false;
  bool _onlyNegativeStock = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _scanProduct() async {
    final code = await showSingleBarcodeScannerSheet(context);
    if (code == null || !mounted) return;
    final found = await ref.read(appDatabaseProvider).productDao.findByCode(code);
    if (!mounted) return;
    if (found != null) {
      context.go('/owner/products/${found.product.id}/edit');
      return;
    }

    final createNew = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text(AppStringsUz.scannerProductNotFound),
        content: Text(
          '"$code" shtrix-kodli mahsulot topilmadi. Yangi tovar qo\'shasizmi?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text(AppStringsUz.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text(AppStringsUz.newProductButton),
          ),
        ],
      ),
    );
    if (createNew == true && mounted) {
      context.go('/owner/products/new?barcode=${Uri.encodeComponent(code)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(_catalogCategoriesProvider);
    final productsAsync = ref.watch(_catalogProductsProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => context.go('/owner/products/new'),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text(AppStringsUz.newProductButton),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => context.go('/owner/inventory/receipt'),
                    icon: const Icon(Icons.add_box_outlined),
                    label: const Text('Kirim'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => context.go('/owner/inventory/stocktaking'),
                    icon: const Icon(Icons.fact_check_outlined),
                    label: const Text('Reviziya'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      onChanged: (val) => setState(() => _query = val),
                      decoration: const InputDecoration(
                        hintText: AppStringsUz.searchProductHint,
                        prefixIcon: Icon(Icons.search_rounded),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: _scanProduct,
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: const Text(AppStringsUz.scannerOpen),
                  ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              FilterChip(
                label: const Text(AppStringsUz.filterLowStock),
                selected: _onlyLowStock,
                onSelected: (val) => setState(() => _onlyLowStock = val),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text(AppStringsUz.filterNegativeStock),
                selected: _onlyNegativeStock,
                onSelected: (val) => setState(() => _onlyNegativeStock = val),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Barchasi'),
                selected: _selectedCategoryId == null,
                onSelected: (_) => setState(() => _selectedCategoryId = null),
              ),
              ...categoriesAsync.when(
                data:
                    (cats) => cats.map(
                      (c) => Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: ChoiceChip(
                          label: Text(c.name),
                          selected: _selectedCategoryId == c.id,
                          onSelected:
                              (_) => setState(() => _selectedCategoryId = c.id),
                        ),
                      ),
                    ),
                loading: () => const <Widget>[],
                error: (_, _) => const <Widget>[],
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: productsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Center(child: Text('Xatolik: $err')),
            data: (allProducts) {
              final q = _query.trim().toLowerCase();
              final filtered = allProducts
                  .where((entry) {
                    final p = entry.product;
                    if (_selectedCategoryId != null &&
                        p.categoryId != _selectedCategoryId) {
                      return false;
                    }
                    if (_onlyLowStock && entry.effectiveStock > p.minStock) {
                      return false;
                    }
                    if (_onlyNegativeStock &&
                        entry.effectiveStock >= Decimal.zero) {
                      return false;
                    }
                    if (q.isNotEmpty) {
                      final matchName = p.name.toLowerCase().contains(q);
                      final matchBarcode =
                          p.barcode?.toLowerCase().contains(q) ?? false;
                      final matchShort =
                          p.shortCode?.toLowerCase().contains(q) ?? false;
                      return matchName || matchBarcode || matchShort;
                    }
                    return true;
                  })
                  .toList(growable: false);

              if (filtered.isEmpty) {
                return const Center(
                  child: Text('Mos mahsulotlar topilmadi'),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: filtered.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final entry = filtered[index];
                  final p = entry.product;
                  final isNegative = entry.effectiveStock < Decimal.zero;
                  final isLow = entry.effectiveStock <= p.minStock;
                  return Card(
                    child: ListTile(
                      onTap: () => context.go('/owner/products/${p.id}/edit'),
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
