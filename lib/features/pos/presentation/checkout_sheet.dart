import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_input_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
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

  IconData _paymentIcon(PaymentType type) {
    return switch (type) {
      PaymentType.cash => Icons.payments_outlined,
      PaymentType.card => Icons.credit_card_rounded,
      PaymentType.debt => Icons.handshake_outlined,
      PaymentType.mixed => Icons.account_balance_wallet_outlined,
    };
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
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppStringsUz.totalSumLabel,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    DecimalUtils.formatUzs(total),
                    style: AppTypography.tabular(
                      Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (posState.hasNegativeStock) ...[
              const SizedBox(height: AppSpacing.md),
              const AppAlertBanner(
                message: AppStringsUz.negativeStockWarning,
                tone: AppAlertTone.warning,
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Text(
              AppStringsUz.paymentTypeLabel,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: PaymentType.values
                  .map(
                    (type) => ChoiceChip(
                      avatar: Icon(
                        _paymentIcon(type),
                        size: 16,
                        color:
                            _paymentType == type
                                ? Colors.white
                                : AppColors.inkSecondary,
                      ),
                      selectedColor: AppColors.brandSlate,
                      labelStyle: TextStyle(
                        color:
                            _paymentType == type
                                ? Colors.white
                                : AppColors.inkPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                      showCheckmark: false,
                      label: Text(type.labelUz),
                      selected: _paymentType == type,
                      onSelected: (_) => setState(() => _paymentType = type),
                    ),
                  )
                  .toList(growable: false),
            ),
            if (_paymentType == PaymentType.cash) ...[
              const SizedBox(height: AppSpacing.lg),
              TextField(
                controller: _cashController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                style: AppTypography.tabular(
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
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
                const SizedBox(height: AppSpacing.md),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color:
                        changeDue < Decimal.zero
                            ? AppColors.crimsonBg
                            : AppColors.emeraldBg,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(
                      color:
                          changeDue < Decimal.zero
                              ? AppColors.crimsonBorder
                              : AppColors.emeraldBorder,
                    ),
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
                                  ? AppColors.crimsonInk
                                  : AppColors.emeraldInk,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        DecimalUtils.formatUzs(changeDue),
                        style: AppTypography.tabular(
                          TextStyle(
                            color:
                                changeDue < Decimal.zero
                                    ? AppColors.crimsonInk
                                    : AppColors.emeraldInk,
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
            if (_paymentType == PaymentType.debt ||
                _paymentType == PaymentType.mixed) ...[
              const SizedBox(height: AppSpacing.lg),
              TextField(
                controller: _noteController,
                decoration: const InputDecoration(
                  labelText: AppStringsUz.customerNoteLabel,
                  hintText: AppStringsUz.customerNoteHint,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.xl),
            TactilePress(
              enabled: !posState.isCheckingOut,
              child: FilledButton(
                onPressed: posState.isCheckingOut ? null : _submit,
                child: const Text(AppStringsUz.finishSaleButton),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
