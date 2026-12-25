import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/package_calculator.dart';
import '../../../core/utils/search_normalizer.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/catalog_providers.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../../sync/sync_engine.dart';
import '../../scanner/presentation/android_camera_scanner.dart';
import '../domain/product_inventory_metrics.dart';
import 'widgets/product_inventory_sheet.dart';

final _catalogProductsProvider = activeProductsProvider;

enum _CatalogSort { nameAsc, lowStockFirst, stockValueDesc, priceDesc }

class ProductCatalogScreen extends ConsumerStatefulWidget {
  const ProductCatalogScreen({super.key});

  @override
  ConsumerState<ProductCatalogScreen> createState() =>
      _ProductCatalogScreenState();
}

class _ProductCatalogScreenState extends ConsumerState<ProductCatalogScreen> {
  final _searchController = TextEditingController();
  Timer? _searchDebounce;
  String _query = '';
  String? _selectedCategoryId;
  bool _onlyLowStock = false;
  bool _onlyNegativeStock = false;
  bool _onlyZeroStock = false;
  bool _onlyLossPrice = false;
  _CatalogSort _sort = _CatalogSort.nameAsc;

  // Memoized counts, summary & projected list (`PERF-03`).
  List<ProductWithEffectiveStock>? _memoSource;
  String? _memoQuery;
  String? _memoCategoryId;
  bool? _memoLow;
  bool? _memoNeg;
  bool? _memoZero;
  bool? _memoLoss;
  _CatalogSort? _memoSort;
  CatalogSummaryMetrics _memoAllSummary = CatalogSummaryMetrics(
    totalCount: 0,
    lowCount: 0,
    negativeCount: 0,
    zeroCount: 0,
    lossPriceCount: 0,
    totalCostValue: Decimal.zero,
    totalRetailValue: Decimal.zero,
    potentialProfit: Decimal.zero,
  );
  CatalogSummaryMetrics _memoFilteredSummary = CatalogSummaryMetrics(
    totalCount: 0,
    lowCount: 0,
    negativeCount: 0,
    zeroCount: 0,
    lossPriceCount: 0,
    totalCostValue: Decimal.zero,
    totalRetailValue: Decimal.zero,
    potentialProfit: Decimal.zero,
  );
  List<ProductWithEffectiveStock> _memoFiltered =
      const <ProductWithEffectiveStock>[];

  void _ensureMemoizedSummary(List<ProductWithEffectiveStock> allList) {
    if (identical(_memoSource, allList)) return;
    _memoAllSummary = ProductInventoryMetrics.summarize(allList);
  }

