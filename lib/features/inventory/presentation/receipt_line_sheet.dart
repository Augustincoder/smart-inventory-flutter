import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_input_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../core/widgets/money_field.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../products/domain/unit_presets.dart';
import '../domain/receipt_models.dart';

enum _CostBasis { perUnit, perPackage, totalLine }

Future<ReceiptLineDraft?> showReceiptLineSheet(
  BuildContext context, {
  required String productId,
  required String productName,
  required String unitType,
  String? packageName,
  required Decimal packageQty,
  required Decimal defaultUnitCost,
  Decimal? initialQty,
  Decimal? initialCost,
  ReceiptInputMode? initialMode,
  Decimal? initialPackageQtyOverride,
  Decimal? sellingPrice,
  Decimal? currentStock,
  DateTime? initialExpiryDate,
  Decimal? initialNewSellingPrice,
  String submitLabel = AppStringsUz.markPickedButton,
}) {
  return showModalBottomSheet<ReceiptLineDraft>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _ReceiptLineSheet(
      productId: productId,
      productName: productName,
      unitType: unitType,
      packageName: packageName,
      packageQty: packageQty,
      defaultUnitCost: defaultUnitCost,
      initialQty: initialQty,
      initialCost: initialCost,
      initialMode: initialMode,
      initialPackageQtyOverride: initialPackageQtyOverride,
      sellingPrice: sellingPrice,
      currentStock: currentStock,
      initialExpiryDate: initialExpiryDate,
      initialNewSellingPrice: initialNewSellingPrice,
      submitLabel: submitLabel,
    ),
  );
}

class _ReceiptLineSheet extends StatefulWidget {
  const _ReceiptLineSheet({
    required this.productId,
    required this.productName,
    required this.unitType,
    this.packageName,
    required this.packageQty,
    required this.defaultUnitCost,
    this.initialQty,
    this.initialCost,
    this.initialMode,
    this.initialPackageQtyOverride,
    this.sellingPrice,
    this.currentStock,
    this.initialExpiryDate,
    this.initialNewSellingPrice,
    this.submitLabel = AppStringsUz.markPickedButton,
  });

  final String productId;
  final String productName;
  final String unitType;
  final String? packageName;
  final Decimal packageQty;
  final Decimal defaultUnitCost;
  final Decimal? initialQty;
  final Decimal? initialCost;
  final ReceiptInputMode? initialMode;
  final Decimal? initialPackageQtyOverride;
  final Decimal? sellingPrice;
  final Decimal? currentStock;
  final DateTime? initialExpiryDate;
  final Decimal? initialNewSellingPrice;
  final String submitLabel;

  @override
  State<_ReceiptLineSheet> createState() => _ReceiptLineSheetState();
}

class _ReceiptLineSheetState extends State<_ReceiptLineSheet> {
  late ReceiptInputMode _mode;
  late _CostBasis _costBasis;
  late final TextEditingController _qtyController;
  late final TextEditingController _packQtyController;
  late final TextEditingController _costController;
  late final TextEditingController _newSellingPriceController;
  DateTime? _expiryDate;
  bool _updateSellingPrice = false;
  String? _errorText;

  String get _unitLabel => switch (widget.unitType) {
    'pcs' => 'dona',
    'kg' => 'kg',
    'l' => 'litr',
    _ => widget.unitType,
  };

  String get _packLabel =>
      (widget.packageName != null && widget.packageName!.trim().isNotEmpty)
      ? widget.packageName!.trim()
      : 'qadoq';

  bool get _hasCatalogPack => widget.packageQty > Decimal.one;

