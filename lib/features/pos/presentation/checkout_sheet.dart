import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/utils/decimal_input_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../domain/pos_models.dart';
import 'pos_controller.dart';

Future<PosCheckoutResult?> showCheckoutSheet(BuildContext context) {
  return showModalBottomSheet<PosCheckoutResult>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _CheckoutSheet(),
  );
}

class _CheckoutSheet extends ConsumerStatefulWidget {
  const _CheckoutSheet();

  @override
  ConsumerState<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends ConsumerState<_CheckoutSheet> {
  final _cashController = TextEditingController();
  final _noteController = TextEditingController();
  PaymentType _paymentType = PaymentType.cash;

  @override
  void dispose() {
    _cashController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    try {
      final result = await ref
          .read(posControllerProvider.notifier)
          .completeSale(
            paymentType: _paymentType,
            note: _noteController.text,
          );
      if (mounted) {
        Navigator.of(context).pop(result);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStringsUz.unknownError)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final posState = ref.watch(posControllerProvider);
    final total = posState.totalAmount;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    final cashReceived = DecimalUtils.tryParse(_cashController.text);
    final changeDue =
        cashReceived == null
            ? null
            : DecimalUtils.roundMoney(cashReceived - total);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              AppStringsUz.totalSumLabel,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Colors.grey.shade600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              DecimalUtils.formatUzs(total),
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            if (posState.hasNegativeStock) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber.shade300),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: Colors.amber.shade900,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        AppStringsUz.negativeStockWarning,
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              AppStringsUz.paymentTypeLabel,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: PaymentType.values
                  .map(
                    (type) => ChoiceChip(
                      label: Text(type.labelUz),
                      selected: _paymentType == type,
                      onSelected: (_) => setState(() => _paymentType = type),
                    ),
                  )
                  .toList(growable: false),
            ),
            if (_paymentType == PaymentType.cash) ...[
              const SizedBox(height: 16),
              TextField(
                controller: _cashController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [DecimalTextInputFormatter(decimalRange: 2)],
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: AppStringsUz.cashReceivedLabel,
                  hintText: '50000',
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  ActionChip(
                    label: Text(DecimalUtils.formatUzs(total)),
                    onPressed: () {
                      _cashController.text = DecimalUtils.toApiMoneyString(total);
                      setState(() {});
                    },
                  ),
                  ActionChip(
                    label: const Text("50 000 so'm"),
                    onPressed: () {
                      _cashController.text = '50000';
                      setState(() {});
                    },
                  ),
                  ActionChip(
                    label: const Text("100 000 so'm"),
                    onPressed: () {
                      _cashController.text = '100000';
                      setState(() {});
                    },
                  ),
                ],
              ),
              if (changeDue != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color:
                        changeDue < Decimal.zero
                            ? Colors.red.shade50
                            : Colors.green.shade50,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        changeDue < Decimal.zero
                            ? AppStringsUz.insufficientCash
                            : AppStringsUz.changeDueLabel,
                        style: TextStyle(
                          color:
                              changeDue < Decimal.zero
                                  ? Colors.red.shade900
                                  : Colors.green.shade900,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        DecimalUtils.formatUzs(changeDue),
                        style: TextStyle(
                          color:
                              changeDue < Decimal.zero
                                  ? Colors.red.shade900
                                  : Colors.green.shade900,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
            if (_paymentType == PaymentType.debt ||
                _paymentType == PaymentType.mixed) ...[
              const SizedBox(height: 16),
              TextField(
                controller: _noteController,
                decoration: const InputDecoration(
                  labelText: AppStringsUz.customerNoteLabel,
                  hintText: AppStringsUz.customerNoteHint,
                ),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: posState.isCheckingOut ? null : _submit,
              child: const Text(AppStringsUz.finishSaleButton),
            ),
          ],
        ),
      ),
    );
  }
}
