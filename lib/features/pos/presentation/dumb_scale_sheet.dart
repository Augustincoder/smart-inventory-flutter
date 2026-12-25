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
  return showAppFloatingSheet<DumbScaleResult>(
    context: context,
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

  void _switchMode(_ScaleInputMode nextMode) {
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
          selection: TextSelection.collapsed(offset: nextText.length),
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
    final isEditing =
        widget.initialQuantity != null || widget.initialLineTotal != null;
    final stock = widget.entry.effectiveStock;
    final stockTone = stock < Decimal.zero
        ? StatusTone.danger
        : (stock <= product.minStock ? StatusTone.warning : StatusTone.neutral);

    final mutedHintStyle = TextStyle(
      fontFamily: AppTypography.headingFamily,
      fontSize: 22,
      fontWeight: FontWeight.w500,
      color: AppColors.inkMuted.withValues(alpha: 0.45),
    );

    final quickValues = _mode == _ScaleInputMode.price
        ? const [
            ('2 000', '2000'),
            ('5 000', '5000'),
            ('10 000', '10000'),
            ('15 000', '15000'),
            ('20 000', '20000'),
          ]
        : const [
            ('0.1 kg', '0.1'),
            ('0.2 kg', '0.2'),
            ('0.25 kg', '0.25'),
            ('0.5 kg', '0.5'),
            ('1 kg', '1'),
            ('2 kg', '2'),
          ];

    return AppFloatingSheetFrame(
      title: product.name,
      subtitle: '${DecimalUtils.formatUzs(product.sellingPrice)} / kg',
      trailing: StatusPill(
        label: DecimalUtils.formatQty(stock, unitType: product.unitType),
        tone: stockTone,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (product.sellingPrice <= Decimal.zero) ...[
            const AppAlertBanner(
              message: "Sotuv narxi 0 dan katta bo'lishi kerak",
              tone: AppAlertTone.danger,
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          AppPillTrack<_ScaleInputMode>(
            values: const [_ScaleInputMode.price, _ScaleInputMode.weight],
            selected: _mode,
            labelBuilder: (m) => m == _ScaleInputMode.price
                ? AppStringsUz.dumbScaleModePrice
                : AppStringsUz.dumbScaleModeWeight,
            onChanged: _switchMode,
          ),
          const SizedBox(height: AppSpacing.md),
          // Wise-inspired dual readout conversion container
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
                    style: AppTypography.displayFigure(
                      24,
                      color: AppColors.inkPrimary,
                      weight: FontWeight.w700,
                    ),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: AppColors.surface,
                      hintStyle: mutedHintStyle,
                    ),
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
                    style: AppTypography.displayFigure(
                      24,
                      color: AppColors.inkPrimary,
                      weight: FontWeight.w700,
                    ),
                    inputFormatters: [
                      DecimalTextInputFormatter(decimalRange: 3),
                    ],
                    onChanged: (_) => _recalculate(),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: AppColors.surface,
                      labelText: AppStringsUz.dumbScaleModeWeight,
                      hintText: '0.5',
                      hintStyle: mutedHintStyle,
                      errorText: _errorText,
                    ),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 0.5,
                        color: AppColors.borderStrong,
                      ),
                    ),
                    GestureDetector(
                      onTap: () => _switchMode(
                        _mode == _ScaleInputMode.price
                            ? _ScaleInputMode.weight
                            : _ScaleInputMode.price,
                      ),
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 10),
                        width: 28,
                        height: 28,
                        decoration: const BoxDecoration(
                          color: AppColors.surface,
                          shape: BoxShape.circle,
                          boxShadow: AppShadows.subtlePill,
                        ),
                        child: const Icon(
                          Icons.swap_vert_rounded,
                          size: 16,
                          color: AppColors.inkPrimary,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Container(
                        height: 0.5,
                        color: AppColors.borderStrong,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _mode == _ScaleInputMode.price
                          ? "Hisoblangan og'irlik"
                          : 'Jami summa',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.inkSecondary,
                      ),
                    ),
                    Text(
                      _computed == null
                          ? '—'
                          : (_mode == _ScaleInputMode.price
                                ? '≈ ${DecimalUtils.formatQty(_computed!.quantity, unitType: 'kg')}'
                                : DecimalUtils.formatUzs(_computed!.lineTotal)),
                      style: AppTypography.displayFigure(
                        20,
                        color: _computed == null
                            ? AppColors.inkMuted
                            : AppColors.emeraldInk,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: quickValues
                .map(
                  (pair) => ActionChip(
                    backgroundColor: AppColors.surfaceSubtle,
                    side: BorderSide.none,
                    labelStyle: AppTypography.tabular(
                      const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                    label: Text(pair.$1),
                    onPressed: () => _applyQuickValue(pair.$2),
                  ),
                )
                .toList(growable: false),
          ),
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
    );
  }
}
