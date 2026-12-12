import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/catalog_providers.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../../sync/sync_engine.dart';
import '../../scanner/presentation/android_camera_scanner.dart';

final _catalogProductsProvider =
    StreamProvider.autoDispose<List<ProductWithEffectiveStock>>((ref) {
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
    final categoriesAsync = ref.watch(activeCategoriesProvider);
    final productsAsync = ref.watch(_catalogProductsProvider);

    return Column(
      children: [
        Container(
          color: AppColors.surface,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => context.go('/owner/products/new'),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text(AppStringsUz.newProductButton),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => context.go('/owner/inventory/receipt'),
                    icon: const Icon(Icons.add_box_outlined, size: 18),
                    label: const Text('Kirim'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => context.go('/owner/inventory/stocktaking'),
                    icon: const Icon(Icons.fact_check_outlined, size: 18),
                    label: const Text('Reviziya'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      onChanged: (val) => setState(() => _query = val),
                      decoration: InputDecoration(
                        hintText: AppStringsUz.searchProductHint,
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon:
                            _query.isEmpty
                                ? null
                                : IconButton(
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _query = '');
                                  },
                                  icon: const Icon(Icons.clear_rounded),
                                ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: AppStringsUz.scannerOpen,
                    onPressed: _scanProduct,
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 38,
                child: ListView(
                  scrollDirection: Axis.horizontal,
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
                      onSelected:
                          (val) => setState(() => _onlyNegativeStock = val),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('Barchasi'),
                      selected: _selectedCategoryId == null,
                      onSelected:
                          (_) => setState(() => _selectedCategoryId = null),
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
                                    (_) => setState(
                                      () => _selectedCategoryId = c.id,
                                    ),
                              ),
                            ),
                          ),
                      loading: () => const <Widget>[],
                      error: (_, _) => const <Widget>[],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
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

              final hasActiveFilter =
                  q.isNotEmpty ||
                  _selectedCategoryId != null ||
                  _onlyLowStock ||
                  _onlyNegativeStock;

              if (filtered.isEmpty) {
                return AppEmptyState(
                  icon: Icons.inventory_2_outlined,
                  title: 'Mos mahsulotlar topilmadi',
                  subtitle: 'Filtrlarni tozalang yoki yangi tovar qo\'shing',
                  actionLabel:
                      hasActiveFilter
                          ? 'Filtrlarni tozalash'
                          : AppStringsUz.newProductButton,
                  onAction: () {
                    if (hasActiveFilter) {
                      _searchController.clear();
                      setState(() {
                        _query = '';
                        _selectedCategoryId = null;
                        _onlyLowStock = false;
                        _onlyNegativeStock = false;
                      });
                    } else {
                      context.go('/owner/products/new');
                    }
                  },
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(
                      '${filtered.length} ta tovar',
                      style: AppTypography.tabular(
                        const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.inkMuted,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh:
                          () =>
                              ref
                                  .read(syncEngineProvider.notifier)
                                  .forceFullSync(),
                      child: ListView.separated(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                  final entry = filtered[index];
                  final p = entry.product;
                  final isNegative = entry.effectiveStock < Decimal.zero;
                  final isLow = entry.effectiveStock <= p.minStock;
                  final tone =
                      isNegative
                          ? StatusTone.danger
                          : (isLow ? StatusTone.warning : StatusTone.success);

                  return AppSurfaceCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    onTap: () => context.go('/owner/products/${p.id}/edit'),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.inkPrimary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Sotuv: ${DecimalUtils.formatUzs(p.sellingPrice)}'
                                '${p.costPrice != null ? ' • Tannarx: ${DecimalUtils.formatUzs(p.costPrice!)}' : ''}',
                                style: AppTypography.tabular(
                                  const TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.inkSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusPill(
                          label: DecimalUtils.formatQty(
                            entry.effectiveStock,
                            unitType: p.unitType,
                          ),
                          tone: tone,
                        ),
                      ],
                    ),
                  );
                },
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
