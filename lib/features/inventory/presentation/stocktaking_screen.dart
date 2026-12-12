import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_input_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/draft_form_mixin.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/catalog_providers.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../scanner/presentation/android_camera_scanner.dart';
import 'inventory_controller.dart';

final _stocktakingNegativeProvider =
    StreamProvider.autoDispose<List<ProductWithEffectiveStock>>((ref) {
      return ref
          .watch(appDatabaseProvider)
          .productDao
          .watchActiveProducts()
          .map(
            (list) => list
                .where((e) => e.effectiveStock < Decimal.zero)
                .toList(growable: false),
          );
    });

class StocktakingScreen extends ConsumerStatefulWidget {
  const StocktakingScreen({this.initialProductId, super.key});

  final String? initialProductId;

  @override
  ConsumerState<StocktakingScreen> createState() => _StocktakingScreenState();
}

class _StocktakingScreenState extends ConsumerState<StocktakingScreen>
    with DraftFormMixin<StocktakingScreen> {
  final _searchController = TextEditingController();
  final _actualController = TextEditingController();
  final _packCountController = TextEditingController();
  final _looseCountController = TextEditingController();
  final _noteController = TextEditingController(text: 'Reviziya');

  String _query = '';
  ProductWithEffectiveStock? _selected;
  String? _errorText;
  bool _submitting = false;
  int _auditedCount = 0;
  bool _showPackCounter = false;

  @override
  String get draftKey => 'stocktaking:new';

  @override
  Map<String, dynamic> collectDraft() => {
    'selectedProductId': _selected?.product.id,
    'actual': _actualController.text,
    'packCount': _packCountController.text,
    'looseCount': _looseCountController.text,
    'note': _noteController.text,
    'showPackCounter': _showPackCounter,
    'auditedCount': _auditedCount,
  };

  @override
  void applyDraft(Map<String, dynamic> data) {
    final actual = data['actual'] as String?;
    if (actual != null && actual.isNotEmpty) _actualController.text = actual;
    final packCount = data['packCount'] as String?;
    if (packCount != null && packCount.isNotEmpty) {
      _packCountController.text = packCount;
    }
    final looseCount = data['looseCount'] as String?;
    if (looseCount != null && looseCount.isNotEmpty) {
      _looseCountController.text = looseCount;
    }
    final note = data['note'] as String?;
    if (note != null && note.isNotEmpty) _noteController.text = note;
    _showPackCounter = (data['showPackCounter'] as bool?) ?? false;
    _auditedCount = (data['auditedCount'] as int?) ?? 0;
    final productId = data['selectedProductId'] as String?;
    if (productId != null && productId.isNotEmpty) {
      unawaited(_loadInitialProduct(productId));
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialProductId == null) {
      unawaited(restoreDraft());
    } else {
      unawaited(_loadInitialProduct(widget.initialProductId!));
    }
  }

  @override
  void dispose() {
    disposeDraft();
    _searchController.dispose();
    _actualController.dispose();
    _packCountController.dispose();
    _looseCountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _recalcFromPackCounter() {
    final selected = _selected;
    if (selected == null) return;
    final packs =
        DecimalUtils.tryParse(_packCountController.text) ?? Decimal.zero;
    final loose =
        DecimalUtils.tryParse(_looseCountController.text) ?? Decimal.zero;
    if (packs < Decimal.zero || loose < Decimal.zero) return;
    final total = DecimalUtils.roundQty(
      (packs * selected.product.packageQty) + loose,
    );
    _actualController.text = DecimalUtils.formatQty(total);
    setState(() => _errorText = null);
    scheduleDraftSave();
  }

  Future<void> _loadInitialProduct(String id) async {
    final entry = await ref
        .read(appDatabaseProvider)
        .productDao
        .watchProductById(id)
        .first;
    if (entry != null && mounted) {
      setState(() => _selected = entry);
    }
  }

  Future<void> _scanProduct() async {
    final code = await showSingleBarcodeScannerSheet(context);
    if (code == null || !mounted) return;
    final found = await ref
        .read(appDatabaseProvider)
        .productDao
        .findByCode(code);
    if (!mounted) return;
    if (found == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${AppStringsUz.scannerProductNotFound}: $code'),
        ),
      );
      return;
    }
    setState(() {
      _selected = found;
      _query = '';
      _searchController.clear();
      _errorText = null;
    });
    scheduleDraftSave();
  }

  Future<void> _submit() async {
    final selected = _selected;
    if (selected == null) return;

    final actual = DecimalUtils.tryParse(_actualController.text);
    if (actual == null || actual < Decimal.zero) {
      setState(
        () => _errorText = 'Haqiqiy qoldiq 0 yoki undan katta bo\'lishi kerak',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    try {
      await ref
          .read(inventoryControllerProvider)
          .submitStocktakingAdjustment(
            productId: selected.product.id,
            actualQty: actual,
            note: _noteController.text,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Reviziya saqlandi! Keyingi tovarni skanerlang'),
          action: SnackBarAction(
            label: AppStringsUz.scannerOpen,
            onPressed: () => unawaited(_scanProduct()),
          ),
        ),
      );
      setState(() {
        _auditedCount += 1;
        _selected = null;
        _actualController.clear();
        _packCountController.clear();
        _looseCountController.clear();
        _showPackCounter = false;
        _noteController.text = 'Reviziya';
        _errorText = null;
        _submitting = false;
      });
      await clearDraft();
    } on InventoryOperationException catch (e) {
      if (mounted) {
        setState(() {
          _errorText = e.message;
          _submitting = false;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _errorText = e.message;
          _submitting = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorText = AppStringsUz.unknownError;
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final searchResultsAsync = _query.trim().isEmpty
        ? null
        : ref.watch(productSearchProvider(_query));
    final negProductsAsync = ref.watch(_stocktakingNegativeProvider);
    final parsedActual = DecimalUtils.tryParse(_actualController.text);
    final diff = _selected != null && parsedActual != null
        ? DecimalUtils.roundQty(parsedActual - _selected!.effectiveStock)
        : null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/owner/inventory');
      },
      child: Column(
        children: [
          AppSubPageHeader(
            title: AppStringsUz.stocktakingTitle,
            onBack: () => context.go('/owner/inventory'),
            trailing: _auditedCount > 0
                ? StatusPill(
                    label: '$_auditedCount ta tekshirildi',
                    tone: StatusTone.success,
                  )
                : null,
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.md),
              children: [
                if (draftWasRestored) ...[
                  const AppAlertBanner(
                    message: AppStringsUz.draftRestored,
                    tone: AppAlertTone.info,
                    icon: Icons.restore_rounded,
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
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
                if (searchResultsAsync != null) ...[
                  const SizedBox(height: 8),
                  searchResultsAsync.when(
                    loading: () => const SizedBox.shrink(),
                    error: (_, _) => const SizedBox.shrink(),
                    data: (results) {
                      return Column(
                        children: results
                            .take(6)
                            .map(
                              (entry) => Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: AppSurfaceCard(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  onTap: () {
                                    setState(() {
                                      _selected = entry;
                                      _query = '';
                                      _searchController.clear();
                                      _errorText = null;
                                    });
                                    scheduleDraftSave();
                                  },
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          entry.product.name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      StatusPill(
                                        label: DecimalUtils.formatQty(
                                          entry.effectiveStock,
                                          unitType: entry.product.unitType,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            )
                            .toList(growable: false),
                      );
                    },
                  ),
                ],
                if (_selected != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  AppSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _selected!.product.name,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            StatusPill(
                              label:
                                  '${AppStringsUz.systemStockLabel}: ${DecimalUtils.formatQty(_selected!.effectiveStock, unitType: _selected!.product.unitType)}',
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        TextField(
                          controller: _actualController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          style: AppTypography.tabular(
                            const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          inputFormatters: [
                            DecimalTextInputFormatter(decimalRange: 3),
                          ],
                          onChanged: (_) {
                            setState(() => _errorText = null);
                            scheduleDraftSave();
                          },
                          decoration: InputDecoration(
                            labelText:
                                '${AppStringsUz.actualStockLabel} (${_selected!.product.unitType})',
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (_selected!.effectiveStock >= Decimal.zero)
                              ActionChip(
                                label: Text(
                                  'Tizimdagidek (${DecimalUtils.formatQty(_selected!.effectiveStock)})',
                                ),
                                onPressed: () {
                                  _actualController.text =
                                      DecimalUtils.formatQty(
                                        _selected!.effectiveStock,
                                      );
                                  setState(() => _errorText = null);
                                  scheduleDraftSave();
                                },
                              ),
                            ActionChip(
                              label: const Text('0 ga tushirish'),
                              onPressed: () {
                                _actualController.text = '0';
                                setState(() => _errorText = null);
                                scheduleDraftSave();
                              },
                            ),
                            if (_selected!.product.packageQty > Decimal.one)
                              FilterChip(
                                label: Text(
                                  '${_selected!.product.packageName ?? 'Qadoq'} + dona',
                                ),
                                selected: _showPackCounter,
                                onSelected: (v) {
                                  setState(() => _showPackCounter = v);
                                  scheduleDraftSave();
                                },
                              ),
                          ],
                        ),
                        if (_showPackCounter &&
                            _selected!.product.packageQty > Decimal.one) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _packCountController,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  inputFormatters: [
                                    DecimalTextInputFormatter(decimalRange: 3),
                                  ],
                                  onChanged: (_) => _recalcFromPackCounter(),
                                  decoration: InputDecoration(
                                    labelText:
                                        'Nechta ${_selected!.product.packageName ?? 'qadoq'}?',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _looseCountController,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  inputFormatters: [
                                    DecimalTextInputFormatter(decimalRange: 3),
                                  ],
                                  onChanged: (_) => _recalcFromPackCounter(),
                                  decoration: InputDecoration(
                                    labelText:
                                        'Ochiq (${_selected!.product.unitType})',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (diff != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: diff == Decimal.zero
                                  ? AppColors.surfaceSubtle
                                  : (diff > Decimal.zero
                                        ? AppColors.emeraldBg
                                        : AppColors.crimsonBg),
                              borderRadius: BorderRadius.circular(AppRadius.md),
                              border: Border.all(
                                color: diff == Decimal.zero
                                    ? AppColors.border
                                    : (diff > Decimal.zero
                                          ? AppColors.emeraldBorder
                                          : AppColors.crimsonBorder),
                              ),
                            ),
                            child: Text(
                              '${AppStringsUz.diffLabel}: ${diff > Decimal.zero ? '+' : ''}${DecimalUtils.formatQty(diff, unitType: _selected!.product.unitType)}',
                              style: AppTypography.tabular(
                                TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                  color: diff == Decimal.zero
                                      ? AppColors.inkSecondary
                                      : (diff > Decimal.zero
                                            ? AppColors.emeraldInk
                                            : AppColors.crimsonInk),
                                ),
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.md),
                        TextField(
                          controller: _noteController,
                          onChanged: (_) => scheduleDraftSave(),
                          decoration: const InputDecoration(labelText: 'Izoh'),
                        ),
                        if (_errorText != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          AppAlertBanner(
                            message: _errorText!,
                            tone: AppAlertTone.danger,
                          ),
                        ],
                        const SizedBox(height: AppSpacing.lg),
                        TactilePress(
                          enabled: !_submitting,
                          child: FilledButton(
                            onPressed: _submitting ? null : _submit,
                            child: const Text(
                              AppStringsUz.confirmAdjustmentButton,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else if (_query.trim().isEmpty) ...[
                  negProductsAsync.when(
                    data: (negList) {
                      if (negList.isEmpty) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.md),
                        child: AppSectionCard(
                          title:
                              'Manfiy qoldiqlarni tuzatish (${negList.length})',
                          child: Column(
                            children: negList
                                .map(
                                  (entry) => Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: AppSurfaceCard(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 10,
                                      ),
                                      backgroundColor: AppColors.crimsonBg,
                                      borderColor: AppColors.crimsonBorder,
                                      onTap: () {
                                        setState(() {
                                          _selected = entry;
                                          _actualController.clear();
                                          _packCountController.clear();
                                          _looseCountController.clear();
                                          _showPackCounter = false;
                                          _errorText = null;
                                        });
                                        scheduleDraftSave();
                                      },
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              entry.product.name,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.inkPrimary,
                                              ),
                                            ),
                                          ),
                                          StatusPill(
                                            label: DecimalUtils.formatQty(
                                              entry.effectiveStock,
                                              unitType: entry.product.unitType,
                                            ),
                                            tone: StatusTone.danger,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                )
                                .toList(growable: false),
                          ),
                        ),
                      );
                    },
                    loading: () => const SizedBox.shrink(),
                    error: (_, _) => const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
