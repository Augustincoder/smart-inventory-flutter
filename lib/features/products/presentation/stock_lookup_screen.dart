import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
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
import '../domain/unit_presets.dart';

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
        unawaited(HapticFeedback.lightImpact());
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
            action: SnackBarAction(
              label: 'Savat',
              onPressed: () => context.go('/pos'),
            ),
          ),
        );
      }
      return;
    }

    unawaited(HapticFeedback.lightImpact());
    ref.read(posControllerProvider.notifier).addUnitProduct(entry);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Savatga qo'shildi: ${entry.product.name}"),
          duration: const Duration(seconds: 2),
          action: SnackBarAction(
            label: 'Savat',
            onPressed: () => context.go('/pos'),
          ),
        ),
      );
    }
  }

  Future<void> _openCashierQuickSheet(ProductWithEffectiveStock entry) async {
    unawaited(HapticFeedback.selectionClick());
    final p = entry.product;
    final isNegative = entry.effectiveStock < Decimal.zero;
    final isLow = entry.effectiveStock <= p.minStock;
    final tone = isNegative
        ? StatusTone.danger
        : (isLow ? StatusTone.warning : StatusTone.success);
    final unitShort = UnitSpec.forType(p.unitType).shortLabel;
    final packBreakdown = _packBreakdownLabel(p, entry.effectiveStock);

    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(sheetCtx).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${DecimalUtils.formatUzs(p.sellingPrice)} / $unitShort',
                          style: AppTypography.tabular(
                            const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppColors.emeraldInk,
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
              if (packBreakdown != null ||
                  (p.barcode != null && p.barcode!.trim().isNotEmpty) ||
                  (p.shortCode != null && p.shortCode!.trim().isNotEmpty)) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (packBreakdown != null)
                        Text(
                          'Qadoq: $packBreakdown'
                          '${p.packageQty > Decimal.one ? ' (1 ${p.packageName?.trim().isNotEmpty == true ? p.packageName!.trim() : 'qadoq'} = ${DecimalUtils.formatQty(p.packageQty, unitType: p.unitType)})' : ''}',
                          style: AppTypography.tabular(
                            const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.inkSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      if (p.barcode != null && p.barcode!.trim().isNotEmpty) ...[
                        if (packBreakdown != null) const SizedBox(height: 4),
                        Text(
                          'Shtrix-kod: ${p.barcode!.trim()}',
                          style: AppTypography.tabular(
                            const TextStyle(
                              fontSize: 12,
                              color: AppColors.inkMuted,
                            ),
                          ),
                        ),
                      ],
                      if (p.shortCode != null &&
                          p.shortCode!.trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Tezkor kod (PLU): ${p.shortCode!.trim()}',
                          style: AppTypography.tabular(
                            const TextStyle(
                              fontSize: 12,
                              color: AppColors.inkMuted,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              TactilePress(
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.of(sheetCtx).pop();
                    unawaited(_addToPosCart(entry));
                  },
                  icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
                  label: const Text("Savatga qo'shish"),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(sheetCtx).pop();
                  context.go('/inventory/receipt?productId=${p.id}');
                },
                icon: const Icon(Icons.add_box_outlined, size: 18),
                label: const Text('Kirim qilish'),
              ),
            ],
          ),
        ),
      ),
    );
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
    final allList = productsAsync.value ?? const <ProductWithEffectiveStock>[];
    final lowCount = allList
        .where((e) => e.effectiveStock <= e.product.minStock)
        .length;
    final negCount = allList
        .where((e) => e.effectiveStock < Decimal.zero)
        .length;
    final zeroCount = allList
        .where((e) => e.effectiveStock == Decimal.zero)
        .length;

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
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Tozalash',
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
              const SizedBox(height: 8),
              Row(
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 40),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                    ),
                    onPressed: () => context.go('/inventory/receipt'),
                    icon: const Icon(Icons.add_box_outlined, size: 18),
                    label: const Text('Kirim'),
                  ),
                  const Spacer(),
                  if (lowCount > 0)
                    StatusPill(
                      label: '$lowCount ta kam/manfiy',
                      tone: StatusTone.warning,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    ChoiceChip(
                      label: const Text('Barchasi'),
                      selected: _filter == _StockFilter.all,
                      onSelected: (_) =>
                          setState(() => _filter = _StockFilter.all),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: Text(
                        lowCount > 0 ? 'Kam qolgan ($lowCount)' : 'Kam qolgan',
                      ),
                      selected: _filter == _StockFilter.low,
                      onSelected: (_) =>
                          setState(() => _filter = _StockFilter.low),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: Text(
                        negCount > 0 ? 'Manfiy ($negCount)' : 'Manfiy',
                      ),
                      selected: _filter == _StockFilter.negative,
                      onSelected: (_) =>
                          setState(() => _filter = _StockFilter.negative),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: Text(
                        zeroCount > 0
                            ? 'Tugagan ($zeroCount)'
                            : 'Tugagan (0)',
                      ),
                      selected: _filter == _StockFilter.zero,
                      onSelected: (_) =>
                          setState(() => _filter = _StockFilter.zero),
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
                      label: const Text('Barcha toifa'),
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
                  const AppSkeletonBox(height: 76, radius: AppRadius.lg),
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
              final q = _query.trim().toLowerCase();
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
                onRefresh: () =>
                    ref.read(syncEngineProvider.notifier).forceFullSync(),
                child: filtered.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.all(24),
                        children: [
                          AppEmptyState(
                            icon: Icons.inventory_2_outlined,
                            title: 'Mos mahsulotlar topilmadi',
                            subtitle: hasActiveFilter
                                ? 'Filtrlarni tozalab ko\'ring'
                                : 'Sinxronlash uchun pastga torting',
                            actionLabel: hasActiveFilter
                                ? 'Filtrlarni tozalash'
                                : null,
                            onAction: hasActiveFilter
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
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.inkMuted,
                                    ),
                                  ),
                                ),
                                if (hasActiveFilter) ...[
                                  const SizedBox(width: 8),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.pill,
                                    ),
                                    onTap: () {
                                      _searchController.clear();
                                      setState(() {
                                        _query = '';
                                        _selectedCategoryId = null;
                                        _filter = _StockFilter.all;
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
                              ],
                            ),
                          ),
                          Expanded(
                            child: ListView.separated(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              itemCount: filtered.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final entry = filtered[index];
                                final p = entry.product;
                                final isNegative =
                                    entry.effectiveStock < Decimal.zero;
                                final isLow =
                                    entry.effectiveStock <= p.minStock;
                                final tone = isNegative
                                    ? StatusTone.danger
                                    : (isLow
                                          ? StatusTone.warning
                                          : StatusTone.success);
                                final packBreakdown = _packBreakdownLabel(
                                  p,
                                  entry.effectiveStock,
                                );

                                return AppSurfaceCard(
                                  onTap: () => unawaited(
                                    _openCashierQuickSheet(entry),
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
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 14.5,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.inkPrimary,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 2,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Text(
                                                  DecimalUtils.formatUzs(
                                                    p.sellingPrice,
                                                  ),
                                                  style: AppTypography.tabular(
                                                    const TextStyle(
                                                      fontSize: 13.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color:
                                                          AppColors.inkPrimary,
                                                    ),
                                                  ),
                                                ),
                                                if (p.packageQty > Decimal.one)
                                                  Text(
                                                    '1 ${p.packageName?.trim().isNotEmpty == true ? p.packageName!.trim() : 'qadoq'} = ${DecimalUtils.formatQty(p.packageQty, unitType: p.unitType)}',
                                                    style:
                                                        AppTypography.tabular(
                                                          const TextStyle(
                                                            fontSize: 11.5,
                                                            color: AppColors
                                                                .inkSecondary,
                                                          ),
                                                        ),
                                                  ),
                                              ],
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
                                        onPressed: () =>
                                            unawaited(_addToPosCart(entry)),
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
