import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_input_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/draft_form_mixin.dart';
import '../../../core/utils/money_input_formatter.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../core/widgets/money_field.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/catalog_providers.dart';
import '../../../data/remote/catalog_api.dart';
import '../../../sync/sync_engine.dart';
import '../../inventory/domain/receipt_cost_calculator.dart';
import '../../inventory/domain/receipt_models.dart';
import '../../inventory/presentation/inventory_controller.dart';
import '../../scanner/presentation/android_camera_scanner.dart';
import '../domain/unit_presets.dart';
import 'widgets/package_editor.dart';

class ProductFormScreen extends ConsumerStatefulWidget {
  const ProductFormScreen({
    this.productId,
    this.initialBarcode,
    this.backRoute = '/owner/inventory',
    super.key,
  });

  final String? productId;
  final String? initialBarcode;
  final String backRoute;

  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen>
    with DraftFormMixin<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _barcodeController = TextEditingController();
  final _shortCodeController = TextEditingController();
  final _packageNameController = TextEditingController();
  final _packageQtyController = TextEditingController(text: '1');
  final _costPriceController = TextEditingController();
  final _sellingPriceController = TextEditingController();
  final _minStockController = TextEditingController(text: '0');
  final _initialStockController = TextEditingController();

  String? _categoryId;
  String _unitType = 'pcs';
  bool _hasPackage = false;
  bool _initialStockByPackage = false;
  DateTime? _expiryDate;
  Decimal? _existingStock;
  bool _isQuickPick = false;
  bool _loadingExisting = false;
  bool _submitting = false;
  String? _errorText;

  bool get _isEditing => widget.productId != null;

  @override
  String get draftKey => 'product_form:${widget.productId ?? 'new'}';

  @override
  bool get draftEnabled =>
      !_isEditing &&
      (widget.initialBarcode == null || widget.initialBarcode!.trim().isEmpty);

  @override
  Map<String, dynamic> collectDraft() => {
    'name': _nameController.text,
    'barcode': _barcodeController.text,
    'shortCode': _shortCodeController.text,
    'packageName': _packageNameController.text,
    if (_hasPackage || _packageQtyController.text != '1')
      'packageQty': _packageQtyController.text,
    'costPrice': _costPriceController.text,
    'sellingPrice': _sellingPriceController.text,
    if (_minStockController.text != '0') 'minStock': _minStockController.text,
    'initialStock': _initialStockController.text,
    'categoryId': _categoryId,
    if (_unitType != 'pcs') 'unitType': _unitType,
    'hasPackage': _hasPackage,
    'initialStockByPackage': _initialStockByPackage,
    'expiryDate': _expiryDate?.toIso8601String(),
    'isQuickPick': _isQuickPick,
  };

  @override
  void applyDraft(Map<String, dynamic> data) {
    String str(String key) => (data[key] as String?) ?? '';
    _nameController.text = str('name');
    _barcodeController.text = str('barcode');
    _shortCodeController.text = str('shortCode');
    _packageNameController.text = str('packageName');
    final packageQty = str('packageQty');
    if (packageQty.isNotEmpty) _packageQtyController.text = packageQty;
    _costPriceController.text = MoneyInputFormatter.format(str('costPrice'));
    _sellingPriceController.text = MoneyInputFormatter.format(
      str('sellingPrice'),
    );
    final minStock = str('minStock');
    if (minStock.isNotEmpty) _minStockController.text = minStock;
    _initialStockController.text = str('initialStock');
    _categoryId = data['categoryId'] as String?;
    _unitType = (data['unitType'] as String?) ?? 'pcs';
    _hasPackage = (data['hasPackage'] as bool?) ?? false;
    _initialStockByPackage = (data['initialStockByPackage'] as bool?) ?? false;
    final rawExpiry = data['expiryDate'] as String?;
    _expiryDate = rawExpiry == null ? null : DateTime.tryParse(rawExpiry);
    _isQuickPick = (data['isQuickPick'] as bool?) ?? false;
  }