  @override
  void initState() {
    super.initState();
    _mode =
        widget.initialMode ??
        (_hasCatalogPack ? ReceiptInputMode.package : ReceiptInputMode.unit);
    _costBasis = _mode == ReceiptInputMode.package
        ? _CostBasis.perPackage
        : _CostBasis.perUnit;

    _qtyController = TextEditingController(
      text: widget.initialQty == null
          ? '1'
          : DecimalUtils.formatQty(widget.initialQty!),
    );

    final initPack =
        widget.initialPackageQtyOverride ??
        (_hasCatalogPack ? widget.packageQty : null);
    _packQtyController = TextEditingController(
      text: initPack == null ? '' : DecimalUtils.formatQty(initPack),
    );

    final initCost = _resolveInitialCost();
    _costController = TextEditingController(
      text: initCost == Decimal.zero
          ? ''
          : DecimalUtils.toInputMoneyString(initCost),
    );
    _expiryDate = widget.initialExpiryDate;
    _updateSellingPrice = widget.initialNewSellingPrice != null;
    _newSellingPriceController = TextEditingController(
      text: widget.initialNewSellingPrice != null
          ? DecimalUtils.toInputMoneyString(widget.initialNewSellingPrice!)
          : (widget.sellingPrice != null
                ? DecimalUtils.toInputMoneyString(widget.sellingPrice!)
                : ''),
    );
  }

  Decimal _resolveInitialCost() {
    if (widget.initialCost != null) {
      return DecimalUtils.roundMoney(widget.initialCost!);
    }
    if (_mode == ReceiptInputMode.package) {
      final pack = _effectivePackQty ?? Decimal.one;
      return DecimalUtils.roundMoney(widget.defaultUnitCost * pack);
    }
    return DecimalUtils.roundMoney(widget.defaultUnitCost);
  }

  @override
  void dispose() {
    _qtyController.dispose();
    _packQtyController.dispose();
    _costController.dispose();
    _newSellingPriceController.dispose();
    super.dispose();
  }

  Decimal? get _parsedQty => DecimalUtils.tryParse(_qtyController.text);

  Decimal? get _effectivePackQty {
    if (_mode != ReceiptInputMode.package) return Decimal.one;
    final parsed = DecimalUtils.tryParse(_packQtyController.text);
    if (parsed == null || parsed <= Decimal.zero) return null;
    return DecimalUtils.roundQty(parsed);
  }

  Decimal? get _resolvedBaseQty {
    final qty = _parsedQty;
    if (qty == null || qty <= Decimal.zero) return null;
    if (_mode == ReceiptInputMode.package) {
      final pack = _effectivePackQty;
      if (pack == null) return null;
      return DecimalUtils.roundQty(qty * pack);
    }
    return DecimalUtils.roundQty(qty);
  }

  ({Decimal perUnit, Decimal perPackage, Decimal lineTotal})? _computeCosts() {
    final qty = _parsedQty;
    final rawCost = DecimalUtils.tryParse(_costController.text) ?? Decimal.zero;
    if (qty == null || qty <= Decimal.zero || rawCost < Decimal.zero) {
      return null;
    }

    if (_mode == ReceiptInputMode.unit) {
      if (_costBasis == _CostBasis.totalLine) {
        final lineTotal = DecimalUtils.roundMoney(rawCost);
        final perUnit = DecimalUtils.divideAndRound(lineTotal, qty, 2);
        return (perUnit: perUnit, perPackage: perUnit, lineTotal: lineTotal);
      }
      final perUnit = DecimalUtils.roundMoney(rawCost);
      final lineTotal = DecimalUtils.roundMoney(qty * perUnit);
      return (perUnit: perUnit, perPackage: perUnit, lineTotal: lineTotal);
    }

    final pack = _effectivePackQty;
    if (pack == null) return null;
    final baseQty = DecimalUtils.roundQty(qty * pack);

    switch (_costBasis) {
      case _CostBasis.perPackage:
        final perPack = DecimalUtils.roundMoney(rawCost);
        final lineTotal = DecimalUtils.roundMoney(qty * perPack);
        final perUnit = DecimalUtils.divideAndRound(perPack, pack, 2);
        return (perUnit: perUnit, perPackage: perPack, lineTotal: lineTotal);
      case _CostBasis.perUnit:
        final perUnit = DecimalUtils.roundMoney(rawCost);
        final perPack = DecimalUtils.roundMoney(perUnit * pack);
        final lineTotal = DecimalUtils.roundMoney(baseQty * perUnit);
        return (perUnit: perUnit, perPackage: perPack, lineTotal: lineTotal);
      case _CostBasis.totalLine:
        final lineTotal = DecimalUtils.roundMoney(rawCost);
        final perPack = DecimalUtils.divideAndRound(lineTotal, qty, 2);
        final perUnit = DecimalUtils.divideAndRound(lineTotal, baseQty, 2);
        return (perUnit: perUnit, perPackage: perPack, lineTotal: lineTotal);
    }
  }

