import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/package_calculator.dart';
import '../../../core/utils/search_normalizer.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../core/widgets/money_field.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/catalog_providers.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../../data/remote/catalog_api.dart';
import '../../../sync/sync_engine.dart';
import '../../scanner/presentation/android_camera_scanner.dart';

final _catalogProductsProvider = activeProductsProvider;

enum _CatalogSort { nameAsc, lowStockFirst, priceDesc }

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
  _CatalogSort _sort = _CatalogSort.nameAsc;

  // Memoized counts & projected list (`PERF-03`).
  List<ProductWithEffectiveStock>? _memoSource;
  String? _memoQuery;
  String? _memoCategoryId;
  bool? _memoLow;
  bool? _memoNeg;
  bool? _memoZero;
  _CatalogSort? _memoSort;
  int _memoLowCount = 0;
  int _memoNegCount = 0;
  int _memoZeroCount = 0;
  List<ProductWithEffectiveStock> _memoFiltered =
      const <ProductWithEffectiveStock>[];

  void _ensureMemoizedCounts(List<ProductWithEffectiveStock> allList) {
    if (identical(_memoSource, allList)) return;
    var low = 0;
    var neg = 0;
    var zero = 0;
    for (final e in allList) {
      if (e.effectiveStock <= e.product.minStock) low++;
      if (e.effectiveStock < Decimal.zero) neg++;
      if (e.effectiveStock == Decimal.zero) zero++;
    }
    _memoLowCount = low;
    _memoNegCount = neg;
    _memoZeroCount = zero;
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
        _memoSort == _sort) {
      return _memoFiltered;
    }

    _ensureMemoizedCounts(allProducts);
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
          if (q.isNotEmpty) {
            final matchName = SearchNormalizer.matches(p.name, q);
            final matchBarcode =
                p.barcode?.toLowerCase().contains(q) ?? false;
            final matchShort =
                p.shortCode?.toLowerCase().contains(q) ?? false;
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
    _memoSort = _sort;
    _memoFiltered = filtered;
    return filtered;
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _scanProduct() async {
    final code = await showSingleBarcodeScannerSheet(context);
    if (code == null || !mounted) return;
    final found = await ref
        .read(appDatabaseProvider)
        .productDao
        .findByCode(code);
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

  String? _packBreakdownLabel(LocalProduct p, Decimal effectiveStock) {
    return PackageCalculator.formatPackBreakdown(
      stock: effectiveStock,
      packageQty: p.packageQty,
      packageName: p.packageName,
      unitType: p.unitType,
    );
  }

  Future<void> _openProductQuickActions(ProductWithEffectiveStock entry) async {
    unawaited(HapticFeedback.selectionClick());
    final p = entry.product;
    final isNegative = entry.effectiveStock < Decimal.zero;
    final isLow = entry.effectiveStock <= p.minStock;
    final tone = isNegative
        ? StatusTone.danger
        : (isLow ? StatusTone.warning : StatusTone.success);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(sheetCtx).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Sotuv: ${DecimalUtils.formatUzs(p.sellingPrice)}'
                          '${p.costPrice != null ? ' • Tannarx: ${DecimalUtils.formatUzs(p.costPrice!)}' : ''}',
                          style: AppTypography.tabular(
                            const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.inkSecondary,
                              fontWeight: FontWeight.w600,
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
              const SizedBox(height: 10),
              ListTile(
                leading: const Icon(
                  Icons.sell_outlined,
                  color: AppColors.emerald,
                ),
                title: const Text('Narxni tez yangilash'),
                subtitle: Text(
                  'Hozir: ${DecimalUtils.formatUzs(p.sellingPrice)}',
                ),
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  unawaited(_openQuickPriceSheet(p));
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.add_box_outlined,
                  color: AppColors.brandSlate,
                ),
                title: const Text('Kirim qilish'),
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  context.go('/owner/inventory/receipt?productId=${p.id}');
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.fact_check_outlined,
                  color: AppColors.brandSlate,
                ),
                title: const Text('Reviziya (Qoldiqni tuzatish)'),
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  context.go('/owner/inventory/stocktaking?productId=${p.id}');
                },
              ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('To\'liq tahrirlash'),
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  context.go('/owner/products/${p.id}/edit');
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openQuickPriceSheet(LocalProduct p) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _QuickPriceUpdateSheet(product: p),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Sotuv narxi yangilandi!')));
    }
  }

  String get _sortLabel => switch (_sort) {
    _CatalogSort.nameAsc => 'Saralash: A–Z',
    _CatalogSort.lowStockFirst => 'Saralash: Kam qoldiq',
    _CatalogSort.priceDesc => 'Saralash: Narx ↓',
  };

  void _cycleSort() {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _sort = switch (_sort) {
        _CatalogSort.nameAsc => _CatalogSort.lowStockFirst,
        _CatalogSort.lowStockFirst => _CatalogSort.priceDesc,
        _CatalogSort.priceDesc => _CatalogSort.nameAsc,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(activeCategoriesProvider);
    final productsAsync = ref.watch(_catalogProductsProvider);
    final allList = productsAsync.value ?? const <ProductWithEffectiveStock>[];
    _ensureMemoizedCounts(allList);
    final lowCount = _memoLowCount;
    final negCount = _memoNegCount;
    final zeroCount = _memoZeroCount;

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
                    child: _CatalogDockTile(
                      icon: Icons.add_rounded,
                      label: AppStringsUz.newProductButton,
                      primary: true,
                      onTap: () => context.go('/owner/products/new'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _CatalogDockTile(
                      icon: Icons.add_box_outlined,
                      label: 'Kirim',
                      onTap: () => context.go('/owner/inventory/receipt'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _CatalogDockTile(
                      icon: Icons.fact_check_outlined,
                      label: 'Reviziya',
                      onTap: () => context.go('/owner/inventory/stocktaking'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _CatalogDockTile(
                      icon: Icons.event_note_outlined,
                      label: 'Muddat / Qarz',
                      onTap: () =>
                          context.go('/owner/inventory/alerts?from=inventory'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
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
                        hintText: AppStringsUz.searchProductHint,
                        prefixIcon: const Icon(Icons.search_rounded),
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
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    FilterChip(
                      selectedColor: AppColors.amberBg,
                      side: BorderSide(
                        color: _onlyLowStock
                            ? AppColors.amberBorder
                            : AppColors.border,
                      ),
                      label: Text(
                        lowCount > 0
                            ? '${AppStringsUz.filterLowStock} ($lowCount)'
                            : AppStringsUz.filterLowStock,
                      ),
                      selected: _onlyLowStock,
                      onSelected: (val) => setState(() => _onlyLowStock = val),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      selectedColor: AppColors.crimsonBg,
                      side: BorderSide(
                        color: _onlyNegativeStock
                            ? AppColors.crimsonBorder
                            : AppColors.border,
                      ),
                      label: Text(
                        negCount > 0
                            ? '${AppStringsUz.filterNegativeStock} ($negCount)'
                            : AppStringsUz.filterNegativeStock,
                      ),
                      selected: _onlyNegativeStock,
                      onSelected: (val) =>
                          setState(() => _onlyNegativeStock = val),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: Text(
                        zeroCount > 0 ? 'Tugagan (0) ($zeroCount)' : 'Tugagan (0)',
                      ),
                      selected: _onlyZeroStock,
                      onSelected: (val) => setState(() => _onlyZeroStock = val),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 11,
                      ),
                      child: Container(
                        width: 1,
                        height: 22,
                        color: AppColors.border,
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('Barchasi'),
                      selected: _selectedCategoryId == null,
                      onSelected: (_) =>
                          setState(() => _selectedCategoryId = null),
                    ),
                    ...categoriesAsync.when(
                      data: (cats) => cats.map(
                        (c) => Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: ChoiceChip(
                            label: Text(c.name),
                            selected: _selectedCategoryId == c.id,
                            onSelected: (_) =>
                                setState(() => _selectedCategoryId = c.id),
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

              final hasActiveFilter =
                  q.isNotEmpty ||
                  _selectedCategoryId != null ||
                  _onlyLowStock ||
                  _onlyNegativeStock ||
                  _onlyZeroStock;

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
                      _searchController.clear();
                      setState(() {
                        _query = '';
                        _selectedCategoryId = null;
                        _onlyLowStock = false;
                        _onlyNegativeStock = false;
                        _onlyZeroStock = false;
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
                    padding: const EdgeInsets.fromLTRB(14, 8, 12, 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${filtered.length} ta tovar',
                                style: AppTypography.tabular(
                                  const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.inkMuted,
                                  ),
                                ),
                              ),
                              if (hasActiveFilter)
                                InkWell(
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.pill,
                                  ),
                                  onTap: () {
                                    _searchController.clear();
                                    setState(() {
                                      _query = '';
                                      _selectedCategoryId = null;
                                      _onlyLowStock = false;
                                      _onlyNegativeStock = false;
                                      _onlyZeroStock = false;
                                    });
                                  },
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
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                            onTap: _cycleSort,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.pill,
                                ),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.swap_vert_rounded,
                                    size: 14,
                                    color: AppColors.inkSecondary,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      _sortLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.inkSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: () =>
                          ref.read(syncEngineProvider.notifier).forceFullSync(),
                      child: ListView.separated(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final entry = filtered[index];
                          final p = entry.product;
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
                          final isLossPrice =
                              p.costPrice != null &&
                              p.costPrice! > p.sellingPrice;

                          return AppSurfaceCard(
                            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                            onTap: () =>
                                context.go('/owner/products/${p.id}/edit'),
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
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.inkPrimary,
                                          ),
                                        ),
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
                                    IconButton(
                                      tooltip: 'Tezkor amallar',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () => unawaited(
                                        _openProductQuickActions(entry),
                                      ),
                                      icon: const Icon(
                                        Icons.more_vert_rounded,
                                        size: 20,
                                        color: AppColors.inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Padding(
                                  padding: const EdgeInsets.only(right: 10),
                                  child: Wrap(
                                    spacing: 10,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        DecimalUtils.formatUzs(p.sellingPrice),
                                        style: AppTypography.tabular(
                                          const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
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
                                              fontWeight: isLossPrice
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: isLossPrice
                                                  ? AppColors.crimsonInk
                                                  : AppColors.inkMuted,
                                            ),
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
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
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
    final bg = primary ? AppColors.emerald : AppColors.surfaceSubtle;
    final border = primary ? AppColors.emerald : AppColors.borderStrong;
    final fg = primary ? Colors.white : AppColors.inkPrimary;

    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(color: border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: onTap,
          child: SizedBox(
            height: 54,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 18, color: fg),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: fg,
                      height: 1.1,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickPriceUpdateSheet extends ConsumerStatefulWidget {
  const _QuickPriceUpdateSheet({required this.product});

  final LocalProduct product;

  @override
  ConsumerState<_QuickPriceUpdateSheet> createState() =>
      _QuickPriceUpdateSheetState();
}

class _QuickPriceUpdateSheetState
    extends ConsumerState<_QuickPriceUpdateSheet> {
  late final TextEditingController _sellingController;
  bool _saving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _sellingController = TextEditingController(
      text: DecimalUtils.toInputMoneyString(widget.product.sellingPrice),
    );
    _sellingController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _sellingController.text.length,
    );
  }

  @override
  void dispose() {
    _sellingController.dispose();
    super.dispose();
  }

  void _applyMarkup(int percent) {
    unawaited(HapticFeedback.selectionClick());
    final cost = widget.product.costPrice;
    if (cost == null || cost <= Decimal.zero) return;
    final factor = Decimal.fromInt(100 + percent);
    final raw = DecimalUtils.divideAndRound(
      cost * factor,
      Decimal.fromInt(100),
      2,
    );
    final hundred = Decimal.fromInt(100);
    final rounded =
        DecimalUtils.roundHalfUp(
          DecimalUtils.divideAndRound(raw, hundred, 4),
          0,
        ) *
        hundred;
    _sellingController.text = DecimalUtils.toInputMoneyString(
      DecimalUtils.roundMoney(rounded),
    );
    setState(() => _errorText = null);
  }

  Future<void> _save() async {
    final selling = DecimalUtils.tryParse(_sellingController.text);
    if (selling == null || selling <= Decimal.zero) {
      setState(() => _errorText = 'Sotuv narxi 0 dan katta bo\'lishi shart');
      return;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });

    final p = widget.product;
    try {
      await ref
          .read(catalogApiProvider)
          .updateProduct(
            p.id,
            ProductUpsertRequest(
              categoryId: p.categoryId,
              barcode: p.barcode ?? '',
              shortCode: p.shortCode ?? '',
              name: p.name,
              unitType: p.unitType,
              packageName: p.packageName ?? '',
              packageQty: p.packageQty,
              costPrice: p.costPrice ?? Decimal.zero,
              sellingPrice: selling,
              minStock: p.minStock,
              isQuickPick: p.isQuickPick,
            ),
          );
      await ref.read(syncEngineProvider.notifier).syncNow();
      unawaited(HapticFeedback.mediumImpact());
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _errorText = e.message;
          _saving = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorText = AppStringsUz.unknownError;
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final cost = p.costPrice;
    final hasCost = cost != null && cost > Decimal.zero;
    final parsed = DecimalUtils.tryParse(_sellingController.text);
    final profit = hasCost && parsed != null
        ? DecimalUtils.roundMoney(parsed - cost)
        : null;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                p.name,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              if (hasCost) ...[
                const SizedBox(height: 4),
                Text(
                  'Tannarx: ${DecimalUtils.formatUzs(cost)}',
                  style: AppTypography.tabular(
                    const TextStyle(
                      color: AppColors.inkSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              MoneyField(
                controller: _sellingController,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) {
                  if (!_saving) unawaited(_save());
                },
                style: AppTypography.tabular(
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                onChanged: (_) => setState(() => _errorText = null),
                labelText: 'Yangi sotuv narxi (so\'m)',
              ),
              if (hasCost) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [15, 20, 25, 30]
                      .map(
                        (pct) => ActionChip(
                          label: Text('+$pct%'),
                          onPressed: () => _applyMarkup(pct),
                        ),
                      )
                      .toList(growable: false),
                ),
              ],
              if (profit != null) ...[
                const SizedBox(height: 10),
                AppAlertBanner(
                  message: profit < Decimal.zero
                      ? 'Zarar: ${DecimalUtils.formatUzs(profit)}'
                      : 'Foyda: +${DecimalUtils.formatUzs(profit)}',
                  tone: profit < Decimal.zero
                      ? AppAlertTone.danger
                      : AppAlertTone.success,
                ),
              ],
              if (_errorText != null) ...[
                const SizedBox(height: 10),
                AppAlertBanner(message: _errorText!, tone: AppAlertTone.danger),
              ],
              const SizedBox(height: AppSpacing.lg),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(AppStringsUz.save),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
