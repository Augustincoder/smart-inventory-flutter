import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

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
import '../../products/domain/unit_presets.dart';
import '../../scanner/presentation/android_camera_scanner.dart';
import 'inventory_controller.dart';

final _stocktakingNegativeProvider =
    Provider.autoDispose<AsyncValue<List<ProductWithEffectiveStock>>>((ref) {
      return ref.watch(activeProductsProvider).whenData(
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

  static const _uuid = Uuid();
  String _query = '';
  ProductWithEffectiveStock? _selected;
  int? _expectedVersion;
  Decimal? _baselineStock;
  DateTime? _countedAt;
  String _idempotencyKey = 'adj-${const Uuid().v4()}';
  String? _errorText;
  bool _submitting = false;
  int _auditedCount = 0;
  bool _showPackCounter = false;

  @override
  String get draftKey => 'stocktaking:new';

  @override
  bool get draftEnabled => widget.initialProductId == null;

  void _selectProduct(ProductWithEffectiveStock entry) {
    setState(() {
      _selected = entry;
      _expectedVersion = entry.product.version;
      _baselineStock = entry.effectiveStock;
      _countedAt = DateTime.now().toUtc();
      _idempotencyKey = 'adj-${_uuid.v4()}';
      _query = '';
      _searchController.clear();
      _actualController.clear();
      _packCountController.clear();
      _looseCountController.clear();
      _showPackCounter = false;
      _errorText = null;
    });
    scheduleDraftSave();
  }

  void _clearSelection() {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _selected = null;
      _expectedVersion = null;
      _baselineStock = null;
      _countedAt = null;
      _actualController.clear();
      _packCountController.clear();
      _looseCountController.clear();
      _showPackCounter = false;
      _errorText = null;
    });
    scheduleDraftSave();
  }

  void _bumpActual(Decimal delta) {
    unawaited(HapticFeedback.selectionClick());
    final current =
        DecimalUtils.tryParse(_actualController.text) ??
        (_selected != null && _selected!.effectiveStock > Decimal.zero
            ? _selected!.effectiveStock
            : Decimal.zero);
    final nextRaw = DecimalUtils.roundQty(current + delta);
    final next = nextRaw < Decimal.zero ? Decimal.zero : nextRaw;
    _actualController.text = DecimalUtils.formatQty(next);
    _countedAt = DateTime.now().toUtc();
    setState(() => _errorText = null);
    scheduleDraftSave();
  }

  @override
  Map<String, dynamic> collectDraft() => {
    'selectedProductId': _selected?.product.id,
    'expectedVersion': _expectedVersion,
    'baselineStock': _baselineStock?.toString(),
    'countedAt': _countedAt?.toIso8601String(),
    'idempotencyKey': _idempotencyKey,
    'actual': _actualController.text,
    'packCount': _packCountController.text,
    'looseCount': _looseCountController.text,
    'note': _noteController.text,
    'showPackCounter': _showPackCounter,
    'auditedCount': _auditedCount,
  };

  @override
  void applyDraft(Map<String, dynamic> data) {
    final savedIdemp = data['idempotencyKey'] as String?;
    if (savedIdemp != null && savedIdemp.isNotEmpty) {
      _idempotencyKey = savedIdemp;
    }
    _expectedVersion = data['expectedVersion'] as int?;
    final rawBase = data['baselineStock'] as String?;
    _baselineStock = rawBase == null ? null : Decimal.tryParse(rawBase);
    final rawCounted = data['countedAt'] as String?;
    _countedAt = rawCounted == null ? null : DateTime.tryParse(rawCounted);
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
    _countedAt = DateTime.now().toUtc();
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
      setState(() {
        _selected = entry;
        _expectedVersion ??= entry.product.version;
        _baselineStock ??= entry.effectiveStock;
        _countedAt ??= DateTime.now().toUtc();
      });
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
    _selectProduct(found);
  }

  Future<void> _submit() async {
    if (_submitting) return;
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
            idempotencyKey: _idempotencyKey,
            expectedVersion: _expectedVersion,
            baselineStock: _baselineStock,
            countedAt: _countedAt,
          );
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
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
        _expectedVersion = null;
        _baselineStock = null;
        _countedAt = null;
        _idempotencyKey = 'adj-${_uuid.v4()}';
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
      // Refresh selected product snapshot on conflict so user sees fresh stock (INV-09).
      final fresh = await ref
          .read(appDatabaseProvider)
          .productDao
          .watchProductById(selected.product.id)
          .first;
      if (mounted) {
        setState(() {
          if (fresh != null) {
            _selected = fresh;
            _expectedVersion = fresh.product.version;
            _baselineStock = fresh.effectiveStock;
            _countedAt = DateTime.now().toUtc();
            _idempotencyKey = 'adj-${_uuid.v4()}';
          }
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
                    loading: () => const Column(
                      children: [
                        AppSkeletonBox(height: 54, radius: AppRadius.lg),
                        SizedBox(height: 6),
                        AppSkeletonBox(height: 54, radius: AppRadius.lg),
                      ],
                    ),
                    error: (_, _) => const SizedBox.shrink(),
                    data: (results) {
                      if (results.isEmpty) {
                        return const AppSurfaceCard(
                          padding: EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.search_off_rounded,
                                size: 18,
                                color: AppColors.inkMuted,
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  AppStringsUz.scannerProductNotFound,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.inkSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }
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
                                  onTap: () => _selectProduct(entry),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          entry.product.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      StatusPill(
                                        label: DecimalUtils.formatQty(
                                          entry.effectiveStock,
                                          unitType: entry.product.unitType,
                                        ),
                                        tone:
                                            entry.effectiveStock < Decimal.zero
                                            ? StatusTone.danger
                                            : StatusTone.neutral,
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
                  Builder(
                    builder: (context) {
                      final p = _selected!.product;
                      final unitShort = UnitSpec.forType(p.unitType).shortLabel;
                      final isSysNeg = _selected!.effectiveStock < Decimal.zero;
                      final diffBg = diff == null || diff == Decimal.zero
                          ? AppColors.surfaceSubtle
                          : (diff > Decimal.zero
                                ? AppColors.emeraldBg
                                : AppColors.crimsonBg);
                      final diffBorder = diff == null || diff == Decimal.zero
                          ? AppColors.border
                          : (diff > Decimal.zero
                                ? AppColors.emeraldBorder
                                : AppColors.crimsonBorder);
                      final diffInk = diff == null || diff == Decimal.zero
                          ? AppColors.inkSecondary
                          : (diff > Decimal.zero
                                ? AppColors.emeraldInk
                                : AppColors.crimsonInk);

                      return AppSurfaceCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    p.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ),
                                IconButton(
                                  tooltip: AppStringsUz.cancel,
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _clearSelection,
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 20,
                                    color: AppColors.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: isSysNeg
                                          ? AppColors.crimsonBg
                                          : AppColors.surfaceSubtle,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.md,
                                      ),
                                      border: Border.all(
                                        color: isSysNeg
                                            ? AppColors.crimsonBorder
                                            : AppColors.border,
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          AppStringsUz.systemStockLabel,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: AppColors.inkSecondary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          DecimalUtils.formatQty(
                                            _selected!.effectiveStock,
                                            unitType: p.unitType,
                                          ),
                                          style: AppTypography.tabular(
                                            TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w800,
                                              color: isSysNeg
                                                  ? AppColors.crimsonInk
                                                  : AppColors.inkPrimary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: diffBg,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.md,
                                      ),
                                      border: Border.all(color: diffBorder),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          AppStringsUz.diffLabel,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: AppColors.inkSecondary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          diff == null
                                              ? '—'
                                              : '${diff > Decimal.zero ? '+' : ''}${DecimalUtils.formatQty(diff, unitType: p.unitType)}',
                                          style: AppTypography.tabular(
                                            TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w800,
                                              color: diffInk,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.md),
                            TextField(
                              controller: _actualController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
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
                                    '${AppStringsUz.actualStockLabel} ($unitShort)',
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                ActionChip(
                                  label: const Text('-1'),
                                  onPressed: () =>
                                      _bumpActual(Decimal.fromInt(-1)),
                                ),
                                ActionChip(
                                  label: const Text('+1'),
                                  onPressed: () => _bumpActual(Decimal.one),
                                ),
                                ActionChip(
                                  label: const Text('+5'),
                                  onPressed: () =>
                                      _bumpActual(Decimal.fromInt(5)),
                                ),
                                if (_selected!.effectiveStock >= Decimal.zero)
                                  ActionChip(
                                    label: Text(
                                      'Tizimdagidek (${DecimalUtils.formatQty(_selected!.effectiveStock)})',
                                    ),
                                    onPressed: () {
                                      unawaited(
                                        HapticFeedback.selectionClick(),
                                      );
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
                                    unawaited(HapticFeedback.selectionClick());
                                    _actualController.text = '0';
                                    setState(() => _errorText = null);
                                    scheduleDraftSave();
                                  },
                                ),
                                if (p.packageQty > Decimal.one)
                                  FilterChip(
                                    label: Text(
                                      '${p.packageName ?? 'Qadoq'} + $unitShort',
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
                                p.packageQty > Decimal.one) ...[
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
                                        DecimalTextInputFormatter(
                                          decimalRange: 3,
                                        ),
                                      ],
                                      onChanged: (_) =>
                                          _recalcFromPackCounter(),
                                      decoration: InputDecoration(
                                        labelText:
                                            'Nechta ${p.packageName ?? 'qadoq'}?',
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
                                        DecimalTextInputFormatter(
                                          decimalRange: 3,
                                        ),
                                      ],
                                      onChanged: (_) =>
                                          _recalcFromPackCounter(),
                                      decoration: InputDecoration(
                                        labelText: 'Ochiq ($unitShort)',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: AppSpacing.md),
                            TextField(
                              controller: _noteController,
                              onChanged: (_) => scheduleDraftSave(),
                              decoration: const InputDecoration(
                                labelText: 'Izoh',
                              ),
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
                                child: _submitting
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Text(
                                        AppStringsUz.confirmAdjustmentButton,
                                      ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ] else if (_query.trim().isEmpty) ...[
                  negProductsAsync.when(
                    data: (negList) {
                      if (negList.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.lg),
                          child: AppEmptyState(
                            icon: Icons.fact_check_outlined,
                            title: 'Reviziyani boshlang',
                            subtitle:
                                'Shtrix-kodni skanerlang yoki yuqoridan tovar qidiring',
                            actionLabel: AppStringsUz.scannerOpen,
                            onAction: _scanProduct,
                          ),
                        );
                      }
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
                                      onTap: () => _selectProduct(entry),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              entry.product.name,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.inkPrimary,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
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
                    loading: () => const Padding(
                      padding: EdgeInsets.only(top: AppSpacing.md),
                      child: AppSkeletonBox(height: 120, radius: AppRadius.lg),
                    ),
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
