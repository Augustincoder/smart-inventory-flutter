import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/utils/decimal_input_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/dumb_scale_calc.dart';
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
  ProductWithEffectiveStock entry,
) {
  return showModalBottomSheet<DumbScaleResult>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _DumbScaleSheet(entry: entry),
  );
}

class _DumbScaleSheet extends StatefulWidget {
  const _DumbScaleSheet({required this.entry});

  final ProductWithEffectiveStock entry;

  @override
  State<_DumbScaleSheet> createState() => _DumbScaleSheetState();
}

class _DumbScaleSheetState extends State<_DumbScaleSheet> {
  final _controller = TextEditingController();
  _ScaleInputMode _mode = _ScaleInputMode.price;
  DumbScaleResult? _computed;
  String? _errorText;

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
    _controller.text = raw;
    _controller.selection = TextSelection.collapsed(offset: raw.length);
    _recalculate();
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.entry.product;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            product.name,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${DecimalUtils.formatUzs(product.sellingPrice)} / kg • '
            'Qoldiq: ${DecimalUtils.formatQty(widget.entry.effectiveStock, unitType: product.unitType)}',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Colors.grey.shade700,
            ),
          ),
          const SizedBox(height: 16),
          SegmentedButton<_ScaleInputMode>(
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
              setState(() {
                _mode = selection.first;
                _controller.clear();
                _computed = null;
                _errorText = null;
              });
            },
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              DecimalTextInputFormatter(
                decimalRange: _mode == _ScaleInputMode.price ? 2 : 3,
              ),
            ],
            onChanged: (_) => _recalculate(),
            decoration: InputDecoration(
              labelText:
                  _mode == _ScaleInputMode.price
                      ? AppStringsUz.dumbScaleModePrice
                      : AppStringsUz.dumbScaleModeWeight,
              hintText: _mode == _ScaleInputMode.price ? '6500' : '0.5',
              errorText: _errorText,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children:
                _mode == _ScaleInputMode.price
                    ? [
                      ActionChip(
                        label: const Text("5 000 so'm"),
                        onPressed: () => _applyQuickValue('5000'),
                      ),
                      ActionChip(
                        label: const Text("10 000 so'm"),
                        onPressed: () => _applyQuickValue('10000'),
                      ),
                      ActionChip(
                        label: const Text("20 000 so'm"),
                        onPressed: () => _applyQuickValue('20000'),
                      ),
                    ]
                    : [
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
                    ],
          ),
          const SizedBox(height: 16),
          if (_computed != null)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.teal.shade50,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _mode == _ScaleInputMode.price
                    ? '≈ ${DecimalUtils.formatQty(_computed!.quantity, unitType: 'kg')} × ${DecimalUtils.formatUzs(product.sellingPrice)}'
                    : '${DecimalUtils.formatUzs(_computed!.lineTotal)} (${DecimalUtils.formatQty(_computed!.quantity, unitType: 'kg')})',
                style: TextStyle(
                  color: Colors.teal.shade900,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed:
                _computed == null
                    ? null
                    : () => Navigator.of(context).pop(_computed),
            child: const Text(AppStringsUz.addToCart),
          ),
        ],
      ),
    );
  }
}