  void _onModeChanged(ReceiptInputMode newMode) {
    if (newMode == _mode) return;
    unawaited(HapticFeedback.selectionClick());
    final currentCosts = _computeCosts();
    final pack = _effectivePackQty;
    setState(() {
      _mode = newMode;
      _errorText = null;
      if (newMode == ReceiptInputMode.unit &&
          _costBasis == _CostBasis.perPackage) {
        _costBasis = _CostBasis.perUnit;
      } else if (newMode == ReceiptInputMode.package &&
          _costBasis == _CostBasis.perUnit &&
          pack != null) {
        _costBasis = _CostBasis.perPackage;
      }

      if (currentCosts != null && _costController.text.trim().isNotEmpty) {
        final Decimal converted;
        if (_costBasis == _CostBasis.perPackage) {
          converted = newMode == ReceiptInputMode.package && pack != null
              ? DecimalUtils.roundMoney(currentCosts.perUnit * pack)
              : currentCosts.perPackage;
        } else if (_costBasis == _CostBasis.perUnit) {
          converted = currentCosts.perUnit;
        } else {
          converted = currentCosts.lineTotal;
        }
        _costController.text = converted == Decimal.zero
            ? ''
            : DecimalUtils.toInputMoneyString(converted);
      }
    });
  }

  void _onCostBasisChanged(_CostBasis nextBasis) {
    if (nextBasis == _costBasis) return;
    unawaited(HapticFeedback.selectionClick());
    final currentCosts = _computeCosts();
    setState(() {
      _costBasis = nextBasis;
      _errorText = null;
      if (currentCosts != null && _costController.text.trim().isNotEmpty) {
        final nextVal = switch (nextBasis) {
          _CostBasis.perUnit => currentCosts.perUnit,
          _CostBasis.perPackage => currentCosts.perPackage,
          _CostBasis.totalLine => currentCosts.lineTotal,
        };
        _costController.text = nextVal == Decimal.zero
            ? ''
            : DecimalUtils.toInputMoneyString(nextVal);
      }
    });
  }

  void _bumpQty(Decimal delta) {
    unawaited(HapticFeedback.selectionClick());
    final current = DecimalUtils.tryParse(_qtyController.text) ?? Decimal.zero;
    final next = DecimalUtils.roundQty(current + delta);
    _qtyController.text = DecimalUtils.formatQty(next);
    setState(() => _errorText = null);
  }

