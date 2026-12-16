import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../core/widgets/money_field.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/catalog_providers.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../../data/remote/catalog_api.dart';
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
    if (p.packageQty <= Decimal.one || effectiveStock < p.packageQty) {
      return null;
    }
    final packs = (effectiveStock / p.packageQty).toBigInt();
    final remainder = DecimalUtils.roundQty(
      effectiveStock - (Decimal.fromBigInt(packs) * p.packageQty),
    );
    final packName = (p.packageName != null && p.packageName!.trim().isNotEmpty)
        ? p.packageName!.trim()
        : 'qadoq';
    if (remainder == Decimal.zero) {
      return '$packs $packName';
    }
    return '$packs $packName + ${DecimalUtils.formatQty(remainder, unitType: p.unitType)}';
  }

  Future<void> _openProductQuickActions(ProductWithEffectiveStock entry) async {
    final p = entry.product;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                p.name,
                style: Theme.of(
                  sheetCtx,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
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

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(activeCategoriesProvider);
    final productsAsync = ref.watch(_catalogProductsProvider);
    final allList = productsAsync.value ?? const <ProductWithEffectiveStock>[];
    final lowCount = allList
        .where((e) => e.effectiveStock <= e.product.minStock)
        .length;
    final negCount = allList
        .where((e) => e.effectiveStock < Decimal.zero)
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
                        suffixIcon: _query.isEmpty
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

                          return AppSurfaceCard(
                            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
                            onTap: () =>
                                context.go('/owner/products/${p.id}/edit'),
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
                                      if (p.packageQty > Decimal.one ||
                                          packBreakdown != null) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          [
                                            if (p.packageQty > Decimal.one)
                                              '1 ${p.packageName?.trim().isNotEmpty == true ? p.packageName!.trim() : 'qadoq'} = ${DecimalUtils.formatQty(p.packageQty, unitType: p.unitType)}',
                                            ?packBreakdown,
                                          ].join(' • '),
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
                                IconButton(
                                  tooltip: 'Tezkor amallar',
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

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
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
            child: const Text(AppStringsUz.save),
          ),
        ],
      ),
    );
  }
}
