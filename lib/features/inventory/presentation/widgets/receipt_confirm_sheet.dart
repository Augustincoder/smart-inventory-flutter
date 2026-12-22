import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_strings_uz.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/decimal_utils.dart';
import '../../../../core/widgets/app_ui_components.dart';
import '../../../../core/widgets/money_field.dart';
import '../../domain/receipt_models.dart';

class ReceiptConfirmResult {
  const ReceiptConfirmResult({
    this.supplierNote,
    required this.paymentStatus,
    this.paidAmount,
  });

  final String? supplierNote;
  final String paymentStatus;
  final Decimal? paidAmount;
}

Future<ReceiptConfirmResult?> showReceiptConfirmSheet(
  BuildContext context, {
  required List<ReceiptLineDraft> lines,
  String? initialSupplierNote,
  bool isOwner = true,
  int hiddenSelectedCount = 0,
  String? duplicateWarning,
  String title = 'Kirimni tasdiqlash',
  String confirmLabel = 'Kirimni saqlash',
}) {
  return showModalBottomSheet<ReceiptConfirmResult>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _ReceiptConfirmSheet(
      lines: lines,
      initialSupplierNote: initialSupplierNote,
      isOwner: isOwner,
      hiddenSelectedCount: hiddenSelectedCount,
      duplicateWarning: duplicateWarning,
      title: title,
      confirmLabel: confirmLabel,
    ),
  );
}

class _ReceiptConfirmSheet extends StatefulWidget {
  const _ReceiptConfirmSheet({
    required this.lines,
    this.initialSupplierNote,
    required this.isOwner,
    required this.hiddenSelectedCount,
    this.duplicateWarning,
    required this.title,
    required this.confirmLabel,
  });

  final List<ReceiptLineDraft> lines;
  final String? initialSupplierNote;
  final bool isOwner;
  final int hiddenSelectedCount;
  final String? duplicateWarning;
  final String title;
  final String confirmLabel;

  @override
  State<_ReceiptConfirmSheet> createState() => _ReceiptConfirmSheetState();
}

class _ReceiptConfirmSheetState extends State<_ReceiptConfirmSheet> {
  late final TextEditingController _supplierController;
  final _paidAmountController = TextEditingController();
  String _paymentStatus = 'paid';
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _supplierController = TextEditingController(
      text: widget.initialSupplierNote ?? '',
    );
  }

  @override
  void dispose() {
    _supplierController.dispose();
    _paidAmountController.dispose();
    super.dispose();
  }

  Decimal get _totalCost {
    var sum = Decimal.zero;
    for (final line in widget.lines) {
      sum += line.lineCost;
    }
    return DecimalUtils.roundMoney(sum);
  }

  void _confirm() {
    final total = _totalCost;
    if (!widget.isOwner) {
      Navigator.of(context).pop(
        ReceiptConfirmResult(
          supplierNote: _supplierController.text.trim(),
          paymentStatus: 'unpaid',
        ),
      );
      return;
    }

    Decimal? paid;
    if (_paymentStatus == 'partial') {
      paid = DecimalUtils.tryParse(_paidAmountController.text);
      if (paid == null || paid <= Decimal.zero || paid >= total) {
        setState(
          () => _errorText =
              'Qisman to\'lov summasi 0 dan katta va jami summadan kam bo\'lishi kerak',
        );
        return;
      }
      paid = DecimalUtils.roundMoney(paid);
    }

    Navigator.of(context).pop(
      ReceiptConfirmResult(
        supplierNote: _supplierController.text.trim(),
        paymentStatus: _paymentStatus,
        paidAmount: paid,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final total = _totalCost;
    final partialPaid = _paymentStatus == 'partial'
        ? (DecimalUtils.tryParse(_paidAmountController.text) ?? Decimal.zero)
        : Decimal.zero;
    final partialValid =
        _paymentStatus != 'partial' ||
        (partialPaid > Decimal.zero && partialPaid < total);
    final remainingDebt = total > partialPaid
        ? DecimalUtils.roundMoney(total - partialPaid)
        : Decimal.zero;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 16 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  StatusPill(
                    label: '${widget.lines.length} ta tovar',
                    tone: StatusTone.neutral,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              if (widget.hiddenSelectedCount > 0) ...[
                AppAlertBanner(
                  message:
                      'Filtrda ko‘rinmayotgan ${widget.hiddenSelectedCount} ta tanlangan tovar ham ushbu kirimga qo‘shiladi.',
                  tone: AppAlertTone.warning,
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (widget.duplicateWarning != null) ...[
                AppAlertBanner(
                  message: widget.duplicateWarning!,
                  tone: AppAlertTone.warning,
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              Container(
                constraints: const BoxConstraints(maxHeight: 168),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: AppColors.border),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  itemCount: widget.lines.length,
                  separatorBuilder: (_, _) => const Divider(height: 10),
                  itemBuilder: (context, idx) {
                    final line = widget.lines[idx];
                    return Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                line.productName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '+${DecimalUtils.formatQty(line.resolvedBaseQty, unitType: line.unitType)}',
                                style: AppTypography.tabular(
                                  const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.inkSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          DecimalUtils.formatUzs(line.lineCost),
                          style: AppTypography.tabular(
                            const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.inkPrimary,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.inkPrimary,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Jami kirim summasi',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF94A3B8),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      DecimalUtils.formatUzs(total),
                      style: AppTypography.tabular(
                        const TextStyle(
                          fontSize: 17,
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _supplierController,
                decoration: const InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.local_shipping_outlined, size: 18),
                  labelText: AppStringsUz.supplierNoteHint,
                  hintText: 'Masalan: Asosiy ulgurji',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (widget.isOwner) ...[
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'paid', label: Text('To\'landi')),
                    ButtonSegment(value: 'unpaid', label: Text('Qarzga')),
                    ButtonSegment(value: 'partial', label: Text('Qisman')),
                  ],
                  selected: {_paymentStatus},
                  onSelectionChanged: (s) {
                    setState(() {
                      _paymentStatus = s.first;
                      _errorText = null;
                    });
                  },
                ),
                if (_paymentStatus == 'partial') ...[
                  const SizedBox(height: 8),
                  MoneyField(
                    controller: _paidAmountController,
                    labelText: 'To\'langan summa (so\'m)',
                    isDense: true,
                    onChanged: (_) => setState(() => _errorText = null),
                  ),
                  if (total > Decimal.zero) ...[
                    const SizedBox(height: 4),
                    Text(
                      !partialValid
                          ? "To'langan summa 0 dan katta va jami summadan kam bo'lishi kerak"
                          : 'Yetkazib beruvchiga qarz: ${DecimalUtils.formatUzs(remainingDebt)}',
                      style: AppTypography.tabular(
                        TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: !partialValid
                              ? AppColors.crimsonInk
                              : AppColors.amberInk,
                        ),
                      ),
                    ),
                  ],
                ],
              ] else
                const AppAlertBanner(
                  message:
                      'Sotuvchi kirimi "to\'lanmagan / egasi tekshirishi kutilmoqda" holatida saqlanadi.',
                  tone: AppAlertTone.info,
                  icon: Icons.info_outline_rounded,
                ),
              if (_errorText != null) ...[
                const SizedBox(height: AppSpacing.sm),
                AppAlertBanner(
                  message: _errorText!,
                  tone: AppAlertTone.danger,
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text(AppStringsUz.cancel),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: widget.isOwner && !partialValid
                          ? null
                          : _confirm,
                      child: Text(widget.confirmLabel),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
