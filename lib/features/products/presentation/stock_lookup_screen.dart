import 'dart:async';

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
import '../../pos/presentation/dumb_scale_sheet.dart';
import '../../pos/presentation/pos_controller.dart';
import '../../scanner/presentation/android_camera_scanner.dart';

final _stockLookupProductsProvider =
    StreamProvider.autoDispose<List<ProductWithEffectiveStock>>((ref) {
      return ref.watch(appDatabaseProvider).productDao.watchActiveProducts();
    });

enum _StockFilter { all, low, negative, zero }

class StockLookupScreen extends ConsumerStatefulWidget {
  const StockLookupScreen({super.key});

  @override
  ConsumerState<StockLookupScreen> createState() => _StockLookupScreenState();
}

class _StockLookupScreenState extends ConsumerState<StockLookupScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  String? _selectedCategoryId;
  _StockFilter _filter = _StockFilter.all;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _scanProduct() async {
    final code = await showSingleBarcodeScannerSheet(context);
    if (code == null || !mounted) return;
    _searchController.text = code;
    setState(() {
      _query = code;
      _filter = _StockFilter.all;
      _selectedCategoryId = null;
    });
  }

  Future<void> _addToPosCart(ProductWithEffectiveStock entry) async {
    if (entry.product.unitType == 'kg') {
      final result = await showDumbScaleSheet(context, entry);
      if (result != null && mounted) {
        ref
            .read(posControllerProvider.notifier)
            .addWeightedProduct(
              entry,
              quantity: result.quantity,
              lineTotal: result.lineTotal,
              enteredByPrice: result.enteredByPrice,
            );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Savatga qo'shildi: ${entry.product.name}"),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      return;
    }

    ref.read(posControllerProvider.notifier).addUnitProduct(entry);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Savatga qo'shildi: ${entry.product.name}"),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  String? _packBreakdownLabel(LocalProduct p, Decimal effectiveStock) {
    if (p.packageQty <= Decimal.one || effectiveStock < p.packageQty) {
      return null;
    }
    final packs = (effectiveStock / p.packageQty).toBigInt();
    final remainder = DecimalUtils.roundQty(
      effectiveStock - (Decimal.fromBigInt(packs) * p.packageQty),
    );
    final packName =
        (p.packageName != null && p.packageName!.trim().isNotEmpty)
            ? p.packageName!.trim()
            : 'qadoq';
    if (remainder == Decimal.zero) {
      return '$packs $packName';
    }
    return '$packs $packName + ${DecimalUtils.formatQty(remainder, unitType: p.unitType)}';
  }

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(activeCategoriesProvider);
    final productsAsync = ref.watch(_stockLookupProductsProvider);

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
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () => context.go('/inventory/receipt'),
                    icon: const Icon(Icons.add_box_outlined, size: 18),
                    label: const Text('Kirim'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    ChoiceChip(
                      label: const Text('Barchasi'),
                      selected: _filter == _StockFilter.all,
                      onSelected:
                          (_) => setState(() => _filter = _StockFilter.all),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('Kam qolgan'),
                      selected: _filter == _StockFilter.low,
                      onSelected:
                          (_) => setState(() => _filter = _StockFilter.low),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('Manfiy'),
                      selected: _filter == _StockFilter.negative,
                      onSelected:
                          (_) =>
                              setState(() => _filter = _StockFilter.negative),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('Tugagan (0)'),
                      selected: _filter == _StockFilter.zero,
                      onSelected:
                          (_) => setState(() => _filter = _StockFilter.zero),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('Barcha toifa'),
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
              final lowCount =
                  allProducts
                      .where((e) => e.effectiveStock <= e.product.minStock)
                      .length;
              final filtered = allProducts
                  .where((entry) {
                    final p = entry.product;
                    if (_selectedCategoryId != null &&
                        p.categoryId != _selectedCategoryId) {
                      return false;
                    }
                    switch (_filter) {
                      case _StockFilter.all:
                        break;
                      case _StockFilter.low:
                        if (entry.effectiveStock > p.minStock) return false;
                      case _StockFilter.negative:
                        if (entry.effectiveStock >= Decimal.zero) return false;
                      case _StockFilter.zero:
                        if (entry.effectiveStock != Decimal.zero) return false;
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
                  _filter != _StockFilter.all;

              return RefreshIndicator(
                onRefresh:
                    () => ref.read(syncEngineProvider.notifier).forceFullSync(),
                child:
                    filtered.isEmpty
                        ? ListView(
                          padding: const EdgeInsets.all(24),
                          children: [
                            AppEmptyState(
                              icon: Icons.inventory_2_outlined,
                              title: 'Mos mahsulotlar topilmadi',
                              subtitle:
                                  hasActiveFilter
                                      ? 'Filtrlarni tozalab ko\'ring'
                                      : 'Sinxronlash uchun pastga torting',
                              actionLabel:
                                  hasActiveFilter
                                      ? 'Filtrlarni tozalash'
                                      : null,
                              onAction:
                                  hasActiveFilter
                                      ? () {
                                        _searchController.clear();
                                        setState(() {
                                          _query = '';
                                          _selectedCategoryId = null;
                                          _filter = _StockFilter.all;
                                        });
                                      }
                                      : null,
                            ),
                          ],
                        )
                        : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                              child: Row(
                                children: [
                                  Text(
                                    '${filtered.length} ta tovar',
                                    style: AppTypography.tabular(
                                      const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.inkMuted,
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  if (lowCount > 0)
                                    StatusPill(
                                      label: '$lowCount ta kam/manfiy',
                                      tone: StatusTone.warning,
                                    ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: ListView.separated(
                                padding: const EdgeInsets.all(AppSpacing.md),
                                itemCount: filtered.length,
                                separatorBuilder:
                                    (_, _) => const SizedBox(height: 8),
                                itemBuilder: (context, index) {
                                  final entry = filtered[index];
                                  final p = entry.product;
                                  final isNegative =
                                      entry.effectiveStock < Decimal.zero;
                                  final isLow =
                                      entry.effectiveStock <= p.minStock;
                                  final tone =
                                      isNegative
                                          ? StatusTone.danger
                                          : (isLow
                                              ? StatusTone.warning
                                              : StatusTone.success);
                                  final packBreakdown = _packBreakdownLabel(
                                    p,
                                    entry.effectiveStock,
                                  );

                                  return AppSurfaceCard(
                                    onTap:
                                        () => context.go(
                                          '/inventory/receipt?productId=${p.id}',
                                        ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 12,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                p.name,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  color: AppColors.inkPrimary,
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                '${DecimalUtils.formatUzs(p.sellingPrice)}'
                                                '${p.packageQty > Decimal.one ? ' • 1 ${p.packageName ?? 'qadoq'} = ${DecimalUtils.formatQty(p.packageQty, unitType: p.unitType)}' : ''}',
                                                style: AppTypography.tabular(
                                                  const TextStyle(
                                                    fontSize: 12.5,
                                                    color:
                                                        AppColors.inkSecondary,
                                                  ),
                                                ),
                                              ),
                                              if (packBreakdown != null) ...[
                                                const SizedBox(height: 2),
                                                Text(
                                                  packBreakdown,
                                                  style: AppTypography.tabular(
                                                    const TextStyle(
                                                      fontSize: 11.5,
                                                      color: AppColors.inkMuted,
                                                    ),
                                                  ),
                                                ),
                                              ],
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
                                        const SizedBox(width: 6),
                                        IconButton.filledTonal(
                                          tooltip: AppStringsUz.addToCart,
                                          onPressed:
                                              () => unawaited(
                                                _addToPosCart(entry),
                                              ),
                                          icon: const Icon(
                                            Icons.add_shopping_cart_rounded,
                                            size: 18,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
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
