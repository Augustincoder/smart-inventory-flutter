import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_input_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/local/app_database.dart';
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
  final _mixedCardController = TextEditingController();
  final _mixedCashController = TextEditingController();
  final _noteController = TextEditingController();
  PaymentType _paymentType = PaymentType.cash;
  String? _noteError;
  String? _mixedError;
  List<String> _recentDebtNotes = const <String>[];

  @override
  void initState() {
    super.initState();
    unawaited(_loadRecentDebtNotes());
  }

  Future<void> _loadRecentDebtNotes() async {
    try {
      final notes = await ref
          .read(appDatabaseProvider)
          .salesDao
          .getRecentDebtNotes();
      if (mounted && notes.isNotEmpty) {
        setState(() => _recentDebtNotes = notes);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _cashController.dispose();
    _mixedCardController.dispose();
    _mixedCashController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _onMixedCardChanged(String raw, Decimal total) {
    final card = DecimalUtils.tryParse(raw);
    setState(() {
      _mixedError = null;
      if (card != null && card >= Decimal.zero) {
        final rem = DecimalUtils.roundMoney(total - card);
        final clamped = rem < Decimal.zero ? Decimal.zero : rem;
        _mixedCashController.text = DecimalUtils.toInputMoneyString(clamped);
      } else if (raw.trim().isEmpty) {
        _mixedCashController.clear();
      }
    });
  }

  void _onMixedCashChanged(String raw, Decimal total) {
    final cash = DecimalUtils.tryParse(raw);
    setState(() {
      _mixedError = null;
      if (cash != null && cash >= Decimal.zero) {
        final rem = DecimalUtils.roundMoney(total - cash);
        final clamped = rem < Decimal.zero ? Decimal.zero : rem;
        _mixedCardController.text = DecimalUtils.toInputMoneyString(clamped);
      } else if (raw.trim().isEmpty) {
        _mixedCardController.clear();
      }
    });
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
    if (_paymentType == PaymentType.debt &&
        _noteController.text.trim().isEmpty) {
      setState(() => _noteError = 'Nasiya uchun mijoz ismini kiriting');
      return;
    }

    var finalNote = _noteController.text.trim();
    if (_paymentType == PaymentType.mixed) {
      final hasCard = _mixedCardController.text.trim().isNotEmpty;
      final hasCash = _mixedCashController.text.trim().isNotEmpty;
      if (hasCard || hasCash) {
        final total = ref.read(posControllerProvider).totalAmount;
        final cardAmt =
            DecimalUtils.tryParse(_mixedCardController.text) ?? Decimal.zero;
        final cashAmt =
            DecimalUtils.tryParse(_mixedCashController.text) ?? Decimal.zero;
        if (cardAmt <= Decimal.zero ||
            cashAmt <= Decimal.zero ||
            DecimalUtils.roundMoney(cardAmt + cashAmt) != total) {
          setState(
            () => _mixedError =
                'Karta va naqd summasi jami summaga teng bo\'lishi kerak',
          );
          return;
        }
        final splitNote =
            'Karta: ${DecimalUtils.formatUzs(cardAmt)}, Naqd: ${DecimalUtils.formatUzs(cashAmt)}';
        finalNote =
            finalNote.isEmpty ? splitNote : '$splitNote • $finalNote';
      }
    }

    final cashReceived =
        _paymentType == PaymentType.cash
            ? DecimalUtils.tryParse(_cashController.text)
            : null;

    try {
      final result = await ref
          .read(posControllerProvider.notifier)
          .completeSale(
            paymentType: _paymentType,
            note: finalNote,
            cashReceived: cashReceived,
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
    final cashInsufficient =
        _paymentType == PaymentType.cash &&
        changeDue != null &&
        changeDue < Decimal.zero;
    final cashSuggestions = DecimalUtils.suggestUzsCashAmounts(total);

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
                      onSelected:
                          (_) => setState(() {
                            _paymentType = type;
                            _noteError = null;
                            _mixedError = null;
                          }),
                    ),
                  )
                  .toList(growable: false),
            ),
            if (_paymentType == PaymentType.cash) ...[
              const SizedBox(height: AppSpacing.lg),
              TextField(
                controller: _cashController,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) {
                  if (!posState.isCheckingOut && !cashInsufficient) {
                    unawaited(_submit());
                  }
                },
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
                runSpacing: 8,
                children: cashSuggestions
                    .map(
                      (amount) => ActionChip(
                        label: Text(
                          DecimalUtils.formatUzs(amount),
                          style: AppTypography.tabular(
                            const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        onPressed: () {
                          _cashController.text =
                              DecimalUtils.toInputMoneyString(amount);
                          setState(() {});
                        },
                      ),
                    )
                    .toList(growable: false),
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
            if (_paymentType == PaymentType.mixed) ...[
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _mixedCardController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: AppTypography.tabular(
                        const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      inputFormatters: [
                        DecimalTextInputFormatter(decimalRange: 2),
                      ],
                      onChanged: (val) => _onMixedCardChanged(val, total),
                      decoration: const InputDecoration(
                        labelText: 'Karta (so\'m)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _mixedCashController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: AppTypography.tabular(
                        const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      inputFormatters: [
                        DecimalTextInputFormatter(decimalRange: 2),
                      ],
                      onChanged: (val) => _onMixedCashChanged(val, total),
                      decoration: const InputDecoration(
                        labelText: 'Naqd (so\'m)',
                      ),
                    ),
                  ),
                ],
              ),
              if (_mixedError != null) ...[
                const SizedBox(height: 8),
                AppAlertBanner(
                  message: _mixedError!,
                  tone: AppAlertTone.danger,
                ),
              ],
            ],
            if (_paymentType == PaymentType.debt ||
                _paymentType == PaymentType.mixed) ...[
              const SizedBox(height: AppSpacing.lg),
              TextField(
                controller: _noteController,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) {
                  if (!posState.isCheckingOut) unawaited(_submit());
                },
                onChanged: (_) {
                  if (_noteError != null) {
                    setState(() => _noteError = null);
                  }
                },
                decoration: InputDecoration(
                  labelText:
                      _paymentType == PaymentType.mixed
                          ? 'Izoh (ixtiyoriy)'
                          : AppStringsUz.customerNoteLabel,
                  hintText: AppStringsUz.customerNoteHint,
                  errorText: _noteError,
                ),
              ),
              if (_paymentType == PaymentType.debt &&
                  _recentDebtNotes.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _recentDebtNotes
                      .map(
                        (name) => ActionChip(
                          avatar: const Icon(Icons.person_outline, size: 15),
                          label: Text(name),
                          onPressed: () {
                            _noteController.text = name;
                            setState(() => _noteError = null);
                          },
                        ),
                      )
                      .toList(growable: false),
                ),
              ],
            ],
            const SizedBox(height: AppSpacing.xl),
            TactilePress(
              enabled: !posState.isCheckingOut && !cashInsufficient,
              child: FilledButton(
                onPressed:
                    posState.isCheckingOut || cashInsufficient ? null : _submit,
                child: const Text(AppStringsUz.finishSaleButton),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