  String _formatExpiryDate(DateTime d) {
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialBarcode != null) {
      _barcodeController.text = widget.initialBarcode!;
    }
    if (_isEditing) {
      unawaited(_loadProduct(widget.productId!));
    } else {
      unawaited(restoreDraft());
    }
  }

  @override
  void dispose() {
    disposeDraft();
    _nameController.dispose();
    _barcodeController.dispose();
    _shortCodeController.dispose();
    _packageNameController.dispose();
    _packageQtyController.dispose();
    _costPriceController.dispose();
    _sellingPriceController.dispose();
    _minStockController.dispose();
    _initialStockController.dispose();
    super.dispose();
  }

  Future<void> _loadProduct(String id) async {
    setState(() => _loadingExisting = true);
    final entry = await ref
        .read(appDatabaseProvider)
        .productDao
        .watchProductById(id)
        .first;
    if (!mounted) return;
    if (entry != null) {
      final p = entry.product;
      _nameController.text = p.name;
      _barcodeController.text = p.barcode ?? '';
      _shortCodeController.text = p.shortCode ?? '';
      _packageNameController.text = p.packageName ?? '';
      _packageQtyController.text = DecimalUtils.formatQty(p.packageQty);
      _costPriceController.text = p.costPrice == null
          ? ''
          : MoneyInputFormatter.format(
              DecimalUtils.toInputMoneyString(p.costPrice!),
            );
      _sellingPriceController.text = MoneyInputFormatter.format(
        DecimalUtils.toInputMoneyString(p.sellingPrice),
      );
      _minStockController.text = DecimalUtils.formatQty(p.minStock);
      _categoryId = p.categoryId;
      _unitType = p.unitType;
      _hasPackage =
          p.packageQty > Decimal.one ||
          (p.packageName != null && p.packageName!.trim().isNotEmpty);
      _existingStock = entry.effectiveStock;
      _isQuickPick = p.isQuickPick;
    }
    setState(() => _loadingExisting = false);
  }

  void _onUnitTypeChanged(String next) {
    if (next == _unitType) return;
    setState(() {
      _unitType = next;
      _initialStockByPackage = false;
      if (_hasPackage &&
          (_packageNameController.text.trim().isEmpty ||
              UnitSpec.isPresetPackName(_packageNameController.text))) {
        _packageNameController.clear();
        _packageQtyController.clear();
      }
      _errorText = null;
    });
    scheduleDraftSave();
  }

  Future<void> _scanBarcode() async {
    final code = await showSingleBarcodeScannerSheet(context);
    if (code != null && mounted) {
      setState(() => _barcodeController.text = code);
      scheduleDraftSave();
    }
  }

  Future<void> _createCategoryDialog() async {
    final createdName = await showDialog<String>(
      context: context,
      builder: (_) => const _CreateCategoryDialog(),
    );

    if (createdName == null || createdName.isEmpty || !mounted) return;
    try {
      final created = await ref
          .read(catalogApiProvider)
          .createCategory(name: createdName);
      await ref.read(syncEngineProvider.notifier).requestSync();
      if (mounted) {
        setState(() => _categoryId = created['id'] as String?);
        scheduleDraftSave();
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStringsUz.unknownError)),
        );
      }
    }
  }

  Future<void> _save() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final spec = UnitSpec.forType(_unitType);
    Decimal packageQty = Decimal.one;
    String packageName = '';
    if (_hasPackage) {
      final parsedPack = DecimalUtils.tryParse(_packageQtyController.text);
      if (parsedPack == null || parsedPack <= Decimal.one) {
        setState(
          () => _errorText =
              'Qadoq ichidagi miqdor 1 dan katta bo\'lishi kerak (yoki qadoqni o\'chiring)',
        );
        return;
      }
      packageQty = DecimalUtils.roundQty(parsedPack);
      final rawName = _packageNameController.text.trim();
      packageName = rawName.isEmpty ? spec.defaultPackageName : rawName;
    }

    final rawCostText = _costPriceController.text.trim();
    final costPrice = rawCostText.isEmpty
        ? Decimal.zero
        : DecimalUtils.tryParse(rawCostText);
    if (costPrice == null || costPrice < Decimal.zero) {
      setState(() => _errorText = 'Tannarxni to\'g\'ri kiriting');
      return;
    }

    final sellingPrice = DecimalUtils.tryParse(_sellingPriceController.text);
    final rawMinText = _minStockController.text.trim();
    final minStock = rawMinText.isEmpty
        ? Decimal.zero
        : DecimalUtils.tryParse(rawMinText);
    if (minStock == null || minStock < Decimal.zero) {
      setState(() => _errorText = 'Kam qolish chegarasini to\'g\'ri kiriting');
      return;
    }

    if (sellingPrice == null || sellingPrice <= Decimal.zero) {
      setState(() => _errorText = 'Sotuv narxi 0 dan katta bo\'lishi shart');
      return;
    }

    Decimal? initialInputQty;
    if (!_isEditing && _initialStockController.text.trim().isNotEmpty) {
      initialInputQty = DecimalUtils.tryParse(_initialStockController.text);
      if (initialInputQty == null || initialInputQty < Decimal.zero) {
        setState(
          () => _errorText =
              'Boshlang\'ich qoldiq 0 yoki undan katta bo\'lishi kerak',
        );
        return;
      }
    }

    if (!_isEditing &&
        _expiryDate != null &&
        (initialInputQty == null || initialInputQty <= Decimal.zero)) {
      setState(
        () => _errorText =
            'Yaroqlilik muddati ko\'rsatilganda boshlang\'ich qoldiq 0 dan katta bo\'lishi kerak',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    final req = ProductUpsertRequest(
      categoryId: _categoryId,
      barcode: _barcodeController.text,
      shortCode: _shortCodeController.text,
      name: _nameController.text,
      unitType: _unitType,
      packageName: packageName,
      packageQty: packageQty,
      costPrice: costPrice,
      sellingPrice: sellingPrice,
      minStock: minStock,
      isQuickPick: _isQuickPick,
    );

    try {
      final api = ref.read(catalogApiProvider);
      Map<String, dynamic>? created;
      if (_isEditing) {
        await api.updateProduct(widget.productId!, req);
      } else {
        created = await api.createProduct(req);
      }
      await ref.read(syncEngineProvider.notifier).requestSync();
      await ref.read(syncEngineProvider.notifier).waitUntilIdle();
      await clearDraft();

      String snackMessage = _isEditing
          ? 'Tovar yangilandi!'
          : 'Yangi tovar qo\'shildi!';

      if (!_isEditing &&
          initialInputQty != null &&
          initialInputQty > Decimal.zero) {
        final createdId = created?['id'] as String?;
        if (createdId != null && createdId.isNotEmpty) {
          final usePkgMode =
              _initialStockByPackage && _hasPackage && packageQty > Decimal.one;
          final costCalc = ReceiptCostCalculator.compute(
            mode: usePkgMode ? ReceiptInputMode.package : ReceiptInputMode.unit,
            basis: ReceiptCostBasis.perUnit,
            inputQty: initialInputQty,
            packQty: usePkgMode ? packageQty : Decimal.one,
            rawCost: costPrice,
          );
          final resolvedInputCost = costCalc == null
              ? Decimal.zero
              : (usePkgMode ? costCalc.perPackage : costCalc.perUnit);
          final draft = ReceiptLineDraft(
            productId: createdId,
            productName: _nameController.text.trim(),
            unitType: _unitType,
            packageName: packageName.isEmpty ? null : packageName,
            packageQty: packageQty,
            inputMode: usePkgMode
                ? ReceiptInputMode.package
                : ReceiptInputMode.unit,
            inputQty: DecimalUtils.roundQty(initialInputQty),
            inputCost: resolvedInputCost,
            originalLineTotal: costCalc?.originalLineTotal,
            expiryDate: _expiryDate,
          );
          try {
            final receiptRes = await ref
                .read(inventoryControllerProvider)
                .submitOfflineReceipt(
                  lines: [draft],
                  supplierNote: "Boshlang'ich qoldiq",
                );
            final qtyLabel = DecimalUtils.formatQty(
              draft.resolvedBaseQty,
              unitType: _unitType,
            );
            snackMessage = switch (receiptRes.status) {
              ReceiptSubmitStatus.synced =>
                'Tovar qo\'shildi va +$qtyLabel omborga kirim qilindi!',
              ReceiptSubmitStatus.queuedOffline =>
                'Tovar qo\'shildi, boshlang\'ich qoldiq (+$qtyLabel) sinxron navbatiga qo\'shildi!',
              ReceiptSubmitStatus.syncError =>
                'Tovar qo\'shildi, lekin kirim sinxronlanmadi: ${receiptRes.errorMessage ?? 'xatolik'}',
            };
          } catch (_) {
            snackMessage =
                'Tovar qo\'shildi, lekin boshlang\'ich qoldiq kiritilmadi — Kirim sahifasidan qo\'shing';
          }
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(snackMessage)));
        context.go(widget.backRoute);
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

  Future<void> _deleteProduct() async {
    if (_submitting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Tovarni o\'chirish'),
        content: const Text(
          'Tovar katalogdan o\'chiriladi (eski cheklarda saqlanib qoladi). Davom etasizmi?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text(AppStringsUz.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.crimson),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text(AppStringsUz.deleteEvent),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _submitting = true);
    try {
      await ref.read(catalogApiProvider).deleteProduct(widget.productId!);
      await ref.read(syncEngineProvider.notifier).requestSync();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Tovar o\'chirildi!')));
        context.go(widget.backRoute);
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

  void _applyMarkupPercent(int percent) {
    unawaited(HapticFeedback.selectionClick());
    final cost = DecimalUtils.tryParse(_costPriceController.text);
    if (cost == null || cost <= Decimal.zero) return;
    final factor = Decimal.fromInt(100 + percent);
    final rawSelling = DecimalUtils.divideAndRound(
      cost * factor,
      Decimal.fromInt(100),
      2,
    );
    final hundred = Decimal.fromInt(100);
    final rounded100 =
        DecimalUtils.roundHalfUp(
          DecimalUtils.divideAndRound(rawSelling, hundred, 4),
          0,
        ) *
        hundred;
    _sellingPriceController.text = DecimalUtils.toInputMoneyString(
      DecimalUtils.roundMoney(rounded100),
    );
    setState(() {});
    scheduleDraftSave();
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingExisting) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) context.go(widget.backRoute);
        },
        child: Column(
          children: [
            AppSubPageHeader(
              title: AppStringsUz.editProductTitle,
              onBack: () => context.go(widget.backRoute),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: const [
                  AppSkeletonBox(height: 210, radius: AppRadius.lg),
                  SizedBox(height: AppSpacing.md),
                  AppSkeletonBox(height: 140, radius: AppRadius.lg),
                  SizedBox(height: AppSpacing.md),
                  AppSkeletonBox(height: 180, radius: AppRadius.lg),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final categoriesAsync = ref.watch(activeCategoriesProvider);
    final spec = UnitSpec.forType(_unitType);
    final parsedPackQty = DecimalUtils.tryParse(_packageQtyController.text);
    final packNameDisplay = _packageNameController.text.trim().isEmpty
        ? spec.defaultPackageName
        : _packageNameController.text.trim();
    final parsedCost = DecimalUtils.tryParse(_costPriceController.text);
    final parsedSelling = DecimalUtils.tryParse(_sellingPriceController.text);
    final showMarkup = parsedCost != null && parsedCost > Decimal.zero;
    final profit = showMarkup && parsedSelling != null
        ? DecimalUtils.roundMoney(parsedSelling - parsedCost)
        : null;
    final marginPct =
        profit != null && parsedSelling != null && parsedSelling > Decimal.zero
        ? DecimalUtils.divideAndRound(
            profit * Decimal.fromInt(100),
            parsedSelling,
            1,
          )
        : null;

    final canUsePkgInitial =
        _hasPackage && parsedPackQty != null && parsedPackQty > Decimal.one;
    final usePkgInitial = canUsePkgInitial && _initialStockByPackage;
    final parsedInitialInput = DecimalUtils.tryParse(
      _initialStockController.text,
    );
    final initialBaseQty =
        parsedInitialInput != null && parsedInitialInput > Decimal.zero
        ? DecimalUtils.roundQty(
            usePkgInitial
                ? parsedInitialInput * parsedPackQty
                : parsedInitialInput,
          )
        : null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go(widget.backRoute);
      },
      child: Form(
        key: _formKey,
        child: Column(
          children: [
            AppSubPageHeader(
              title: _isEditing
                  ? AppStringsUz.editProductTitle
                  : AppStringsUz.newProductButton,
              onBack: () => context.go(widget.backRoute),
              trailing: _isEditing
                  ? FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 38),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        textStyle: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: _submitting ? null : _save,
                      child: const Text(AppStringsUz.save),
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
                  AppSectionCard(
                    title: 'Asosiy ma\'lumotlar',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: _nameController,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.next,
                          onChanged: (_) => scheduleDraftSave(),
                          decoration: const InputDecoration(
                            labelText: 'Mahsulot nomi *',
                          ),
                          validator: (v) => v == null || v.trim().isEmpty
                              ? 'Mahsulot nomini kiriting'
                              : null,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _barcodeController,
                                textInputAction: TextInputAction.next,
                                onChanged: (_) => scheduleDraftSave(),
                                decoration: const InputDecoration(
                                  labelText: 'Shtrix-kod',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filledTonal(
                              tooltip: AppStringsUz.scannerOpen,
                              onPressed: _scanBarcode,
                              icon: const Icon(Icons.qr_code_scanner_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          controller: _shortCodeController,
                          textInputAction: TextInputAction.next,
                          onChanged: (_) => scheduleDraftSave(),
                          decoration: const InputDecoration(
                            labelText: 'Tezkor kod (PLU)',
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        categoriesAsync.when(
                          loading: () => const SizedBox.shrink(),
                          error: (_, _) => const SizedBox.shrink(),
                          data: (cats) {
                            final validCategory =
                                cats.any((c) => c.id == _categoryId)
                                ? _categoryId
                                : null;
                            return Row(
                              children: [
                                Expanded(
                                  child: DropdownButtonFormField<String?>(
                                    initialValue: validCategory,
                                    decoration: const InputDecoration(
                                      labelText: 'Toifa',
                                    ),
                                    items: [
                                      const DropdownMenuItem<String?>(
                                        value: null,
                                        child: Text('Toifasiz'),
                                      ),
                                      ...cats.map(
                                        (c) => DropdownMenuItem<String?>(
                                          value: c.id,
                                          child: Text(c.name),
                                        ),
                                      ),
                                    ],
                                    onChanged: (val) {
                                      setState(() => _categoryId = val);
                                      scheduleDraftSave();
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                IconButton.outlined(
                                  tooltip: 'Yangi toifa',
                                  onPressed: _createCategoryDialog,
                                  icon: const Icon(
                                    Icons.create_new_folder_outlined,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppSectionCard(
                    title: 'O\'lchov va ulgurji qadoq',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment<String>(
                              value: 'pcs',
                              label: Text('Dona'),
                            ),
                            ButtonSegment<String>(
                              value: 'kg',
                              label: Text('Kg'),
                            ),
                            ButtonSegment<String>(
                              value: 'l',
                              label: Text('Litr'),
                            ),
                          ],
                          selected: <String>{_unitType},
                          onSelectionChanged: (sel) =>
                              _onUnitTypeChanged(sel.first),
                        ),
                        const SizedBox(height: 6),
                        PackageEditor(
                          unitType: _unitType,
                          hasPackage: _hasPackage,
                          onHasPackageChanged: (val) {
                            setState(() {
                              _hasPackage = val;
                              if (!val) _initialStockByPackage = false;
                              _errorText = null;
                            });
                            scheduleDraftSave();
                          },
                          nameController: _packageNameController,
                          qtyController: _packageQtyController,
                          onChanged: () {
                            if (!mounted) return;
                            setState(() => _errorText = null);
                            scheduleDraftSave();
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppSectionCard(
                    title: 'Narx va zaxira',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final costField = MoneyField(
                              controller: _costPriceController,
                              onChanged: (_) {
                                setState(() {});
                                scheduleDraftSave();
                              },
                              labelText:
                                  '1 ${spec.shortLabel} tannarxi (so\'m)',
                            );
                            final sellingField = MoneyField(
                              controller: _sellingPriceController,
                              onChanged: (_) {
                                setState(() {});
                                scheduleDraftSave();
                              },
                              labelText:
                                  '1 ${spec.shortLabel} sotuv narxi (so\'m) *',
                              validator: (v) {
                                final parsed = DecimalUtils.tryParse(v);
                                if (parsed == null || parsed <= Decimal.zero) {
                                  return 'Narx kiriting (> 0)';
                                }
                                return null;
                              },
                            );
                            if (constraints.maxWidth < 420) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  costField,
                                  const SizedBox(height: AppSpacing.md),
                                  sellingField,
                                ],
                              );
                            }
                            return Row(
                              children: [
                                Expanded(child: costField),
                                const SizedBox(width: 8),
                                Expanded(child: sellingField),
                              ],
                            );
                          },
                        ),
                        if (_hasPackage &&
                            parsedPackQty != null &&
                            parsedPackQty > Decimal.one &&
                            parsedCost != null &&
                            parsedCost > Decimal.zero) ...[
                          const SizedBox(height: 6),
                          Text(
                            '1 $packNameDisplay (${DecimalUtils.formatQty(parsedPackQty, unitType: _unitType)}) tannarxi ≈ ${DecimalUtils.formatUzs(DecimalUtils.roundMoney(parsedCost * parsedPackQty))}',
                            style: AppTypography.tabular(
                              const TextStyle(
                                fontSize: 12,
                                color: AppColors.inkSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        if (showMarkup) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [15, 20, 25, 30]
                                .map(
                                  (pct) => ActionChip(
                                    label: Text('+$pct%'),
                                    onPressed: () => _applyMarkupPercent(pct),
                                  ),
                                )
                                .toList(growable: false),
                          ),
                        ],
                        if (profit != null) ...[
                          const SizedBox(height: 10),
                          AppAlertBanner(
                            message: profit < Decimal.zero
                                ? 'Zarar: ${DecimalUtils.formatUzs(profit)} (sotuv tannarxdan past)'
                                : 'Foyda: +${DecimalUtils.formatUzs(profit)}'
                                      '${marginPct != null ? ' • $marginPct% marja' : ''}',
                            tone: profit < Decimal.zero
                                ? AppAlertTone.danger
                                : AppAlertTone.success,
                          ),
                        ],
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          controller: _minStockController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            DecimalTextInputFormatter(decimalRange: 3),
                          ],
                          onChanged: (_) => scheduleDraftSave(),
                          decoration: InputDecoration(
                            labelText:
                                'Kam qolish chegarasi (${spec.shortLabel})',
                          ),
                        ),
                        const SizedBox(height: 8),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _isQuickPick,
                          onChanged: (val) {
                            setState(() => _isQuickPick = val);
                            scheduleDraftSave();
                          },
                          title: const Text('Tezkor tugmaga qo\'shish'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (!_isEditing)
                    AppSectionCard(
                      title: 'Boshlang\'ich qoldiq (ixtiyoriy)',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Do\'konda hozir bor bo\'lsa kiriting.',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppColors.inkSecondary,
                            ),
                          ),
                          if (canUsePkgInitial) ...[
                            const SizedBox(height: 10),
                            SegmentedButton<bool>(
                              segments: [
                                ButtonSegment<bool>(
                                  value: false,
                                  label: Text(spec.shortLabel),
                                ),
                                ButtonSegment<bool>(
                                  value: true,
                                  label: Text(
                                    '$packNameDisplay (${DecimalUtils.formatQty(parsedPackQty)} ${spec.shortLabel})',
                                  ),
                                ),
                              ],
                              selected: <bool>{_initialStockByPackage},
                              onSelectionChanged: (sel) {
                                setState(
                                  () => _initialStockByPackage = sel.first,
                                );
                                scheduleDraftSave();
                              },
                            ),
                          ],
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: _initialStockController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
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
                                  'Hozirgi qoldiq (${usePkgInitial ? packNameDisplay : spec.shortLabel})',
                              hintText: '0',
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children:
                                (usePkgInitial
                                        ? [1, 2, 3, 5]
                                        : spec.unitQuickStockChips)
                                    .map(
                                      (n) => ActionChip(
                                        label: Text(
                                          '$n ${usePkgInitial ? packNameDisplay : spec.shortLabel}',
                                        ),
                                        onPressed: () {
                                          _initialStockController.text = '$n';
                                          setState(() => _errorText = null);
                                          scheduleDraftSave();
                                        },
                                      ),
                                    )
                                    .toList(growable: false),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () async {
                                    final now = DateTime.now();
                                    final picked = await showDatePicker(
                                      context: context,
                                      initialDate:
                                          _expiryDate ??
                                          now.add(const Duration(days: 30)),
                                      firstDate: now.subtract(
                                        const Duration(days: 365),
                                      ),
                                      lastDate: now.add(
                                        const Duration(days: 3650),
                                      ),
                                    );
                                    if (picked != null && mounted) {
                                      setState(() {
                                        _expiryDate = DateTime(
                                          picked.year,
                                          picked.month,
                                          picked.day,
                                        );
                                        _errorText = null;
                                      });
                                      scheduleDraftSave();
                                    }
                                  },
                                  icon: const Icon(
                                    Icons.event_outlined,
                                    size: 18,
                                  ),
                                  label: Text(
                                    _expiryDate == null
                                        ? 'Yaroqlilik muddati (ixtiyoriy)'
                                        : 'Muddat: ${_formatExpiryDate(_expiryDate!)}',
                                  ),
                                ),
                              ),
                              if (_expiryDate != null)
                                IconButton(
                                  icon: const Icon(Icons.clear, size: 18),
                                  tooltip: 'Muddatni tozalash',
                                  onPressed: () {
                                    setState(() {
                                      _expiryDate = null;
                                      _errorText = null;
                                    });
                                    scheduleDraftSave();
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: const [
                              (label: '+1 oy', days: 30),
                              (label: '+3 oy', days: 90),
                              (label: '+6 oy', days: 180),
                              (label: '+1 yil', days: 365),
                            ]
                                .map(
                                  (preset) => ActionChip(
                                    label: Text(preset.label),
                                    onPressed: () {
                                      unawaited(HapticFeedback.selectionClick());
                                      final d = DateTime.now().add(
                                        Duration(days: preset.days),
                                      );
                                      setState(() {
                                        _expiryDate = DateTime(
                                          d.year,
                                          d.month,
                                          d.day,
                                        );
                                        _errorText = null;
                                      });
                                      scheduleDraftSave();
                                    },
                                  ),
                                )
                                .toList(growable: false),
                          ),
                          if (_expiryDate != null &&
                              initialBaseQty == null) ...[
                            const SizedBox(height: 10),
                            const AppAlertBanner(
                              message:
                                  'Yaroqlilik muddati saqlanishi uchun boshlang\'ich qoldiqni ham kiriting (0 dan katta).',
                              tone: AppAlertTone.warning,
                            ),
                          ],
                          if (initialBaseQty != null) ...[
                            const SizedBox(height: 10),
                            AppAlertBanner(
                              message:
                                  'Omborga darhol qo\'shiladi: +${DecimalUtils.formatQty(initialBaseQty, unitType: _unitType)}'
                                  '${usePkgInitial && parsedInitialInput != null ? ' (${DecimalUtils.formatQty(parsedInitialInput)} $packNameDisplay)' : ''}'
                                  '${_expiryDate != null ? ' • Muddat: ${_formatExpiryDate(_expiryDate!)}' : ''}',
                              tone: AppAlertTone.success,
                            ),
                          ],
                        ],
                      ),
                    )
                  else if (_existingStock != null)
                    AppSectionCard(
                      title: 'Ombor qoldig\'i',
                      trailing: StatusPill(
                        label: DecimalUtils.formatQty(
                          _existingStock!,
                          unitType: _unitType,
                        ),
                        tone: _existingStock! < Decimal.zero
                            ? StatusTone.danger
                            : (_existingStock! <=
                                      (DecimalUtils.tryParse(
                                            _minStockController.text,
                                          ) ??
                                          Decimal.zero)
                                  ? StatusTone.warning
                                  : StatusTone.success),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => context.go(
                                '/owner/inventory/receipt?productId=${widget.productId}',
                              ),
                              icon: const Icon(
                                Icons.add_box_outlined,
                                size: 18,
                              ),
                              label: const Text('Kirim qilish'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => context.go(
                                '/owner/inventory/stocktaking?productId=${widget.productId}',
                              ),
                              icon: const Icon(
                                Icons.fact_check_outlined,
                                size: 18,
                              ),
                              label: const Text('Reviziya'),
                            ),
                          ),
                        ],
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
                      onPressed: _submitting ? null : _save,
                      child: _submitting
                          ? const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                ),
                                SizedBox(width: 10),
                                Text('Saqlanmoqda...'),
                              ],
                            )
                          : const Text(AppStringsUz.save),
                    ),
                  ),
                  if (_isEditing) ...[
                    const SizedBox(height: AppSpacing.xl),
                    const Divider(height: 1, color: AppColors.border),
                    const SizedBox(height: AppSpacing.md),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.crimson,
                        side: const BorderSide(color: AppColors.crimsonBorder),
                        backgroundColor: AppColors.crimsonBg,
                      ),
                      onPressed: _submitting ? null : _deleteProduct,
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('Tovarni o\'chirish'),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateCategoryDialog extends StatefulWidget {
  const _CreateCategoryDialog();

  @override
  State<_CreateCategoryDialog> createState() => _CreateCategoryDialogState();
}

class _CreateCategoryDialogState extends State<_CreateCategoryDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Yangi toifa'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Toifa nomi'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(AppStringsUz.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
          child: const Text(AppStringsUz.save),
        ),
      ],
    );
  }
}
