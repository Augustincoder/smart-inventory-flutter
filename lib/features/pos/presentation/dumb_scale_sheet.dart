import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_input_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/dumb_scale_calc.dart';
import '../../../core/utils/money_input_formatter.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../core/widgets/money_field.dart';
import '../../../data/local/daos/product_dao.dart';

class DumbScaleResult {
  const DumbScaleResult({
    required this.quantity,
    required this.lineTotal,
    required this.enteredByPrice,
  });

  final Decimal quantity;
  final Decimal lineTotal;
  final bool enteredByPrice;
}

enum _ScaleInputMode { price, weight }

Future<DumbScaleResult?> showDumbScaleSheet(
  BuildContext context,
  ProductWithEffectiveStock entry, {
  Decimal? initialQuantity,
  Decimal? initialLineTotal,
  bool? initialEnteredByPrice,
}) {
  return showModalBottomSheet<DumbScaleResult>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => _DumbScaleSheet(
      entry: entry,
      initialQuantity: initialQuantity,
      initialLineTotal: initialLineTotal,
      initialEnteredByPrice: initialEnteredByPrice,
    ),
  );
}

class _DumbScaleSheet extends StatefulWidget {
  const _DumbScaleSheet({
    required this.entry,
    this.initialQuantity,
    this.initialLineTotal,
    this.initialEnteredByPrice,
  });

  final ProductWithEffectiveStock entry;
  final Decimal? initialQuantity;
  final Decimal? initialLineTotal;
  final bool? initialEnteredByPrice;

  @override
  State<_DumbScaleSheet> createState() => _DumbScaleSheetState();
}