  List<ProductWithEffectiveStock> _projectCatalog(
    List<ProductWithEffectiveStock> allProducts,
  ) {
    if (identical(_memoSource, allProducts) &&
        _memoQuery == _query &&
        _memoCategoryId == _selectedCategoryId &&
        _memoLow == _onlyLowStock &&
        _memoNeg == _onlyNegativeStock &&
        _memoZero == _onlyZeroStock &&
        _memoLoss == _onlyLossPrice &&
        _memoSort == _sort) {
      return _memoFiltered;
    }

    _ensureMemoizedSummary(allProducts);
    final q = SearchNormalizer.normalize(_query);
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
          if (_onlyNegativeStock && entry.effectiveStock >= Decimal.zero) {
            return false;
          }
          if (_onlyZeroStock && entry.effectiveStock != Decimal.zero) {
            return false;
          }
          if (_onlyLossPrice &&
              !ProductInventoryMetrics.forProduct(entry).isLossPrice) {
            return false;
          }
          if (q.isNotEmpty) {
            final matchName = SearchNormalizer.matches(p.name, q);
            final matchBarcode = p.barcode?.toLowerCase().contains(q) ?? false;
            final matchShort = p.shortCode?.toLowerCase().contains(q) ?? false;
            return matchName || matchBarcode || matchShort;
          }
          return true;
        })
        .toList(growable: true);

    switch (_sort) {
      case _CatalogSort.nameAsc:
        filtered.sort(
          (a, b) => a.product.name.toLowerCase().compareTo(
            b.product.name.toLowerCase(),
          ),
        );
      case _CatalogSort.lowStockFirst:
        filtered.sort((a, b) => a.effectiveStock.compareTo(b.effectiveStock));
      case _CatalogSort.stockValueDesc:
        filtered.sort((a, b) {
          final aVal = ProductInventoryMetrics.forProduct(a).stockCostValue;
          final bVal = ProductInventoryMetrics.forProduct(b).stockCostValue;
          final cmp = bVal.compareTo(aVal);
          if (cmp != 0) return cmp;
          return a.product.name.toLowerCase().compareTo(
            b.product.name.toLowerCase(),
          );
        });
      case _CatalogSort.priceDesc:
        filtered.sort(
          (a, b) => b.product.sellingPrice.compareTo(a.product.sellingPrice),
        );
    }

    _memoSource = allProducts;
    _memoQuery = _query;
    _memoCategoryId = _selectedCategoryId;
    _memoLow = _onlyLowStock;
    _memoNeg = _onlyNegativeStock;
    _memoZero = _onlyZeroStock;
    _memoLoss = _onlyLossPrice;
    _memoSort = _sort;
    _memoFiltered = filtered;
    _memoFilteredSummary = ProductInventoryMetrics.summarize(filtered);
    return filtered;
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openProductSheet(
    ProductWithEffectiveStock entry,
    Map<String, String> categoryNames,
  ) async {
    unawaited(HapticFeedback.selectionClick());
    final catId = entry.product.categoryId;
    final categoryName = catId == null ? null : categoryNames[catId];
    await showProductInventorySheet(
      context,
      initialEntry: entry,
      categoryName: categoryName,
    );
  }

  Future<void> _scanProduct(Map<String, String> categoryNames) async {
    final code = await showSingleBarcodeScannerSheet(context);
    if (code == null || !mounted) return;
    final found = await ref
        .read(appDatabaseProvider)
        .productDao
        .findByCode(code);
    if (!mounted) return;
    if (found != null) {
      unawaited(_openProductSheet(found, categoryNames));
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

  Future<void> _openCategoryPickerSheet({
    required List<LocalCategory> categories,
    required List<ProductWithEffectiveStock> allProducts,
  }) async {
    final countByCat = <String, int>{};
    final valueByCat = <String, Decimal>{};
    var totalCost = Decimal.zero;
    for (final entry in allProducts) {
      final metrics = ProductInventoryMetrics.forProduct(entry);
      totalCost += metrics.stockCostValue;
      final catId = entry.product.categoryId;
      if (catId == null) continue;
      countByCat[catId] = (countByCat[catId] ?? 0) + 1;
      valueByCat[catId] =
          (valueByCat[catId] ?? Decimal.zero) + metrics.stockCostValue;
    }

    final selected = await showAppFloatingSheet<String>(
      context: context,
      builder: (sheetCtx) {
        return AppFloatingSheetFrame(
          title: 'Toifa tanlang',
          padding: EdgeInsets.zero,
          maxHeightFactor: 0.72,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _CategorySheetTile(
                title: 'Barcha toifalar',
                count: allProducts.length,
                stockCost: totalCost,
                selected: _selectedCategoryId == null,
                onTap: () => Navigator.of(sheetCtx).pop('__all__'),
              ),
              for (final cat in categories) ...[
                const Divider(
                  height: 0.5,
                  thickness: 0.5,
                  indent: 16,
                  endIndent: 16,
                  color: AppColors.border,
                ),
                _CategorySheetTile(
                  title: cat.name,
                  count: countByCat[cat.id] ?? 0,
                  stockCost: valueByCat[cat.id] ?? Decimal.zero,
                  selected: _selectedCategoryId == cat.id,
                  onTap: () => Navigator.of(sheetCtx).pop(cat.id),
                ),
              ],
            ],
          ),
        );
      },
    );

    if (!mounted || selected == null) return;
    setState(() {
      _selectedCategoryId = selected == '__all__' ? null : selected;
    });
  }

  String? _packBreakdownLabel(LocalProduct p, Decimal effectiveStock) {
    return PackageCalculator.formatPackBreakdown(
      stock: effectiveStock,
      packageQty: p.packageQty,
      packageName: p.packageName,
      unitType: p.unitType,
    );
  }

  String get _sortLabel => switch (_sort) {
    _CatalogSort.nameAsc => 'Saralash: A–Z',
    _CatalogSort.lowStockFirst => 'Saralash: Kam qoldiq',
    _CatalogSort.stockValueDesc => "Saralash: Band mablag' ↓",
    _CatalogSort.priceDesc => 'Saralash: Narx ↓',
  };

  void _cycleSort() {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _sort = switch (_sort) {
        _CatalogSort.nameAsc => _CatalogSort.lowStockFirst,
        _CatalogSort.lowStockFirst => _CatalogSort.stockValueDesc,
        _CatalogSort.stockValueDesc => _CatalogSort.priceDesc,
        _CatalogSort.priceDesc => _CatalogSort.nameAsc,
      };
    });
  }

  void _clearAllFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _selectedCategoryId = null;
      _onlyLowStock = false;
      _onlyNegativeStock = false;
      _onlyZeroStock = false;
      _onlyLossPrice = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(activeCategoriesProvider);
    final categories = categoriesAsync.value ?? const <LocalCategory>[];
    final categoryNames = <String, String>{
      for (final c in categories) c.id: c.name,
    };
    final selectedCategoryName = _selectedCategoryId == null
        ? null
        : categoryNames[_selectedCategoryId!];

    final productsAsync = ref.watch(_catalogProductsProvider);
    final allList = productsAsync.value ?? const <ProductWithEffectiveStock>[];
    _ensureMemoizedSummary(allList);
    final allSummary = _memoAllSummary;

    return Column(
      children: [
        Container(
          color: AppColors.canvas,
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 12,
                    child: _CatalogDockTile(
                      icon: Icons.add_rounded,
                      label: AppStringsUz.newProductButton,
                      primary: true,
                      onTap: () => context.go('/owner/products/new'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 9,
                    child: _CatalogDockTile(
                      icon: Icons.move_to_inbox_outlined,
                      label: 'Kirim',
                      onTap: () => context.go('/owner/inventory/receipt'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 10,
                    child: _CatalogDockTile(
                      icon: Icons.fact_check_outlined,
                      label: 'Reviziya',
                      onTap: () => context.go('/owner/inventory/stocktaking'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 11,
                    child: _CatalogDockTile(
                      icon: Icons.event_busy_outlined,
                      label: 'Muddat/Qarz',
                      onTap: () =>
                          context.go('/owner/inventory/alerts?from=inventory'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        boxShadow: AppShadows.card,
                      ),
                      child: TextField(
                        controller: _searchController,
                        onChanged: (val) {
                          _searchDebounce?.cancel();
                          _searchDebounce = Timer(
                            const Duration(milliseconds: 180),
                            () {
                              if (mounted) setState(() => _query = val);
                            },
                          );
                        },
                        onSubmitted: (val) {
                          _searchDebounce?.cancel();
                          setState(() => _query = val);
                        },
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: AppColors.surface,
                          hintText: AppStringsUz.searchProductHint,
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            color: AppColors.inkMuted,
                          ),
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Tozalash',
                                  onPressed: () {
                                    _searchDebounce?.cancel();
                                    _searchController.clear();
                                    setState(() => _query = '');
                                  },
                                  icon: const Icon(Icons.clear_rounded),
                                ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      boxShadow: AppShadows.card,
                    ),
                    child: IconButton(
                      tooltip: AppStringsUz.scannerOpen,
                      style: IconButton.styleFrom(
                        foregroundColor: AppColors.inkPrimary,
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => unawaited(_scanProduct(categoryNames)),
                      icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(right: 12),
                  children: [
                    if (allSummary.lossPriceCount > 0) ...[
                      FilterChip(
                        showCheckmark: false,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                        selectedColor: AppColors.crimsonBg,
                        backgroundColor: AppColors.surface,
                        side: BorderSide(
                          color: _onlyLossPrice
                              ? AppColors.crimsonBorder
                              : AppColors.crimsonBorder.withValues(alpha: 0.7),
                        ),
                        labelStyle: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.crimsonInk,
                        ),
                        label: Text('Zararda (${allSummary.lossPriceCount})'),
                        selected: _onlyLossPrice,
                        onSelected: (val) =>
                            setState(() => _onlyLossPrice = val),
                      ),
                      const SizedBox(width: 6),
                    ],
                    FilterChip(
                      showCheckmark: false,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      selectedColor: AppColors.amberBg,
                      backgroundColor: AppColors.surface,
                      side: BorderSide(
                        color: _onlyLowStock
                            ? AppColors.amberBorder
                            : Colors.transparent,
                      ),
                      labelStyle: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: _onlyLowStock
                            ? AppColors.amberInk
                            : AppColors.inkSecondary,
                      ),
                      label: Text(
                        '${AppStringsUz.filterLowStock} (${allSummary.lowCount})',
                      ),
                      selected: _onlyLowStock,
                      onSelected: (val) => setState(() => _onlyLowStock = val),
                    ),
                    const SizedBox(width: 6),
                    FilterChip(
                      showCheckmark: false,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      selectedColor: AppColors.crimsonBg,
                      backgroundColor: AppColors.surface,
                      side: BorderSide(
                        color: _onlyNegativeStock
                            ? AppColors.crimsonBorder
                            : Colors.transparent,
                      ),
                      labelStyle: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: _onlyNegativeStock
                            ? AppColors.crimsonInk
                            : AppColors.inkSecondary,
                      ),
                      label: Text(
                        '${AppStringsUz.filterNegativeStock} (${allSummary.negativeCount})',
                      ),
                      selected: _onlyNegativeStock,
                      onSelected: (val) =>
                          setState(() => _onlyNegativeStock = val),
                    ),
                    const SizedBox(width: 6),
                    FilterChip(
                      showCheckmark: false,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      selectedColor: AppColors.inkPrimary,
                      backgroundColor: AppColors.surface,
                      side: BorderSide.none,
                      labelStyle: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: _onlyZeroStock
                            ? Colors.white
                            : AppColors.inkSecondary,
                      ),
                      label: Text('Tugagan (${allSummary.zeroCount})'),
                      selected: _onlyZeroStock,
                      onSelected: (val) => setState(() => _onlyZeroStock = val),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: productsAsync.when(
            loading: () => ListView.separated(
              padding: const EdgeInsets.all(AppSpacing.md),
              itemCount: 6,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, _) =>
                  const AppSkeletonBox(height: 82, radius: AppRadius.lg),
            ),
            error: (err, _) => Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Center(
                child: AppErrorState(
                  message: AppStringsUz.unknownError,
                  onRetry: () => unawaited(
                    ref.read(syncEngineProvider.notifier).forceFullSync(),
                  ),
                ),
              ),
            ),
            data: (allProducts) {
              final q = SearchNormalizer.normalize(_query);
              final filtered = _projectCatalog(allProducts);
              final filteredSummary = _memoFilteredSummary;

              final hasActiveFilter =
                  q.isNotEmpty ||
                  _selectedCategoryId != null ||
                  _onlyLowStock ||
                  _onlyNegativeStock ||
                  _onlyZeroStock ||
                  _onlyLossPrice;

              if (filtered.isEmpty) {
                return AppEmptyState(
                  icon: Icons.inventory_2_outlined,
                  title: 'Mos mahsulotlar topilmadi',
                  subtitle: 'Filtrlarni tozalang yoki yangi tovar qo\'shing',
                  actionLabel: hasActiveFilter
                      ? 'Filtrlarni tozalash'
                      : AppStringsUz.newProductButton,
                  onAction: () {
                    if (hasActiveFilter) {
                      _clearAllFilters();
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
                    padding: const EdgeInsets.fromLTRB(14, 8, 12, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                [
                                  '${filtered.length} ta tovar',
                                  if (filteredSummary.totalCostValue >
                                      Decimal.zero)
                                    'Ombor: ${DecimalUtils.formatUzs(filteredSummary.totalCostValue)}',
                                ].join(' • '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.tabular(
                                  const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.inkMuted,
                                  ),
                                ),
                              ),
                            ),
                            if (hasActiveFilter) ...[
                              const SizedBox(width: 8),
                              InkWell(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.pill,
                                ),
                                onTap: _clearAllFilters,
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  child: Text(
                                    'Tozalash',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.emeraldInk,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: _ControlPill(
                                icon: Icons.category_outlined,
                                label:
                                    'Toifa: ${selectedCategoryName ?? 'Barchasi'}',
                                trailingIcon: Icons.keyboard_arrow_down_rounded,
                                active: _selectedCategoryId != null,
                                onTap: () => unawaited(
                                  _openCategoryPickerSheet(
                                    categories: categories,
                                    allProducts: allProducts,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: _ControlPill(
                                icon: Icons.swap_vert_rounded,
                                label: _sortLabel,
                                onTap: _cycleSort,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: () =>
                          ref.read(syncEngineProvider.notifier).forceFullSync(),
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          AppSpacing.sm,
                          AppSpacing.md,
                          AppSpacing.lg,
                        ),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const ColoredBox(
                          color: AppColors.surface,
                          child: Divider(
                            height: 0.5,
                            thickness: 0.5,
                            indent: 16,
                            endIndent: 16,
                            color: AppColors.border,
                          ),
                        ),
                        itemBuilder: (context, index) {
                          final entry = filtered[index];
                          final p = entry.product;
                          final metrics = ProductInventoryMetrics.forProduct(
                            entry,
                          );
                          final isNegative =
                              entry.effectiveStock < Decimal.zero;
                          final isLow = entry.effectiveStock <= p.minStock;
                          final tone = isNegative
                              ? StatusTone.danger
                              : (isLow
                                    ? StatusTone.warning
                                    : StatusTone.success);
                          final packBreakdown = _packBreakdownLabel(
                            p,
                            entry.effectiveStock,
                          );
                          final catName = p.categoryId == null
                              ? null
                              : categoryNames[p.categoryId!];
                          final hasMetaTags =
                              (catName != null && catName.trim().isNotEmpty) ||
                              p.isQuickPick ||
                              (p.shortCode != null &&
                                  p.shortCode!.trim().isNotEmpty);
                          final isFirst = index == 0;
                          final isLast = index == filtered.length - 1;
                          final rowRadius = BorderRadius.vertical(
                            top: isFirst
                                ? const Radius.circular(AppRadius.lg)
                                : Radius.zero,
                            bottom: isLast
                                ? const Radius.circular(AppRadius.lg)
                                : Radius.zero,
                          );

                          return Material(
                            color: AppColors.surface,
                            shape: RoundedRectangleBorder(
                              borderRadius: rowRadius,
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              borderRadius: rowRadius,
                              onTap: () => unawaited(
                                _openProductSheet(entry, categoryNames),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  12,
                                  4,
                                  12,
                                ),
                                child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          p.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.inkPrimary,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    if (tone == StatusTone.success)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(
                                          DecimalUtils.formatQty(
                                            entry.effectiveStock,
                                            unitType: p.unitType,
                                          ),
                                          style: AppTypography.tabular(
                                            const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                              color: AppColors.inkSecondary,
                                            ),
                                          ),
                                        ),
                                      )
                                    else
                                      StatusPill(
                                        label: DecimalUtils.formatQty(
                                          entry.effectiveStock,
                                          unitType: p.unitType,
                                        ),
                                        tone: tone,
                                      ),
                                    IconButton(
                                      tooltip: 'Tezkor amallar',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () => unawaited(
                                        _openProductSheet(entry, categoryNames),
                                      ),
                                      icon: const Icon(
                                        Icons.chevron_right_rounded,
                                        size: 20,
                                        color: AppColors.inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                                if (hasMetaTags) ...[
                                  const SizedBox(height: 4),
                                  Padding(
                                    padding: const EdgeInsets.only(right: 12),
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        if (catName != null &&
                                            catName.trim().isNotEmpty)
                                          Text(
                                            catName.trim(),
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: AppColors.inkMuted,
                                              fontWeight: FontWeight.w400,
                                            ),
                                          ),
                                        if (p.isQuickPick)
                                          const Text(
                                            'Tezkor',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: AppColors.emeraldInk,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        if (p.shortCode != null &&
                                            p.shortCode!.trim().isNotEmpty)
                                          Text(
                                            'PLU: ${p.shortCode!.trim()}',
                                            style: AppTypography.tabular(
                                              const TextStyle(
                                                fontSize: 12,
                                                color: AppColors.inkMuted,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 8),
                                Padding(
                                  padding: const EdgeInsets.only(right: 12),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Wrap(
                                          spacing: 8,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                              DecimalUtils.formatUzs(
                                                p.sellingPrice,
                                              ),
                                              style: AppTypography.tabular(
                                                const TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w600,
                                                  color: AppColors.inkPrimary,
                                                ),
                                              ),
                                            ),
                                            if (p.costPrice != null)
                                              Text(
                                                'Tannarx: ${DecimalUtils.formatUzs(p.costPrice!)}',
                                                style: AppTypography.tabular(
                                                  TextStyle(
                                                    fontSize: 12,
                                                    fontWeight:
                                                        metrics.isLossPrice
                                                        ? FontWeight.w700
                                                        : FontWeight.w500,
                                                    color: metrics.isLossPrice
                                                        ? AppColors.crimsonInk
                                                        : AppColors.inkMuted,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      if (metrics.isLossPrice &&
                                          metrics.unitProfit != null) ...[
                                        const SizedBox(width: 8),
                                        StatusPill(
                                          label:
                                              'Zarar ${DecimalUtils.formatUzs(metrics.unitProfit!, withSuffix: false)}',
                                          tone: StatusTone.danger,
                                        ),
                                      ] else if (metrics.unitProfit != null &&
                                          metrics.marginPct != null) ...[
                                        const SizedBox(width: 8),
                                        Text(
                                          '+${DecimalUtils.formatUzs(metrics.unitProfit!, withSuffix: false)} (${metrics.marginPct}%)',
                                          style: AppTypography.tabular(
                                            const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.emeraldInk,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                if (p.packageQty > Decimal.one ||
                                    packBreakdown != null) ...[
                                  const SizedBox(height: 4),
                                  Padding(
                                    padding: const EdgeInsets.only(right: 10),
                                    child: Text(
                                      [
                                        if (p.packageQty > Decimal.one)
                                          '1 ${p.packageName?.trim().isNotEmpty == true ? p.packageName!.trim() : 'qadoq'} = ${DecimalUtils.formatQty(p.packageQty, unitType: p.unitType)}',
                                        ?packBreakdown,
                                      ].join(' • '),
                                      style: AppTypography.tabular(
                                        const TextStyle(
                                          fontSize: 12,
                                          color: AppColors.inkMuted,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                                ),
                              ),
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

class _ControlPill extends StatelessWidget {
  const _ControlPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailingIcon,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final IconData? trailingIcon;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final bg = active ? AppColors.brandSlate : AppColors.surface;
    final border = active ? AppColors.brandSlate : AppColors.border;
    final fg = active ? Colors.white : AppColors.inkSecondary;

    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.pill),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
            if (trailingIcon != null) ...[
              const SizedBox(width: 2),
              Icon(trailingIcon, size: 15, color: fg),
            ],
          ],
        ),
      ),
    );
  }
}

class _CategorySheetTile extends StatelessWidget {
  const _CategorySheetTile({
    required this.title,
    required this.count,
    required this.stockCost,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final int count;
  final Decimal stockCost;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      selected: selected,
      selectedTileColor: AppColors.emeraldBg.withValues(alpha: 0.55),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          color: selected ? AppColors.emeraldInk : AppColors.inkPrimary,
        ),
      ),
      subtitle: Text(
        stockCost > Decimal.zero
            ? '$count ta tovar • ${DecimalUtils.formatUzs(stockCost)}'
            : '$count ta tovar',
        style: AppTypography.tabular(
          const TextStyle(fontSize: 12, color: AppColors.inkSecondary),
        ),
      ),
      trailing: selected
          ? const Icon(Icons.check_rounded, color: AppColors.emerald)
          : null,
      onTap: onTap,
    );
  }
}

class _CatalogDockTile extends StatelessWidget {
  const _CatalogDockTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final bg = primary ? AppColors.emerald : AppColors.surface;
    final fg = primary ? Colors.white : AppColors.inkPrimary;

    return Semantics(
      button: true,
      label: label,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          boxShadow: primary ? null : AppShadows.subtlePill,
        ),
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            onTap: onTap,
            child: SizedBox(
              height: 38,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 15, color: fg),
                      const SizedBox(width: 4),
                      Text(
                        label,
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: AppTypography.headingFamily,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: fg,
                          letterSpacing: -0.1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
