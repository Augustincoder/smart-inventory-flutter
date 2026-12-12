import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/draft_form_mixin.dart';
import '../../../core/utils/money_input_formatter.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../core/widgets/money_field.dart';
import '../../../data/local/app_database.dart';
import '../../../data/remote/finance_api.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';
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

class _CheckoutSheetState extends ConsumerState<_CheckoutSheet>
    with DraftFormMixin<_CheckoutSheet> {
  final _cashController = TextEditingController();
  final _discountController = TextEditingController();
  final _mixedCardController = TextEditingController();
  final _mixedCashController = TextEditingController();
  final _noteController = TextEditingController();

  PaymentType _paymentType = PaymentType.cash;
  String? _noteError;
  String? _mixedError;
  String? _discountError;
  bool _showDiscountInput = false;
  List<String> _recentDebtNotes = const <String>[];
  List<DebtCustomerDto> _debtCustomers = const <DebtCustomerDto>[];
  DebtCustomerDto? _selectedDebtCustomer;

  @override
  String get draftKey => 'checkout:draft';

  @override
  Map<String, dynamic> collectDraft() => {
    'paymentType': _paymentType.value,
    'discount': _discountController.text,
    'cash': _cashController.text,
    'mixedCard': _mixedCardController.text,
    'mixedCash': _mixedCashController.text,
    'note': _noteController.text,
    'showDiscountInput': _showDiscountInput,
  };

  @override
  void applyDraft(Map<String, dynamic> data) {
    final type = data['paymentType'] as String?;
    if (type != null) {
      _paymentType = PaymentType.values.firstWhere(
        (t) => t.value == type,
        orElse: () => PaymentType.cash,
      );
    }
    String money(String key) =>
        MoneyInputFormatter.format((data[key] as String?) ?? '');
    _discountController.text = money('discount');
    _cashController.text = money('cash');
    _mixedCardController.text = money('mixedCard');
    _mixedCashController.text = money('mixedCash');
    _noteController.text = (data['note'] as String?) ?? '';
    _showDiscountInput = (data['showDiscountInput'] as bool?) ?? false;
  }

  @override
  void initState() {
    super.initState();
    unawaited(restoreDraft());
    unawaited(_loadDebtOptions());
  }

  Future<void> _loadDebtOptions() async {
    try {
      final notes = await ref
          .read(appDatabaseProvider)
          .salesDao
          .getRecentDebtNotes();
      if (mounted && notes.isNotEmpty) {
        setState(() => _recentDebtNotes = notes);
      }
    } catch (_) {}

    try {
      final res = await ref.read(financeApiProvider).listDebtCustomers();
      if (mounted && res.customers.isNotEmpty) {
        setState(() => _debtCustomers = res.customers);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    disposeDraft();
    _cashController.dispose();
    _discountController.dispose();
    _mixedCardController.dispose();
    _mixedCashController.dispose();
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

  Decimal _parsedDiscount(Decimal subtotal) {
    final parsed = DecimalUtils.tryParse(_discountController.text);
    if (parsed == null || parsed <= Decimal.zero) return Decimal.zero;
    return DecimalUtils.roundMoney(parsed);
  }

  String? _validateDiscount(Decimal subtotal, Decimal discount) {
    if (discount <= Decimal.zero) return null;
    if (discount > subtotal) {
      return 'Chegirma jami summadan oshishi mumkin emas';
    }
    final isCashier =
        ref.read(authControllerProvider).user?.role == UserRole.cashier;
    if (isCashier) {
      final maxUzs = Decimal.fromInt(10000);
      final pct = subtotal > Decimal.zero
          ? DecimalUtils.divideAndRound(
              discount * Decimal.fromInt(100),
              subtotal,
              2,
            )
          : Decimal.fromInt(100);
      if (discount > maxUzs || pct > Decimal.fromInt(10)) {
        return 'Sotuvchi uchun maks. chegirma: 10% va 10 000 so\'m';
      }
    }
    return null;
  }

  List<Decimal> _suggestRoundingDiscounts(Decimal subtotal) {
    if (subtotal <= Decimal.zero) return const <Decimal>[];
    final suggestions = <Decimal>[];
    final seen = <String>{};
    for (final stepInt in [500, 1000, 5000]) {
      final step = Decimal.fromInt(stepInt);
      final remainder = subtotal.remainder(step);
      if (remainder > Decimal.zero && remainder < subtotal) {
        final disc = DecimalUtils.roundMoney(remainder);
        if (_validateDiscount(subtotal, disc) == null) {
          final key = DecimalUtils.toApiMoneyString(disc);
          if (seen.add(key)) {
            suggestions.add(disc);
          }
        }
      }
    }
    return suggestions;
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
    scheduleDraftSave();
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
    scheduleDraftSave();
  }

  Future<void> _createDebtCustomerInline() async {
    final created = await showDialog<DebtCustomerDto>(
      context: context,
      builder: (_) => const _QuickDebtCustomerDialog(),
    );
    if (created != null && mounted) {
      setState(() {
        _debtCustomers = [created, ..._debtCustomers];
        _selectedDebtCustomer = created;
        _noteController.text = created.fullName;
        _noteError = null;
      });
      scheduleDraftSave();
    }
  }

  Future<void> _submit() async {
    final subtotal = ref.read(posControllerProvider).totalAmount;
    final discount = _parsedDiscount(subtotal);
    final discErr = _validateDiscount(subtotal, discount);
    if (discErr != null) {
      setState(() => _discountError = discErr);
      return;
    }

    final finalTotal = DecimalUtils.roundMoney(subtotal - discount);

    if (_paymentType == PaymentType.debt &&
        _noteController.text.trim().isEmpty &&
        _selectedDebtCustomer == null) {
      setState(() => _noteError = 'Nasiya uchun mijoz ismini kiriting');
      return;
    }

    var finalNote = _noteController.text.trim();
    if (_paymentType == PaymentType.debt &&
        finalNote.isEmpty &&
        _selectedDebtCustomer != null) {
      finalNote = _selectedDebtCustomer!.fullName;
    }

    if (_paymentType == PaymentType.mixed) {
      final hasCard = _mixedCardController.text.trim().isNotEmpty;
      final hasCash = _mixedCashController.text.trim().isNotEmpty;
      if (hasCard || hasCash) {
        final cardAmt =
            DecimalUtils.tryParse(_mixedCardController.text) ?? Decimal.zero;
        final cashAmt =
            DecimalUtils.tryParse(_mixedCashController.text) ?? Decimal.zero;
        if (cardAmt <= Decimal.zero ||
            cashAmt <= Decimal.zero ||
            DecimalUtils.roundMoney(cardAmt + cashAmt) != finalTotal) {
          setState(
            () => _mixedError =
                'Karta va naqd summasi jami summaga teng bo\'lishi kerak',
          );
          return;
        }
        final splitNote =
            'Karta: ${DecimalUtils.formatUzs(cardAmt)}, Naqd: ${DecimalUtils.formatUzs(cashAmt)}';
        finalNote = finalNote.isEmpty ? splitNote : '$splitNote • $finalNote';
      }
    }

    final cashReceived = _paymentType == PaymentType.cash
        ? DecimalUtils.tryParse(_cashController.text)
        : null;

    try {
      final result = await ref
          .read(posControllerProvider.notifier)
          .completeSale(
            paymentType: _paymentType,
            note: finalNote,
            cashReceived: cashReceived,
            discountAmount: discount > Decimal.zero ? discount : null,
            debtCustomerId: _paymentType == PaymentType.debt
                ? _selectedDebtCustomer?.id
                : null,
          );
      if (mounted) {
        await clearDraft();
        if (mounted) Navigator.of(context).pop(result);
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
    final subtotal = posState.totalAmount;
    final discount = _parsedDiscount(subtotal);
    final discErr = _validateDiscount(subtotal, discount);
    final total = subtotal > discount
        ? DecimalUtils.roundMoney(subtotal - discount)
        : Decimal.zero;
    final roundingChips = _suggestRoundingDiscounts(subtotal);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    final cashReceived = DecimalUtils.tryParse(_cashController.text);
    final changeDue = cashReceived == null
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
            if (draftWasRestored) ...[
              const AppAlertBanner(
                message: AppStringsUz.draftRestored,
                tone: AppAlertTone.info,
                icon: Icons.restore_rounded,
              ),
              const SizedBox(height: 10),
            ],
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
                  Row(
                    children: [
                      Text(
                        AppStringsUz.totalSumLabel,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.inkSecondary,
                        ),
                      ),
                      const Spacer(),
                      if (discount > Decimal.zero && discErr == null)
                        StatusPill(
                          label: '-${DecimalUtils.formatUzs(discount)}',
                          tone: StatusTone.success,
                        ),
                    ],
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
                  if (discount > Decimal.zero && discErr == null)
                    Text(
                      'Asl summa: ${DecimalUtils.formatUzs(subtotal)}',
                      style: AppTypography.tabular(
                        const TextStyle(
                          fontSize: 12,
                          color: AppColors.inkMuted,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  'Yaxlitlash / Chegirma',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.inkSecondary,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                  ),
                  onPressed: () {
                    setState(() {
                      _showDiscountInput = !_showDiscountInput;
                      if (!_showDiscountInput) {
                        _discountController.clear();
                        _discountError = null;
                        _mixedCardController.clear();
                        _mixedCashController.clear();
                        _mixedError = null;
                      }
                    });
                    scheduleDraftSave();
                  },
                  icon: Icon(
                    _showDiscountInput
                        ? Icons.close_rounded
                        : Icons.discount_outlined,
                    size: 16,
                  ),
                  label: Text(
                    _showDiscountInput ? 'Bekor' : 'Qo\'lda kiritish',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
            if (roundingChips.isNotEmpty || discount > Decimal.zero) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ...roundingChips.map((disc) {
                    final target = DecimalUtils.roundMoney(subtotal - disc);
                    final isSelected = discount == disc;
                    return ChoiceChip(
                      label: Text(
                        '${DecimalUtils.formatUzs(target, withSuffix: false)} (-${DecimalUtils.formatUzs(disc, withSuffix: false)})',
                        style: AppTypography.tabular(
                          const TextStyle(fontSize: 12),
                        ),
                      ),
                      selected: isSelected,
                      onSelected: (sel) {
                        setState(() {
                          _discountController.text = sel
                              ? DecimalUtils.toInputMoneyString(disc)
                              : '';
                          _discountError = null;
                          _mixedCardController.clear();
                          _mixedCashController.clear();
                          _mixedError = null;
                        });
                        scheduleDraftSave();
                      },
                    );
                  }),
                ],
              ),
            ],
            if (_showDiscountInput) ...[
              const SizedBox(height: 8),
              MoneyField(
                controller: _discountController,
                labelText: 'Chegirma summasi (so\'m)',
                errorText: _discountError ?? discErr,
                onChanged: (_) {
                  setState(() {
                    _discountError = null;
                    _mixedCardController.clear();
                    _mixedCashController.clear();
                    _mixedError = null;
                  });
                  scheduleDraftSave();
                },
              ),
            ] else if (_discountError != null || discErr != null) ...[
              const SizedBox(height: 6),
              AppAlertBanner(
                message: _discountError ?? discErr!,
                tone: AppAlertTone.danger,
              ),
            ],
            if (posState.hasNegativeStock) ...[
              const SizedBox(height: AppSpacing.md),
              const AppAlertBanner(
                message: AppStringsUz.negativeStockWarning,
                tone: AppAlertTone.warning,
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Text(
              AppStringsUz.paymentTypeLabel,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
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
                        color: _paymentType == type
                            ? Colors.white
                            : AppColors.inkSecondary,
                      ),
                      selectedColor: AppColors.brandSlate,
                      labelStyle: TextStyle(
                        color: _paymentType == type
                            ? Colors.white
                            : AppColors.inkPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                      showCheckmark: false,
                      label: Text(type.labelUz),
                      selected: _paymentType == type,
                      onSelected: (_) {
                        setState(() {
                          _paymentType = type;
                          _noteError = null;
                          _mixedError = null;
                        });
                        scheduleDraftSave();
                      },
                    ),
                  )
                  .toList(growable: false),
            ),
            if (_paymentType == PaymentType.cash) ...[
              const SizedBox(height: AppSpacing.lg),
              MoneyField(
                controller: _cashController,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) {
                  if (!posState.isCheckingOut && !cashInsufficient) {
                    unawaited(_submit());
                  }
                },
                style: AppTypography.tabular(
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                onChanged: (_) {
                  setState(() {});
                  scheduleDraftSave();
                },
                labelText: AppStringsUz.cashReceivedLabel,
                hintText: '50000',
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
                          scheduleDraftSave();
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
                    color: changeDue < Decimal.zero
                        ? AppColors.crimsonBg
                        : AppColors.emeraldBg,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(
                      color: changeDue < Decimal.zero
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
                          color: changeDue < Decimal.zero
                              ? AppColors.crimsonInk
                              : AppColors.emeraldInk,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        DecimalUtils.formatUzs(changeDue),
                        style: AppTypography.tabular(
                          TextStyle(
                            color: changeDue < Decimal.zero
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
                    child: MoneyField(
                      controller: _mixedCardController,
                      style: AppTypography.tabular(
                        const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onChanged: (val) => _onMixedCardChanged(val, total),
                      labelText: 'Karta (so\'m)',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: MoneyField(
                      controller: _mixedCashController,
                      style: AppTypography.tabular(
                        const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onChanged: (val) => _onMixedCashChanged(val, total),
                      labelText: 'Naqd (so\'m)',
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
              if (_paymentType == PaymentType.debt) ...[
                Row(
                  children: [
                    const Text(
                      'Nasiya daftari mijozlari',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.inkSecondary,
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                      ),
                      onPressed: _createDebtCustomerInline,
                      icon: const Icon(Icons.person_add_outlined, size: 15),
                      label: const Text(
                        'Yangi mijoz',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
                if (_debtCustomers.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _debtCustomers
                        .take(8)
                        .map(
                          (c) => ChoiceChip(
                            label: Text(
                              c.currentBalance > Decimal.zero
                                  ? '${c.fullName} (${DecimalUtils.formatUzs(c.currentBalance, withSuffix: false)})'
                                  : c.fullName,
                            ),
                            selected: _selectedDebtCustomer?.id == c.id,
                            onSelected: (sel) {
                              setState(() {
                                _selectedDebtCustomer = sel ? c : null;
                                if (sel) {
                                  _noteController.text = c.fullName;
                                  _noteError = null;
                                }
                              });
                              scheduleDraftSave();
                            },
                          ),
                        )
                        .toList(growable: false),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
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
                  scheduleDraftSave();
                },
                decoration: InputDecoration(
                  labelText: _paymentType == PaymentType.mixed
                      ? 'Izoh (ixtiyoriy)'
                      : AppStringsUz.customerNoteLabel,
                  hintText: AppStringsUz.customerNoteHint,
                  errorText: _noteError,
                ),
              ),
              if (_paymentType == PaymentType.debt &&
                  _debtCustomers.isEmpty &&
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
                            scheduleDraftSave();
                          },
                        ),
                      )
                      .toList(growable: false),
                ),
              ],
            ],
            const SizedBox(height: AppSpacing.xl),
            TactilePress(
              enabled:
                  !posState.isCheckingOut &&
                  !cashInsufficient &&
                  discErr == null,
              child: FilledButton(
                onPressed:
                    posState.isCheckingOut ||
                        cashInsufficient ||
                        discErr != null
                    ? null
                    : _submit,
                child: const Text(AppStringsUz.finishSaleButton),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickDebtCustomerDialog extends ConsumerStatefulWidget {
  const _QuickDebtCustomerDialog();

  @override
  ConsumerState<_QuickDebtCustomerDialog> createState() =>
      _QuickDebtCustomerDialogState();
}

class _QuickDebtCustomerDialogState
    extends ConsumerState<_QuickDebtCustomerDialog> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Mijoz ismini kiriting');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final created = await ref
          .read(financeApiProvider)
          .createDebtCustomer(fullName: name, phone: _phoneCtrl.text);
      if (mounted) Navigator.of(context).pop(created);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Yangi nasiya mijozi'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameCtrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Ism-familiya *'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Telefon (ixtiyoriy)'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: AppColors.crimson)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(AppStringsUz.cancel),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text(AppStringsUz.save),
        ),
      ],
    );
  }
}