class _DumbScaleSheetState extends State<_DumbScaleSheet> {
  final _controller = TextEditingController();
  _ScaleInputMode _mode = _ScaleInputMode.price;
  DumbScaleResult? _computed;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    if (widget.initialEnteredByPrice == false &&
        widget.initialQuantity != null) {
      _mode = _ScaleInputMode.weight;
      _controller.text = DecimalUtils.formatQty(widget.initialQuantity!);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _recalculate();
      });
    } else if (widget.initialLineTotal != null) {
      _mode = _ScaleInputMode.price;
      _controller.text = MoneyInputFormatter.format(
        DecimalUtils.toInputMoneyString(widget.initialLineTotal!),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _recalculate();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _recalculate() {
    final parsed = DecimalUtils.tryParse(_controller.text);
    if (parsed == null) {
      setState(() {
        _computed = null;
        _errorText = null;
      });
      return;
    }

    try {
      final unitPrice = widget.entry.product.sellingPrice;
      if (_mode == _ScaleInputMode.price) {
        final qty = DumbScaleCalc.fromLineTotal(
          lineTotal: parsed,
          unitPrice: unitPrice,
        );
        setState(() {
          _computed = DumbScaleResult(
            quantity: qty,
            lineTotal: DecimalUtils.roundMoney(parsed),
            enteredByPrice: true,
          );
          _errorText = null;
        });
      } else {
        final lineTotal = DumbScaleCalc.fromQuantity(
          quantity: parsed,
          unitPrice: unitPrice,
        );
        setState(() {
          _computed = DumbScaleResult(
            quantity: DecimalUtils.roundQty(parsed),
            lineTotal: lineTotal,
            enteredByPrice: false,
          );
          _errorText = null;
        });
      }
    } on DumbScaleException catch (e) {
      setState(() {
        _computed = null;
        _errorText = e.message;
      });
    }
  }

  void _applyQuickValue(String raw) {
    final formatted = _mode == _ScaleInputMode.price
        ? MoneyInputFormatter.format(raw)
        : raw;
    _controller.text = formatted;
    _controller.selection = TextSelection.collapsed(offset: formatted.length);
    _recalculate();
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.entry.product;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isEditing =
        widget.initialQuantity != null || widget.initialLineTotal != null;
    final stock = widget.entry.effectiveStock;
    final stockTone = stock < Decimal.zero
        ? StatusTone.danger
        : (stock <= product.minStock ? StatusTone.warning : StatusTone.neutral);

    final mutedHintStyle = TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.w400,
      color: AppColors.inkMuted.withValues(alpha: 0.55),
    );

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.90,
      ),
      child: SafeArea(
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
                          product.name,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: AppColors.inkPrimary,
                              ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${DecimalUtils.formatUzs(product.sellingPrice)} / kg',
                          style: AppTypography.tabular(
                            const TextStyle(
                              color: AppColors.inkSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  StatusPill(
                    label: DecimalUtils.formatQty(
                      stock,
                      unitType: product.unitType,
                    ),
                    tone: stockTone,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              SegmentedButton<_ScaleInputMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment<_ScaleInputMode>(
                    value: _ScaleInputMode.price,
                    label: Text(AppStringsUz.dumbScaleModePrice),
                    icon: Icon(Icons.payments_outlined),
                  ),
                  ButtonSegment<_ScaleInputMode>(
                    value: _ScaleInputMode.weight,
                    label: Text(AppStringsUz.dumbScaleModeWeight),
                    icon: Icon(Icons.scale_outlined),
                  ),
                ],
                selected: <_ScaleInputMode>{_mode},
                onSelectionChanged: (selection) {
                  final nextMode = selection.first;
                  if (nextMode == _mode) return;
                  final prev = _computed;
                  setState(() {
                    _mode = nextMode;
                    if (prev != null) {
                      final nextText = nextMode == _ScaleInputMode.weight
                          ? DecimalUtils.formatQty(prev.quantity)
                          : MoneyInputFormatter.format(
                              DecimalUtils.toInputMoneyString(prev.lineTotal),
                            );
                      _controller.value = TextEditingValue(
                        text: nextText,
                        selection: TextSelection.collapsed(
                          offset: nextText.length,
                        ),
                      );
                      _errorText = null;
                    } else {
                      _controller.clear();
                      _computed = null;
                      _errorText = null;
                    }
                  });
                  if (prev != null) {
                    _recalculate();
                  }
                },
              ),
          const SizedBox(height: AppSpacing.lg),
          if (_mode == _ScaleInputMode.price)
            MoneyField(
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) {
                if (_computed != null) {
                  Navigator.of(context).pop(_computed);
                }
              },
              style: AppTypography.tabular(
                const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              decoration: InputDecoration(hintStyle: mutedHintStyle),
              onChanged: (_) => _recalculate(),
              labelText: AppStringsUz.dumbScaleModePrice,
              hintText: '6 500',
              errorText: _errorText,
            )
          else
            TextField(
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) {
                if (_computed != null) {
                  Navigator.of(context).pop(_computed);
                }
              },
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: AppTypography.tabular(
                const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              inputFormatters: [DecimalTextInputFormatter(decimalRange: 3)],
              onChanged: (_) => _recalculate(),
              decoration: InputDecoration(
                labelText: AppStringsUz.dumbScaleModeWeight,
                hintText: '0.5',
                hintStyle: mutedHintStyle,
                errorText: _errorText,
              ),
            ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _mode == _ScaleInputMode.price
                ? [
                    ActionChip(
                      label: const Text("2 000 so'm"),
                      onPressed: () => _applyQuickValue('2000'),
                    ),
                    ActionChip(
                      label: const Text("5 000 so'm"),
                      onPressed: () => _applyQuickValue('5000'),
                    ),
                    ActionChip(
                      label: const Text("10 000 so'm"),
                      onPressed: () => _applyQuickValue('10000'),
                    ),
                    ActionChip(
                      label: const Text("15 000 so'm"),
                      onPressed: () => _applyQuickValue('15000'),
                    ),
                    ActionChip(
                      label: const Text("20 000 so'm"),
                      onPressed: () => _applyQuickValue('20000'),
                    ),
                  ]
                : [
                    ActionChip(
                      label: const Text('0.1 kg'),
                      onPressed: () => _applyQuickValue('0.1'),
                    ),
                    ActionChip(
                      label: const Text('0.2 kg'),
                      onPressed: () => _applyQuickValue('0.2'),
                    ),
                    ActionChip(
                      label: const Text('0.25 kg'),
                      onPressed: () => _applyQuickValue('0.25'),
                    ),
                    ActionChip(
                      label: const Text('0.5 kg'),
                      onPressed: () => _applyQuickValue('0.5'),
                    ),
                    ActionChip(
                      label: const Text('1 kg'),
                      onPressed: () => _applyQuickValue('1'),
                    ),
                    ActionChip(
                      label: const Text('2 kg'),
                      onPressed: () => _applyQuickValue('2'),
                    ),
                  ],
          ),
          if (_computed != null) ...[
            const SizedBox(height: AppSpacing.lg),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.emeraldBg,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.emeraldBorder),
              ),
              child: Text(
                _mode == _ScaleInputMode.price
                    ? '≈ ${DecimalUtils.formatQty(_computed!.quantity, unitType: 'kg')} × ${DecimalUtils.formatUzs(product.sellingPrice)}'
                    : '${DecimalUtils.formatUzs(_computed!.lineTotal)} (${DecimalUtils.formatQty(_computed!.quantity, unitType: 'kg')})',
                style: AppTypography.tabular(
                  const TextStyle(
                    color: AppColors.emeraldInk,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          TactilePress(
            enabled: _computed != null,
            child: FilledButton(
              onPressed: _computed == null
                  ? null
                  : () => Navigator.of(context).pop(_computed),
              child: Text(
                isEditing ? AppStringsUz.save : AppStringsUz.addToCart,
              ),
            ),
          ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
