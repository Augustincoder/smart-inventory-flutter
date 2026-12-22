import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/draft_form_mixin.dart';
import '../../../core/utils/money_input_formatter.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../core/widgets/money_field.dart';
import '../../../data/local/app_database.dart';
import '../../../data/remote/finance_api.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/checkout_validator.dart';
import '../domain/pos_models.dart';
import 'pos_controller.dart';

Future<PosCheckoutResult?> showCheckoutSheet(BuildContext context) {
  return showModalBottomSheet<PosCheckoutResult>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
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
  final _debtSearchController = TextEditingController();
  final _noteController = TextEditingController();

  late final String _draftKey;
  late final String _openedCartId;
  late final int _openedCartRevision;

  PaymentType _paymentType = PaymentType.cash;
  String? _noteError;
  String? _mixedError;
  String? _discountError;
  bool _showDiscountInput = false;
  List<String> _recentDebtNotes = const <String>[];
  List<DebtCustomerDto> _debtCustomers = const <DebtCustomerDto>[];
  bool _debtRemoteLoaded = false;
  bool _debtRemoteLoading = false;
  DebtCustomerDto? _selectedDebtCustomer;
  String? _draftDebtCustomerId;
  bool _submitting = false;

  @override
  String get draftKey => _draftKey;

  @override
  Map<String, dynamic> collectDraft() => {
    'cartId': _openedCartId,
    'cartRevision': _openedCartRevision,
    'cartSubtotal': DecimalUtils.toApiMoneyString(
      ref.read(posControllerProvider).totalAmount,
    ),
    'paymentType': _paymentType.value,
    'discount': _discountController.text,
    'cash': _cashController.text,
    'mixedCard': _mixedCardController.text,
    'mixedCash': _mixedCashController.text,
    'debtSearch': _debtSearchController.text,
    'note': _noteController.text,
    'debtCustomerId': _selectedDebtCustomer?.id ?? _draftDebtCustomerId,
    'showDiscountInput': _showDiscountInput,
  };

  @override
  void applyDraft(Map<String, dynamic> data) {
    final savedCartId = data['cartId'] as String?;
    final savedRevision = data['cartRevision'] as int?;
    if (savedCartId != _openedCartId || savedRevision != _openedCartRevision) {
      unawaited(clearDraft());
      return;
    }
    final currentSubtotal = DecimalUtils.toApiMoneyString(
      ref.read(posControllerProvider).totalAmount,
    );
    final savedSubtotal = data['cartSubtotal'] as String?;
    if (savedSubtotal != null && savedSubtotal != currentSubtotal) {
      unawaited(clearDraft());
      return;
    }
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
    _debtSearchController.text = (data['debtSearch'] as String?) ?? '';
    _noteController.text = (data['note'] as String?) ?? '';
    _draftDebtCustomerId = data['debtCustomerId'] as String?;
    _showDiscountInput = (data['showDiscountInput'] as bool?) ?? false;
    if (_paymentType == PaymentType.debt) {
      unawaited(_ensureDebtCustomersLoaded());
    }
    _tryMatchDebtCustomer();
  }

  /// Strictly matches saved `debtCustomerId` only — never auto-matches by name (`POS-04`).
  void _tryMatchDebtCustomer() {
    if (_selectedDebtCustomer != null || _debtCustomers.isEmpty) return;
    final targetId = _draftDebtCustomerId;
    if (targetId == null || targetId.isEmpty) return;
    for (final c in _debtCustomers) {
      if (c.id == targetId) {
        _selectedDebtCustomer = c;
        return;
      }
    }
  }

  String _formatPhoneSuffix(String? phone) {
    if (phone == null) return '';
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 4) return '';
    return ' ***${digits.substring(digits.length - 4)}';
  }

  String _cartCountLabel(PosState posState) {
    if (posState.totalLineCount != posState.uniqueProductCount) {
      return '${posState.uniqueProductCount} xil (${posState.totalLineCount} qator)';
    }
    return '${posState.uniqueProductCount} xil';
  }

  @override
  void initState() {
    super.initState();
    final userId = ref.read(authControllerProvider).user?.id ?? 'anon';
    final posState = ref.read(posControllerProvider);
    _openedCartId = posState.cartId;
    _openedCartRevision = posState.cartRevision;
    _draftKey = 'checkout:$userId:$_openedCartId:$_openedCartRevision';
    unawaited(restoreDraft());
    unawaited(_loadLocalDebtNotes());
  }

  Future<void> _loadLocalDebtNotes() async {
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

  /// Lazily fetches remote debt customers only when `PaymentType.debt` is selected (`POS-03`).
  Future<void> _ensureDebtCustomersLoaded() async {
    if (_debtRemoteLoaded || _debtRemoteLoading) return;
    _debtRemoteLoading = true;
    try {
      final res = await ref.read(financeApiProvider).listDebtCustomers();
      _debtRemoteLoaded = true;
      if (mounted && res.customers.isNotEmpty) {
        setState(() {
          _debtCustomers = res.customers;
          _tryMatchDebtCustomer();
        });
      }
    } catch (_) {
      // Offline or error: allow retry on next explicit selection if needed.
    } finally {
      _debtRemoteLoading = false;
    }
  }

  @override
  void dispose() {
    disposeDraft();
    _cashController.dispose();
    _discountController.dispose();
    _mixedCardController.dispose();
    _mixedCashController.dispose();
    _debtSearchController.dispose();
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
    return DiscountPolicy.validate(
      subtotal: subtotal,
      discount: discount,
      role: ref.read(authControllerProvider).user?.role,
    );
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

  void _setFormattedMoney(TextEditingController ctrl, Decimal value) {
    final formatted = MoneyInputFormatter.format(
      DecimalUtils.toInputMoneyString(value),
    );
    ctrl.value = TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }

  void _onMixedCardChanged(String raw, Decimal total) {
    final card = DecimalUtils.tryParse(raw);
    setState(() {
      _mixedError = null;
      if (card != null && card >= Decimal.zero) {
        if (total > Decimal.zero && card >= total) {
          _setFormattedMoney(_mixedCashController, Decimal.zero);
          _mixedError =
              "Aralash to'lovda har ikki qism 0 dan katta bo'lishi kerak";
        } else {
          final rem = DecimalUtils.roundMoney(total - card);
          final clamped = rem < Decimal.zero ? Decimal.zero : rem;
          _setFormattedMoney(_mixedCashController, clamped);
        }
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
        if (total > Decimal.zero && cash >= total) {
          _setFormattedMoney(_mixedCardController, Decimal.zero);
          _mixedError =
              "Aralash to'lovda har ikki qism 0 dan katta bo'lishi kerak";
        } else {
          final rem = DecimalUtils.roundMoney(total - cash);
          final clamped = rem < Decimal.zero ? Decimal.zero : rem;
          _setFormattedMoney(_mixedCardController, clamped);
        }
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
        _draftDebtCustomerId = created.id;
        _debtSearchController.text = created.fullName;
        _noteError = null;
      });
      scheduleDraftSave();
    }
  }

  Future<void> _submit() async {
    if (_submitting || ref.read(posControllerProvider).isCheckingOut) return;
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
    if (_paymentType == PaymentType.debt && _selectedDebtCustomer != null) {
      final name = _selectedDebtCustomer!.fullName;
      if (finalNote.isEmpty) {
        finalNote = name;
      } else if (!finalNote.toLowerCase().contains(name.toLowerCase())) {
        finalNote = '$name • $finalNote';
      }
    }

    List<SalePayment>? mixedPayments;
    if (_paymentType == PaymentType.mixed) {
      final cardAmt =
          DecimalUtils.tryParse(_mixedCardController.text) ?? Decimal.zero;
      final cashAmt =
          DecimalUtils.tryParse(_mixedCashController.text) ?? Decimal.zero;
      if (finalTotal <= Decimal.zero ||
          cardAmt <= Decimal.zero ||
          cashAmt <= Decimal.zero ||
          DecimalUtils.roundMoney(cardAmt + cashAmt) != finalTotal) {
        setState(
          () => _mixedError =
              'Karta va naqd summasi 0 dan katta va jami summaga teng bo\'lishi kerak',
        );
        return;
      }
      mixedPayments = <SalePayment>[
        SalePayment(method: PaymentType.card, amount: cardAmt),
        SalePayment(method: PaymentType.cash, amount: cashAmt),
      ];
      final splitNote =
          'Karta: ${DecimalUtils.formatUzs(cardAmt)}, Naqd: ${DecimalUtils.formatUzs(cashAmt)}';
      finalNote = finalNote.isEmpty ? splitNote : '$splitNote • $finalNote';
    }

    final cashReceived = _paymentType == PaymentType.cash
        ? DecimalUtils.tryParse(_cashController.text)
        : null;

    setState(() => _submitting = true);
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
            mixedPayments: mixedPayments,
            checkoutDraftKey: _draftKey,
          );
      if (mounted) {
        await clearDraft();
        if (mounted) Navigator.of(context).pop(result);
      }
    } on CheckoutValidationException catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          if (_paymentType == PaymentType.mixed) {
            _mixedError = e.message;
          } else {
            _discountError = e.message;
          }
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _submitting = false);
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
    final debtSearch = _debtSearchController.text.trim().toLowerCase();
    final filteredDebtCustomers =
        debtSearch.isEmpty ||
            (_selectedDebtCustomer != null &&
                _selectedDebtCustomer!.fullName.toLowerCase() == debtSearch)
        ? _debtCustomers.take(8).toList(growable: false)
        : _debtCustomers
              .where(
                (c) =>
                    c.fullName.toLowerCase().contains(debtSearch) ||
                    (c.phone?.toLowerCase().contains(debtSearch) ?? false),
              )
              .take(8)
              .toList(growable: false);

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
              if (draftWasRestored) ...[
                const AppAlertBanner(
                  message: AppStringsUz.draftRestored,
                  tone: AppAlertTone.info,
                  icon: Icons.restore_rounded,
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'To\'lovni qabul qilish',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusPill(
                    icon: Icons.shopping_bag_outlined,
                    label: _cartCountLabel(posState),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.inkPrimary,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          AppStringsUz.totalSumLabel,
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF94A3B8),
                            fontWeight: FontWeight.w500,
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
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        DecimalUtils.formatUzs(total),
                        style: AppTypography.tabular(
                          const TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    if (discount > Decimal.zero && discErr == null) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Asl summa: ${DecimalUtils.formatUzs(subtotal)}',
                        style: AppTypography.tabular(
                          const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF94A3B8),
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                      ),
                    ],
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
              const SizedBox(height: AppSpacing.md),
              Text(
                AppStringsUz.paymentTypeLabel,
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (var i = 0; i < PaymentType.values.length; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: _PaymentTypeTile(
                        icon: _paymentIcon(PaymentType.values[i]),
                        label: PaymentType.values[i].labelUz,
                        selected: _paymentType == PaymentType.values[i],
                        onTap: () {
                          final nextType = PaymentType.values[i];
                          setState(() {
                            _paymentType = nextType;
                            _noteError = null;
                            _mixedError = null;
                          });
                          if (nextType == PaymentType.debt) {
                            unawaited(_ensureDebtCustomersLoaded());
                          }
                          scheduleDraftSave();
                        },
                      ),
                    ),
                  ],
                ],
              ),
              if (_paymentType == PaymentType.card) ...[
                const SizedBox(height: AppSpacing.md),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.credit_card_rounded,
                        size: 18,
                        color: AppColors.brandSlate,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Karta orqali to\'liq to\'lov: ${DecimalUtils.formatUzs(total)}',
                          style: AppTypography.tabular(
                            const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.inkPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_paymentType == PaymentType.cash) ...[
                const SizedBox(height: AppSpacing.md),
                MoneyField(
                  controller: _cashController,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) {
                    if (!_submitting &&
                        !posState.isCheckingOut &&
                        !cashInsufficient) {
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
                  hintText: '50 000',
                  helperText: _cashController.text.isEmpty
                      ? "Bo'sh qoldirilsa, aniq summa qabul qilinadi"
                      : null,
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
                            _setFormattedMoney(_cashController, amount);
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
                      children: [
                        Expanded(
                          child: Text(
                            changeDue < Decimal.zero
                                ? AppStringsUz.insufficientCash
                                : AppStringsUz.changeDueLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: changeDue < Decimal.zero
                                  ? AppColors.crimsonInk
                                  : AppColors.emeraldInk,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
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
                const SizedBox(height: AppSpacing.md),
                const Text(
                  'Bittasini kiriting — qolgani avtomatik hisoblanadi',
                  style: TextStyle(fontSize: 12, color: AppColors.inkMuted),
                ),
                const SizedBox(height: 8),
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
                const SizedBox(height: AppSpacing.md),
                if (_paymentType == PaymentType.debt) ...[
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Nasiya daftari mijozlari',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.inkSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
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
                    TextField(
                      controller: _debtSearchController,
                      onChanged: (val) {
                        setState(() {
                          if (_selectedDebtCustomer != null &&
                              val.trim() != _selectedDebtCustomer!.fullName) {
                            _selectedDebtCustomer = null;
                            _draftDebtCustomerId = null;
                          }
                        });
                        scheduleDraftSave();
                      },
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        labelText: 'Mijoz qidirish',
                        suffixIcon: _debtSearchController.text.isEmpty
                            ? null
                            : IconButton(
                                onPressed: () {
                                  _debtSearchController.clear();
                                  setState(() {
                                    _selectedDebtCustomer = null;
                                    _draftDebtCustomerId = null;
                                  });
                                  scheduleDraftSave();
                                },
                                icon: const Icon(Icons.clear_rounded, size: 18),
                              ),
                      ),
                    ),
                  ],
                  if (filteredDebtCustomers.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: filteredDebtCustomers
                          .map(
                            (c) {
                              final phoneSuffix = _formatPhoneSuffix(c.phone);
                              final baseLabel = '${c.fullName}$phoneSuffix';
                              return ChoiceChip(
                                showCheckmark: false,
                                label: Text(
                                  c.currentBalance > Decimal.zero
                                      ? '$baseLabel (${DecimalUtils.formatUzs(c.currentBalance, withSuffix: false)})'
                                      : baseLabel,
                                ),
                                selected: _selectedDebtCustomer?.id == c.id,
                                onSelected: (sel) {
                                  setState(() {
                                    _selectedDebtCustomer = sel ? c : null;
                                    _draftDebtCustomerId = sel ? c.id : null;
                                    if (sel) {
                                      _debtSearchController.text = c.fullName;
                                      _noteError = null;
                                    } else {
                                      _debtSearchController.clear();
                                    }
                                  });
                                  scheduleDraftSave();
                                },
                              );
                            },
                          )
                          .toList(growable: false),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
                TextField(
                  controller: _noteController,
                  maxLength: 190,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) {
                    if (!_submitting && !posState.isCheckingOut) {
                      unawaited(_submit());
                    }
                  },
                  onChanged: (_) {
                    if (_noteError != null) {
                      setState(() => _noteError = null);
                    }
                    scheduleDraftSave();
                  },
                  decoration: InputDecoration(
                    labelText: (_paymentType == PaymentType.mixed ||
                            (_paymentType == PaymentType.debt &&
                                _selectedDebtCustomer != null))
                        ? 'Izoh (ixtiyoriy)'
                        : AppStringsUz.customerNoteLabel,
                    hintText: (_paymentType == PaymentType.debt &&
                            _selectedDebtCustomer != null)
                        ? "Masalan: Ertaga to'laydi"
                        : AppStringsUz.customerNoteHint,
                    counterText: '',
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
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Chegirma va yaxlitlash',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.inkSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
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
                        showCheckmark: false,
                        label: Text(
                          '${DecimalUtils.formatUzs(target, withSuffix: false)} (-${DecimalUtils.formatUzs(disc, withSuffix: false)})',
                          style: AppTypography.tabular(
                            const TextStyle(fontSize: 12),
                          ),
                        ),
                        selected: isSelected,
                        onSelected: (sel) {
                          setState(() {
                            if (sel) {
                              _setFormattedMoney(_discountController, disc);
                            } else {
                              _discountController.clear();
                            }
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
              const SizedBox(height: AppSpacing.xl),
              TactilePress(
                enabled:
                    !_submitting &&
                    !posState.isCheckingOut &&
                    !cashInsufficient &&
                    discErr == null,
                child: FilledButton(
                  onPressed:
                      _submitting ||
                          posState.isCheckingOut ||
                          cashInsufficient ||
                          discErr != null
                      ? null
                      : _submit,
                  child: _submitting || posState.isCheckingOut
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(AppStringsUz.finishSaleButton),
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

class _PaymentTypeTile extends StatelessWidget {
  const _PaymentTypeTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.brandSlate : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(
          color: selected ? AppColors.brandSlate : AppColors.border,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 19,
                color: selected ? Colors.white : AppColors.inkSecondary,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? Colors.white : AppColors.inkPrimary,
                ),
              ),
            ],
          ),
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
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _saving = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = AppStringsUz.unknownError;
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
