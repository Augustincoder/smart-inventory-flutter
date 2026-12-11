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
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/catalog_providers.dart';
import '../../../data/remote/catalog_api.dart';
import '../../../sync/sync_engine.dart';
import '../../scanner/presentation/android_camera_scanner.dart';

class ProductFormScreen extends ConsumerStatefulWidget {
  const ProductFormScreen({
    this.productId,
    this.initialBarcode,
    super.key,
  });

  final String? productId;
  final String? initialBarcode;

  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _barcodeController = TextEditingController();
  final _shortCodeController = TextEditingController();
  final _packageNameController = TextEditingController();
  final _packageQtyController = TextEditingController(text: '1');
  final _costPriceController = TextEditingController();
  final _sellingPriceController = TextEditingController();
  final _minStockController = TextEditingController(text: '0');

  String? _categoryId;
  String _unitType = 'pcs';
  bool _isQuickPick = false;
  bool _loadingExisting = false;
  bool _submitting = false;
  String? _errorText;

  bool get _isEditing => widget.productId != null;

  @override
  void initState() {
    super.initState();
    if (widget.initialBarcode != null) {
      _barcodeController.text = widget.initialBarcode!;
    }
    if (_isEditing) {
      unawaited(_loadProduct(widget.productId!));
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _barcodeController.dispose();
    _shortCodeController.dispose();
    _packageNameController.dispose();
    _packageQtyController.dispose();
    _costPriceController.dispose();
    _sellingPriceController.dispose();
    _minStockController.dispose();
    super.dispose();
  }

  Future<void> _loadProduct(String id) async {
    setState(() => _loadingExisting = true);
    final entry =
        await ref.read(appDatabaseProvider).productDao.watchProductById(id).first;
    if (!mounted) return;
    if (entry != null) {
      final p = entry.product;
      _nameController.text = p.name;
      _barcodeController.text = p.barcode ?? '';
      _shortCodeController.text = p.shortCode ?? '';
      _packageNameController.text = p.packageName ?? '';
      _packageQtyController.text = DecimalUtils.formatQty(p.packageQty);
      _costPriceController.text =
          p.costPrice == null ? '' : DecimalUtils.toApiMoneyString(p.costPrice!);
      _sellingPriceController.text = DecimalUtils.toApiMoneyString(
        p.sellingPrice,
      );
      _minStockController.text = DecimalUtils.formatQty(p.minStock);
      _categoryId = p.categoryId;
      _unitType = p.unitType;
      _isQuickPick = p.isQuickPick;
    }
    setState(() => _loadingExisting = false);
  }

  Future<void> _scanBarcode() async {
    final code = await showSingleBarcodeScannerSheet(context);
    if (code != null && mounted) {
      setState(() => _barcodeController.text = code);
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
      await ref.read(syncEngineProvider.notifier).syncNow();
      if (mounted) {
        setState(() => _categoryId = created['id'] as String?);
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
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
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final packageQty =
        DecimalUtils.tryParse(_packageQtyController.text) ?? Decimal.one;
    final costPrice =
        DecimalUtils.tryParse(_costPriceController.text) ?? Decimal.zero;
    final sellingPrice = DecimalUtils.tryParse(_sellingPriceController.text);
    final minStock =
        DecimalUtils.tryParse(_minStockController.text) ?? Decimal.zero;

    if (sellingPrice == null || sellingPrice < Decimal.zero) {
      setState(() => _errorText = 'Sotuv narxi to\'g\'ri kiritilishi shart');
      return;
    }
    if (packageQty <= Decimal.zero) {
      setState(() => _errorText = 'Qadoq miqdori 0 dan katta bo\'lishi kerak');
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
      packageName: _packageNameController.text,
      packageQty: packageQty,
      costPrice: costPrice,
      sellingPrice: sellingPrice,
      minStock: minStock,
      isQuickPick: _isQuickPick,
    );

    try {
      final api = ref.read(catalogApiProvider);
      if (_isEditing) {
        await api.updateProduct(widget.productId!, req);
      } else {
        await api.createProduct(req);
      }
      await ref.read(syncEngineProvider.notifier).syncNow();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isEditing ? 'Tovar yangilandi!' : 'Yangi tovar qo\'shildi!',
            ),
          ),
        );
        context.go('/owner/inventory');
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
      await ref.read(syncEngineProvider.notifier).syncNow();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isEditing ? 'Tovar yangilandi!' : 'Yangi tovar qo\'shildi!',
            ),
          ),
        );
        context.go('/owner/inventory');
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
    _sellingPriceController.text = DecimalUtils.toApiMoneyString(
      DecimalUtils.roundMoney(rounded100),
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingExisting) {
      return const Center(child: CircularProgressIndicator());
    }

    final categoriesAsync = ref.watch(activeCategoriesProvider);
    final parsedCost = DecimalUtils.tryParse(_costPriceController.text);
    final parsedSelling = DecimalUtils.tryParse(_sellingPriceController.text);
    final showMarkup = parsedCost != null && parsedCost > Decimal.zero;
    final profit =
        showMarkup && parsedSelling != null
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

    return Form(
      key: _formKey,
      child: Column(
        children: [
          AppSubPageHeader(
            title:
                _isEditing
                    ? AppStringsUz.editProductTitle
                    : AppStringsUz.newProductButton,
            onBack: () => context.go('/owner/inventory'),
            trailing:
                _isEditing
                    ? IconButton(
                      tooltip: AppStringsUz.deleteEvent,
                      onPressed: _submitting ? null : _deleteProduct,
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: AppColors.crimson,
                      ),
                    )
                    : null,
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.md),
              children: [
                AppSectionCard(
                  title: 'Asosiy ma\'lumotlar',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: 'Mahsulot nomi *',
                        ),
                        validator:
                            (v) =>
                                v == null || v.trim().isEmpty
                                    ? 'Mahsulot nomini kiriting'
                                    : null,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _barcodeController,
                              decoration: const InputDecoration(
                                labelText: 'Shtrix-kod',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filledTonal(
                            onPressed: _scanBarcode,
                            icon: const Icon(Icons.qr_code_scanner_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextFormField(
                        controller: _shortCodeController,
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
                                  onChanged:
                                      (val) => setState(() => _categoryId = val),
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
                  title: 'O\'lchov va qadoq',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment<String>(
                            value: 'pcs',
                            label: Text('Dona (pcs)'),
                          ),
                          ButtonSegment<String>(value: 'kg', label: Text('Kg')),
                          ButtonSegment<String>(
                            value: 'l',
                            label: Text('Litr (l)'),
                          ),
                        ],
                        selected: <String>{_unitType},
                        onSelectionChanged:
                            (sel) => setState(() => _unitType = sel.first),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _packageNameController,
                              decoration: const InputDecoration(
                                labelText: 'Qadoq nomi',
                                hintText: 'blok / quti',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              controller: _packageQtyController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: [
                                DecimalTextInputFormatter(decimalRange: 3),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Qadoqdagi soni',
                              ),
                            ),
                          ),
                        ],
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
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _costPriceController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: [
                                DecimalTextInputFormatter(decimalRange: 2),
                              ],
                              onChanged: (_) => setState(() {}),
                              decoration: const InputDecoration(
                                labelText: 'Tannarx (so\'m)',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              controller: _sellingPriceController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: [
                                DecimalTextInputFormatter(decimalRange: 2),
                              ],
                              onChanged: (_) => setState(() {}),
                              decoration: const InputDecoration(
                                labelText: 'Sotuv narxi (so\'m) *',
                              ),
                              validator:
                                  (v) =>
                                      DecimalUtils.tryParse(v) == null
                                          ? 'Narx kiriting'
                                          : null,
                            ),
                          ),
                        ],
                      ),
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
                          message:
                              profit < Decimal.zero
                                  ? 'Zarar: ${DecimalUtils.formatUzs(profit)} (sotuv tannarxdan past)'
                                  : 'Foyda: +${DecimalUtils.formatUzs(profit)}'
                                      '${marginPct != null ? ' • $marginPct% marja' : ''}',
                          tone:
                              profit < Decimal.zero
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
                        decoration: const InputDecoration(
                          labelText: 'Minimal qoldiq (Bozorlik chegarasi)',
                        ),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _isQuickPick,
                        onChanged: (val) => setState(() => _isQuickPick = val),
                        title: const Text(
                          'Tezkor tugmalarga chiqarish (Quick-Pick)',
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
                    child: const Text(AppStringsUz.save),
                  ),
                ),
              ],
            ),
          ),
        ],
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
