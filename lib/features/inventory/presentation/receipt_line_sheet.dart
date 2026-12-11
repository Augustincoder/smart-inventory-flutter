import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_input_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../domain/receipt_models.dart';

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
  Decimal? sellingPrice,
}) {
  return showModalBottomSheet<ReceiptLineDraft>(
    context: context,
    isScrollControlled: true,
    builder:
        (_) => _ReceiptLineSheet(
          productId: productId,
          productName: productName,
          unitType: unitType,
          packageName: packageName,
          packageQty: packageQty,
          defaultUnitCost: defaultUnitCost,
          initialQty: initialQty,
          initialCost: initialCost,
          initialMode: initialMode,
          sellingPrice: sellingPrice,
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
    this.sellingPrice,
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
  final Decimal? sellingPrice;

  @override
  State<_ReceiptLineSheet> createState() => _ReceiptLineSheetState();
}

class _ReceiptLineSheetState extends State<_ReceiptLineSheet> {
  late ReceiptInputMode _mode;
  late final TextEditingController _qtyController;
  late final TextEditingController _costController;
  String? _errorText;

  bool get _hasPackage => widget.packageQty > Decimal.one;

  @override
  void initState() {
    super.initState();
    _mode =
        widget.initialMode ??
        (_hasPackage ? ReceiptInputMode.package : ReceiptInputMode.unit);
    _qtyController = TextEditingController(
      text:
          widget.initialQty == null
              ? '1'
              : DecimalUtils.formatQty(widget.initialQty!),
    );
    _costController = TextEditingController(
      text:
          widget.initialCost != null
              ? DecimalUtils.toApiMoneyString(widget.initialCost!)
              : _defaultCostText(_mode),
    );
  }

  @override
  void dispose() {
    _qtyController.dispose();
    _costController.dispose();
    super.dispose();
  }

  String _defaultCostText(ReceiptInputMode mode) {
    final cost =
        mode == ReceiptInputMode.package
            ? DecimalUtils.roundMoney(widget.defaultUnitCost * widget.packageQty)
            : DecimalUtils.roundMoney(widget.defaultUnitCost);
    return cost == Decimal.zero ? '' : DecimalUtils.toApiMoneyString(cost);
  }

  void _onModeChanged(ReceiptInputMode newMode) {
    setState(() {
      _mode = newMode;
      _costController.text = _defaultCostText(newMode);
      _errorText = null;
    });
  }

  void _submit() {
    final qty = DecimalUtils.tryParse(_qtyController.text);
    final cost = DecimalUtils.tryParse(_costController.text) ?? Decimal.zero;

    if (qty == null || qty <= Decimal.zero) {
      setState(() => _errorText = 'Miqdor 0 dan katta bo\'lishi kerak');
      return;
    }
    if (cost < Decimal.zero) {
      setState(() => _errorText = 'Narx manfiy bo\'lishi mumkin emas');
      return;
    }

    Navigator.of(context).pop(
      ReceiptLineDraft(
        productId: widget.productId,
        productName: widget.productName,
        unitType: widget.unitType,
        packageName: widget.packageName,
        packageQty: widget.packageQty,
        inputMode: _mode,
        inputQty: DecimalUtils.roundQty(qty),
        inputCost: DecimalUtils.roundMoney(cost),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final parsedQty = DecimalUtils.tryParse(_qtyController.text);
    final parsedCost = DecimalUtils.tryParse(_costController.text) ?? Decimal.zero;
    final resolvedBaseQty =
        parsedQty == null
            ? null
            : (_mode == ReceiptInputMode.package
                ? DecimalUtils.roundQty(parsedQty * widget.packageQty)
                : DecimalUtils.roundQty(parsedQty));
    final lineCost =
        parsedQty == null
            ? null
            : DecimalUtils.roundMoney(parsedQty * parsedCost);
    final resolvedUnitCost =
        _mode == ReceiptInputMode.package && widget.packageQty > Decimal.zero
            ? DecimalUtils.divideAndRound(parsedCost, widget.packageQty, 2)
            : DecimalUtils.roundMoney(parsedCost);
    final costAboveSelling =
        widget.sellingPrice != null &&
        resolvedUnitCost > Decimal.zero &&
        resolvedUnitCost > widget.sellingPrice!;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.productName,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: AppColors.inkPrimary,
              ),
            ),
            if (_hasPackage) ...[
              const SizedBox(height: 4),
              Text(
                '1 ${widget.packageName ?? 'qadoq'} = ${DecimalUtils.formatQty(widget.packageQty, unitType: widget.unitType)}',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.inkSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              SegmentedButton<ReceiptInputMode>(
                segments: [
                  ButtonSegment<ReceiptInputMode>(
                    value: ReceiptInputMode.package,
                    label: Text(
                      widget.packageName ?? ReceiptInputMode.package.labelUz,
                    ),
                  ),
                  ButtonSegment<ReceiptInputMode>(
                    value: ReceiptInputMode.unit,
                    label: Text(ReceiptInputMode.unit.labelUz),
                  ),
                ],
                selected: <ReceiptInputMode>{_mode},
                onSelectionChanged: (sel) => _onModeChanged(sel.first),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            TextField(
              controller: _qtyController,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: AppTypography.tabular(
                const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              inputFormatters: [DecimalTextInputFormatter(decimalRange: 3)],
              onChanged: (_) => setState(() => _errorText = null),
              decoration: InputDecoration(
                labelText:
                    _mode == ReceiptInputMode.package
                        ? 'Miqdor (${widget.packageName ?? 'qadoq'})'
                        : 'Miqdor (${widget.unitType})',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _costController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: AppTypography.tabular(
                const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              inputFormatters: [DecimalTextInputFormatter(decimalRange: 2)],
              onChanged: (_) => setState(() => _errorText = null),
              decoration: InputDecoration(
                labelText:
                    _mode == ReceiptInputMode.package
                        ? '1 ${widget.packageName ?? 'qadoq'} kelish narxi (so\'m)'
                        : '1 ${widget.unitType} kelish narxi (so\'m)',
              ),
            ),
            if (resolvedBaseQty != null && lineCost != null) ...[
              const SizedBox(height: AppSpacing.md),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.emeraldBg,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: AppColors.emeraldBorder),
                ),
                child: Column(
                  children: [
                    Text(
                      'Omborga: +${DecimalUtils.formatQty(resolvedBaseQty, unitType: widget.unitType)} • '
                      'Jami: ${DecimalUtils.formatUzs(lineCost)}',
                      style: AppTypography.tabular(
                        const TextStyle(
                          color: AppColors.emeraldInk,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      textAlign: TextAlign.center,
                    ),
                    if (_mode == ReceiptInputMode.package &&
                        parsedCost > Decimal.zero) ...[
                      const SizedBox(height: 2),
                      Text(
                        '1 ${widget.unitType == 'pcs' ? 'dona' : widget.unitType} = ${DecimalUtils.formatUzs(resolvedUnitCost)}',
                        style: AppTypography.tabular(
                          const TextStyle(
                            color: AppColors.emeraldInk,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (costAboveSelling) ...[
              const SizedBox(height: AppSpacing.sm),
              AppAlertBanner(
                message:
                    'Diqqat: Kelish narxi sotuv narxidan (${DecimalUtils.formatUzs(widget.sellingPrice!)}) yuqori!',
                tone: AppAlertTone.warning,
              ),
            ],
            if (_errorText != null) ...[
              const SizedBox(height: 10),
              AppAlertBanner(
                message: _errorText!,
                tone: AppAlertTone.danger,
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            TactilePress(
              child: FilledButton(
                onPressed: _submit,
                child: const Text(AppStringsUz.markPickedButton),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