  void _submit() {
    final qty = _parsedQty;
    if (qty == null || qty <= Decimal.zero) {
      setState(() => _errorText = 'Miqdor 0 dan katta bo\'lishi kerak');
      return;
    }

    Decimal? packOverride;
    if (_mode == ReceiptInputMode.package) {
      final pack = _effectivePackQty;
      if (pack == null || pack <= Decimal.zero) {
        setState(
          () => _errorText =
              '1 $_packLabel da nechta $_unitLabel borligini kiriting',
        );
        return;
      }
      if (pack != widget.packageQty) {
        packOverride = pack;
      }
    }

    final rawCost = DecimalUtils.tryParse(_costController.text) ?? Decimal.zero;
    if (rawCost < Decimal.zero) {
      setState(() => _errorText = 'Narx manfiy bo\'lishi mumkin emas');
      return;
    }

    final costs = _computeCosts();
    if (costs == null) {
      setState(() => _errorText = 'Qiymatlarni tekshiring');
      return;
    }

    final submitCost = _mode == ReceiptInputMode.package
        ? costs.perPackage
        : costs.perUnit;

    Decimal? newSell;
    if (_updateSellingPrice) {
      newSell = DecimalUtils.tryParse(_newSellingPriceController.text);
      if (newSell == null || newSell <= Decimal.zero) {
        setState(() => _errorText = 'Yangi sotuv narxini kiriting');
        return;
      }
      newSell = DecimalUtils.roundMoney(newSell);
    }

    Navigator.of(context).pop(
      ReceiptLineDraft(
        productId: widget.productId,
        productName: widget.productName,
        unitType: widget.unitType,
        packageName: widget.packageName,
        packageQty: widget.packageQty > Decimal.zero
            ? widget.packageQty
            : Decimal.one,
        packageQtyOverride: packOverride,
        inputMode: _mode,
        inputQty: DecimalUtils.roundQty(qty),
        inputCost: DecimalUtils.roundMoney(submitCost),
        expiryDate: _expiryDate,
        newSellingPrice: newSell,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final resolvedBaseQty = _resolvedBaseQty;
    final costs = _computeCosts();
    final afterStock = widget.currentStock != null && resolvedBaseQty != null
        ? DecimalUtils.roundQty(widget.currentStock! + resolvedBaseQty)
        : null;
    final costAboveSelling =
        widget.sellingPrice != null &&
        costs != null &&
        costs.perUnit > Decimal.zero &&
        costs.perUnit > widget.sellingPrice!;

    final unitPresetSizes = UnitSpec.forType(
      widget.unitType,
    ).presets.map((p) => p.qtyValue).toSet().toList(growable: false);

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
        child: SingleChildScrollView(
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
                        widget.productName,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColors.inkPrimary,
                        ),
                      ),
                      if (widget.sellingPrice != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Sotuv narxi: ${DecimalUtils.formatUzs(widget.sellingPrice!)} / $_unitLabel',
                          style: AppTypography.tabular(
                            const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.inkSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (widget.currentStock != null)
                  StatusPill(
                    label: DecimalUtils.formatQty(
                      widget.currentStock!,
                      unitType: widget.unitType,
                    ),
                    tone: widget.currentStock! < Decimal.zero
                        ? StatusTone.danger
                        : StatusTone.neutral,
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            const Text(
              'Birlik',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.inkSecondary,
              ),
            ),
            const SizedBox(height: 6),
            SegmentedButton<ReceiptInputMode>(
              segments: [
                ButtonSegment<ReceiptInputMode>(
                  value: ReceiptInputMode.unit,
                  icon: const Icon(Icons.looks_one_outlined, size: 17),
                  label: Text(_unitLabel),
                ),
                ButtonSegment<ReceiptInputMode>(
                  value: ReceiptInputMode.package,
                  icon: const Icon(Icons.inventory_2_outlined, size: 17),
                  label: Text(_packLabel),
                ),
              ],
              selected: <ReceiptInputMode>{_mode},
              onSelectionChanged: (sel) => _onModeChanged(sel.first),
            ),
            const SizedBox(height: AppSpacing.md),
            if (_mode == ReceiptInputMode.package) ...[
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _qtyController,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: AppTypography.tabular(
                        const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      inputFormatters: [
                        DecimalTextInputFormatter(decimalRange: 3),
                      ],
                      onChanged: (_) => setState(() => _errorText = null),
                      decoration: InputDecoration(
                        labelText: 'Nechta $_packLabel?',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _packQtyController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: AppTypography.tabular(
                        const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      inputFormatters: [
                        DecimalTextInputFormatter(decimalRange: 3),
                      ],
                      onChanged: (_) => setState(() => _errorText = null),
                      decoration: InputDecoration(
                        labelText: '1 $_packLabel = ? $_unitLabel',
                        hintText: '6',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [1, 2, 5, 10]
                    .map(
                      (n) => ActionChip(
                        label: Text('+$n $_packLabel'),
                        onPressed: () => _bumpQty(Decimal.fromInt(n)),
                      ),
                    )
                    .toList(growable: false),
              ),
              const SizedBox(height: 8),
              Text(
                '1 $_packLabel hajmi:',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkMuted,
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: unitPresetSizes
                    .map(
                      (n) => ActionChip(
                        label: Text('$n $_unitLabel'),
                        onPressed: () {
                          unawaited(HapticFeedback.selectionClick());
                          _packQtyController.text = '$n';
                          setState(() => _errorText = null);
                        },
                      ),
                    )
                    .toList(growable: false),
              ),
              if (_parsedQty != null &&
                  _effectivePackQty != null &&
                  resolvedBaseQty != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(
                    '${DecimalUtils.formatQty(_parsedQty!)} $_packLabel × '
                    '${DecimalUtils.formatQty(_effectivePackQty!)} $_unitLabel = '
                    '+${DecimalUtils.formatQty(resolvedBaseQty, unitType: widget.unitType)}',
                    textAlign: TextAlign.center,
                    style: AppTypography.tabular(
                      const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.brandSlate,
                      ),
                    ),
                  ),
                ),
              ],
            ] else ...[
              TextField(
                controller: _qtyController,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                style: AppTypography.tabular(
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                inputFormatters: [DecimalTextInputFormatter(decimalRange: 3)],
                onChanged: (_) => setState(() => _errorText = null),
                decoration: InputDecoration(labelText: 'Miqdor ($_unitLabel)'),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: [1, 5, 10, 20]
                    .map(
                      (n) => ActionChip(
                        label: Text('+$n'),
                        onPressed: () => _bumpQty(Decimal.fromInt(n)),
                      ),
                    )
                    .toList(growable: false),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            const Text(
              'Narx',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.inkSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (_mode == ReceiptInputMode.package)
                  ChoiceChip(
                    label: Text('1 $_packLabel narxi'),
                    selected: _costBasis == _CostBasis.perPackage,
                    onSelected: (_) =>
                        _onCostBasisChanged(_CostBasis.perPackage),
                  ),
                ChoiceChip(
                  label: Text('1 $_unitLabel narxi'),
                  selected: _costBasis == _CostBasis.perUnit,
                  onSelected: (_) => _onCostBasisChanged(_CostBasis.perUnit),
                ),
                ChoiceChip(
                  label: const Text('Jami summa'),
                  selected: _costBasis == _CostBasis.totalLine,
                  onSelected: (_) => _onCostBasisChanged(_CostBasis.totalLine),
                ),
              ],
            ),
            const SizedBox(height: 10),
            MoneyField(
              controller: _costController,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              style: AppTypography.tabular(
                const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              onChanged: (_) => setState(() => _errorText = null),
              labelText: switch (_costBasis) {
                _CostBasis.perPackage => '1 $_packLabel kelish narxi (so\'m)',
                _CostBasis.perUnit => '1 $_unitLabel kelish narxi (so\'m)',
                _CostBasis.totalLine => 'Jami satr summasi (so\'m)',
              },
            ),
            if (resolvedBaseQty != null && costs != null) ...[
              const SizedBox(height: AppSpacing.md),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.emeraldBg,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: AppColors.emeraldBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Omborga qo\'shiladi',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppColors.emeraldInk,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '+${DecimalUtils.formatQty(resolvedBaseQty, unitType: widget.unitType)}',
                            textAlign: TextAlign.end,
                            style: AppTypography.tabular(
                              const TextStyle(
                                fontSize: 14,
                                color: AppColors.emeraldInk,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (afterStock != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Qoldiq o\'zgarishi',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.emeraldInk,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              '${DecimalUtils.formatQty(widget.currentStock!)} → ${DecimalUtils.formatQty(afterStock, unitType: widget.unitType)}',
                              textAlign: TextAlign.end,
                              style: AppTypography.tabular(
                                const TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.emeraldInk,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '1 $_unitLabel tannarxi',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.emeraldInk,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            DecimalUtils.formatUzs(costs.perUnit),
                            textAlign: TextAlign.end,
                            style: AppTypography.tabular(
                              const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.emeraldInk,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 12, color: AppColors.emeraldBorder),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Jami satr summasi',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.emeraldInk,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            DecimalUtils.formatUzs(costs.lineTotal),
                            textAlign: TextAlign.end,
                            style: AppTypography.tabular(
                              const TextStyle(
                                fontSize: 15.5,
                                color: AppColors.emeraldInk,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            if (costAboveSelling) ...[
              const SizedBox(height: AppSpacing.sm),
              AppAlertBanner(
                message:
                    'Kelish narxi sotuv narxidan yuqori (${DecimalUtils.formatUzs(widget.sellingPrice!)})',
                tone: AppAlertTone.warning,
              ),
            ],
            if (costs != null &&
                widget.defaultUnitCost > Decimal.zero &&
                costs.perUnit > widget.defaultUnitCost) ...[
              const SizedBox(height: AppSpacing.sm),
              Builder(
                builder: (context) {
                  final diff = costs.perUnit - widget.defaultUnitCost;
                  final pct = DecimalUtils.divideAndRound(
                    diff * Decimal.fromInt(100),
                    widget.defaultUnitCost,
                    0,
                  );
                  return AppAlertBanner(
                    message:
                        'Tannarx oshdi (+${pct.toStringAsFixed(0)}%): '
                        '${DecimalUtils.formatUzs(widget.defaultUnitCost)} → '
                        '${DecimalUtils.formatUzs(costs.perUnit)}',
                    tone: AppAlertTone.warning,
                  );
                },
              ),
            ],
            Builder(
              builder: (ctx) {
                var isOwner = true;
                try {
                  isOwner =
                      ProviderScope.containerOf(ctx, listen: false)
                          .read(authControllerProvider)
                          .user
                          ?.role ==
                      UserRole.owner;
                } catch (_) {}
                if (!isOwner) return const SizedBox.shrink();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: AppSpacing.sm),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text(
                        'Sotuv narxini ham yangilash',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      value: _updateSellingPrice,
                      onChanged: (v) {
                        setState(() {
                          _updateSellingPrice = v;
                          if (v &&
                              costs != null &&
                              widget.sellingPrice != null &&
                              costs.perUnit > widget.defaultUnitCost &&
                              widget.defaultUnitCost > Decimal.zero) {
                            final delta =
                                costs.perUnit - widget.defaultUnitCost;
                            final suggested = DecimalUtils.roundMoney(
                              widget.sellingPrice! + delta,
                            );
                            _newSellingPriceController.text =
                                DecimalUtils.toInputMoneyString(suggested);
                          }
                        });
                      },
                    ),
                    if (_updateSellingPrice) ...[
                      const SizedBox(height: 6),
                      MoneyField(
                        controller: _newSellingPriceController,
                        labelText: 'Yangi sotuv narxi (so\'m)',
                        isDense: true,
                      ),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final now = DateTime.now();
                      final picked = await showDatePicker(
                        context: context,
                        initialDate:
                            _expiryDate ?? now.add(const Duration(days: 30)),
                        firstDate: now.subtract(const Duration(days: 365)),
                        lastDate: now.add(const Duration(days: 3650)),
                      );
                      if (picked != null && mounted) {
                        setState(() => _expiryDate = picked);
                      }
                    },
                    icon: const Icon(Icons.event_outlined, size: 18),
                    label: Text(
                      _expiryDate == null
                          ? 'Yaroqlilik muddati (srok)'
                          : 'Srok: ${_expiryDate!.year}-${_expiryDate!.month.toString().padLeft(2, '0')}-${_expiryDate!.day.toString().padLeft(2, '0')}',
                    ),
                  ),
                ),
                if (_expiryDate != null)
                  IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    tooltip: 'Srokni tozalash',
                    onPressed: () => setState(() => _expiryDate = null),
                  ),
              ],
            ),
            const SizedBox(height: 6),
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
                        setState(
                          () => _expiryDate = DateTime(d.year, d.month, d.day),
                        );
                      },
                    ),
                  )
                  .toList(growable: false),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 10),
              AppAlertBanner(message: _errorText!, tone: AppAlertTone.danger),
            ],
            const SizedBox(height: AppSpacing.lg),
            TactilePress(
              child: FilledButton(
                onPressed: _submit,
                child: Text(widget.submitLabel),
              ),
            ),
          ],
        ),
      ),
    ),
    );
  }
}
