import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_input_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/draft_form_mixin.dart';
import '../../../core/utils/quantity_policy.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/catalog_providers.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../scanner/presentation/android_camera_scanner.dart';
import 'sales_controller.dart';

class WriteOffScreen extends ConsumerStatefulWidget {
  const WriteOffScreen({
    this.initialProductId,
    this.initialQty,
    this.initialReason,
    this.backRoute = '/sales',
    super.key,
  });

  final String? initialProductId;
  final String? initialQty;
  final String? initialReason;
  final String backRoute;

  @override
  ConsumerState<WriteOffScreen> createState() => _WriteOffScreenState();
}

class _WriteOffScreenState extends ConsumerState<WriteOffScreen>
    with DraftFormMixin<WriteOffScreen> {
  final _searchController = TextEditingController();
  final _qtyController = TextEditingController(text: '1');
  final _noteController = TextEditingController();

  String _query = '';
  ProductWithEffectiveStock? _selected;
  String? _errorText;
  bool _submitting = false;

  @override
  String get draftKey => 'write_off:new';

  @override
  bool get draftEnabled =>
      widget.initialProductId == null || widget.initialProductId!.isEmpty;

  @override
  Map<String, dynamic> collectDraft() => {
    'selectedProductId': _selected?.product.id,
    'qty': _qtyController.text,
    'note': _noteController.text,
  };

  @override
  void applyDraft(Map<String, dynamic> data) {
    final qty = data['qty'] as String?;
    if (qty != null && qty.isNotEmpty) _qtyController.text = qty;
    final note = data['note'] as String?;
    if (note != null && note.isNotEmpty) _noteController.text = note;
    final productId = data['selectedProductId'] as String?;
    if (productId != null && productId.isNotEmpty) {
      unawaited(_loadProductById(productId));
    }
  }

  @override
  void initState() {
    super.initState();
    final prefillId = widget.initialProductId;
    if (prefillId != null && prefillId.isNotEmpty) {
      final qty = widget.initialQty;
      if (qty != null && qty.trim().isNotEmpty) {
        final parsed = DecimalUtils.tryParse(qty);
        _qtyController.text =
            parsed != null && parsed > Decimal.zero
                ? DecimalUtils.formatQty(parsed)
                : qty.trim();
      }
      final reason = widget.initialReason;
      if (reason != null && reason.trim().isNotEmpty) {
        _noteController.text = reason.trim();
      }
      unawaited(_loadProductById(prefillId));
    } else {
      unawaited(restoreDraft());
    }
  }

  Future<void> _loadProductById(String id) async {
    final entry = await ref
        .read(appDatabaseProvider)
        .productDao
        .watchProductById(id)
        .first;
    if (entry != null && mounted) {
      setState(() => _selected = entry);
    }
  }

  @override
  void dispose() {
    disposeDraft();
    _searchController.dispose();
    _qtyController.dispose();
    _noteController.dispose();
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
    if (_submitting) return;
    final selected = _selected;
    if (selected == null) return;

    final qty = DecimalUtils.tryParse(_qtyController.text);
    if (qty == null || qty <= Decimal.zero) {
      setState(() => _errorText = AppStringsUz.writeOffInvalidQty);
      return;
    }
    final qtyErr = QuantityPolicy.validate(selected.product.unitType, qty);
    if (qtyErr != null) {
      setState(() => _errorText = qtyErr);
      return;
    }

    final reason = _noteController.text.trim();
    if (reason.isEmpty) {
      setState(() => _errorText = AppStringsUz.writeOffReasonRequired);
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    try {
      await ref
          .read(salesControllerProvider)
          .submitWriteOff(
            productId: selected.product.id,
            quantity: qty,
            note: reason,
          );
      if (!mounted) return;
      await clearDraft();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStringsUz.writeOffSuccess)),
      );
      context.go(widget.backRoute);
    } on SalesOperationException catch (e) {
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

  void _stepQty(int direction) {
    final selected = _selected;
    if (selected == null) return;
    final step = selected.product.unitType == 'kg'
        ? Decimal.parse('0.5')
        : Decimal.one;
    final current = DecimalUtils.tryParse(_qtyController.text) ?? Decimal.zero;
    var next = DecimalUtils.roundQty(
      direction > 0 ? current + step : current - step,
    );
    if (next <= Decimal.zero) {
      next = step;
    }
    _qtyController.text = DecimalUtils.formatQty(next);
    _qtyController.selection = TextSelection.collapsed(
      offset: _qtyController.text.length,
    );
    setState(() => _errorText = null);
    scheduleDraftSave();
  }

  @override
  Widget build(BuildContext context) {
    final searchResultsAsync = _query.trim().isEmpty
        ? null
        : ref.watch(productSearchProvider(_query));
    final parsedQty = DecimalUtils.tryParse(_qtyController.text);
    final remainingAfter =
        _selected != null && parsedQty != null && parsedQty > Decimal.zero
        ? DecimalUtils.roundQty(_selected!.effectiveStock - parsedQty)
        : null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go(widget.backRoute);
      },
      child: Column(
        children: [
          AppSubPageHeader(
            title: AppStringsUz.writeOffTitle,
            onBack: () => context.go(widget.backRoute),
          ),
          Expanded(
            child: SafeArea(
              top: false,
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
                        style: IconButton.styleFrom(
                          backgroundColor: AppColors.surfaceSubtle,
                          foregroundColor: AppColors.inkPrimary,
                          side: const BorderSide(color: AppColors.border),
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: _scanProduct,
                        icon: const Icon(
                          Icons.qr_code_scanner_rounded,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                if (searchResultsAsync != null) ...[
                  const SizedBox(height: 8),
                  searchResultsAsync.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (_, _) => AppErrorState(
                      message: AppStringsUz.unknownError,
                      onRetry: () => setState(() {}),
                    ),
                    data: (results) {
                      if (results.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.only(top: 24),
                          child: AppEmptyState(
                            icon: Icons.search_off_rounded,
                            title: AppStringsUz.scannerProductNotFound,
                            subtitle:
                                'Nom yoki shtrix-kodni boshqacha yozib ko\'ring',
                          ),
                        );
                      }
                      return Column(
                        children: results
                            .take(6)
                            .map(
                              (entry) => Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: AppSurfaceCard(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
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
                  if (_selected == null && _query.trim().isEmpty) ...[
                    const SizedBox(height: AppSpacing.xl),
                    AppEmptyState(
                      icon: Icons.remove_shopping_cart_outlined,
                      title: 'Tovarni tanlang',
                      subtitle:
                          'Hisobdan chiqarish uchun tovarni qidiring yoki skanerlang',
                      actionLabel: AppStringsUz.scannerOpen,
                      onAction: _scanProduct,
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
                                label: DecimalUtils.formatQty(
                                  _selected!.effectiveStock,
                                  unitType: _selected!.product.unitType,
                                ),
                              ),
                              const SizedBox(width: 4),
                              IconButton(
                                tooltip: 'O\'zgartirish',
                                onPressed: () {
                                  setState(() {
                                    _selected = null;
                                    _errorText = null;
                                  });
                                  scheduleDraftSave();
                                },
                                icon: const Icon(
                                  Icons.close_rounded,
                                  size: 20,
                                  color: AppColors.inkMuted,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          Row(
                            children: [
                              IconButton.outlined(
                                tooltip: 'Kamaytirish',
                                onPressed: () => _stepQty(-1),
                                icon: const Icon(Icons.remove_rounded),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _qtyController,
                                  textAlign: TextAlign.center,
                                  keyboardType:
                                      _selected!.product.unitType == 'pcs'
                                      ? TextInputType.number
                                      : const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                  style: AppTypography.tabular(
                                    const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  inputFormatters:
                                      _selected!.product.unitType == 'pcs'
                                      ? [
                                          FilteringTextInputFormatter.digitsOnly,
                                        ]
                                      : [
                                          DecimalTextInputFormatter(
                                            decimalRange: 3,
                                          ),
                                        ],
                                  onChanged: (_) {
                                    setState(() => _errorText = null);
                                    scheduleDraftSave();
                                  },
                                  decoration: InputDecoration(
                                    labelText:
                                        'Miqdor (${DecimalUtils.unitLabel(_selected!.product.unitType)})',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton.outlined(
                                tooltip: 'Ko\'paytirish',
                                onPressed: () => _stepQty(1),
                                icon: const Icon(Icons.add_rounded),
                              ),
                            ],
                          ),
                          if (remainingAfter != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Qoladigan qoldiq: ${DecimalUtils.formatQty(remainingAfter, unitType: _selected!.product.unitType)}',
                              style: AppTypography.tabular(
                                TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: remainingAfter < Decimal.zero
                                      ? AppColors.crimsonInk
                                      : AppColors.inkSecondary,
                                ),
                              ),
                            ),
                            if (remainingAfter < Decimal.zero) ...[
                              const SizedBox(height: 8),
                              const AppAlertBanner(
                                message:
                                    'Diqqat: hisobdan chiqarishdan keyin qoldiq minusga o\'tadi',
                                tone: AppAlertTone.warning,
                              ),
                            ],
                          ],
                          const SizedBox(height: AppSpacing.md),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: AppStringsUz.writeOffQuickReasons
                                .map((reason) {
                                  final selected =
                                      _noteController.text.trim() == reason;
                                  return ChoiceChip(
                                    showCheckmark: false,
                                    selectedColor: AppColors.brandSlate,
                                    labelStyle: TextStyle(
                                      color: selected
                                          ? Colors.white
                                          : AppColors.inkPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    label: Text(reason),
                                    selected: selected,
                                    onSelected: (_) {
                                      _noteController.text = reason;
                                      setState(() => _errorText = null);
                                      scheduleDraftSave();
                                    },
                                  );
                                })
                                .toList(growable: false),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          TextField(
                            controller: _noteController,
                            maxLength: 255,
                            onChanged: (_) {
                              setState(() => _errorText = null);
                              scheduleDraftSave();
                            },
                            decoration: const InputDecoration(
                              labelText: 'Sabab (majburiy)',
                              hintText: 'Masalan: Singan yoki muddati o\'tgan',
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
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.brandSlate,
                              ),
                              onPressed: _submitting ? null : _submit,
                              child: _submitting
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text(AppStringsUz.writeOffSubmit),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
