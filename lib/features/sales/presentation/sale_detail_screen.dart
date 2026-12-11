import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_input_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/local/app_database.dart';
import '../../pos/domain/pos_models.dart';
import 'sales_controller.dart';

class SaleDetailScreen extends ConsumerWidget {
  const SaleDetailScreen({required this.saleId, super.key});

  final String saleId;

  String _paymentLabel(String raw) {
    for (final p in PaymentType.values) {
      if (p.value == raw) return p.labelUz;
    }
    return raw;
  }

  Future<void> _openReturnSheet(
    BuildContext context,
    WidgetRef ref,
    List<LocalSaleItem> items,
  ) async {
    final returnable = items
        .where((i) => i.quantity - i.returnedQuantity > Decimal.zero)
        .toList(growable: false);
    if (returnable.isEmpty) return;

    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ReturnSheet(saleId: saleId, items: returnable),
    );

    if (result == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStringsUz.returnSuccess)),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saleAsync = ref.watch(saleDetailProvider(saleId));
    final itemsAsync = ref.watch(saleItemsProvider(saleId));

    return saleAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(child: Text('Xatolik: $err')),
      data: (sale) {
        if (sale == null) {
          return AppEmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'Chek topilmadi',
            actionLabel: 'Orqaga',
            onAction: () => context.go('/sales'),
          );
        }

        return itemsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => Center(child: Text('Xatolik: $err')),
          data: (items) {
            final hasReturnable = items.any(
              (i) => i.quantity - i.returnedQuantity > Decimal.zero,
            );

            return Column(
              children: [
                AppSubPageHeader(
                  title: DecimalUtils.formatUzs(sale.totalAmount),
                  subtitle:
                      '${DateFormat('dd.MM.yyyy HH:mm').format(sale.soldAt.toLocal())}'
                      '${sale.note != null ? ' • ${sale.note}' : ''}',
                  onBack: () => context.go('/sales'),
                  trailing: StatusPill(label: _paymentLabel(sale.paymentType)),
                ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return AppSurfaceCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.productNameSnapshot,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.inkPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${DecimalUtils.formatQty(item.quantity, unitType: item.unitTypeSnapshot)} × '
                                    '${DecimalUtils.formatUzs(item.unitPrice)}',
                                    style: AppTypography.tabular(
                                      const TextStyle(
                                        fontSize: 12.5,
                                        color: AppColors.inkSecondary,
                                      ),
                                    ),
                                  ),
                                  if (item.returnedQuantity > Decimal.zero) ...[
                                    const SizedBox(height: 4),
                                    StatusPill(
                                      label:
                                          'Qaytarilgan: ${DecimalUtils.formatQty(item.returnedQuantity, unitType: item.unitTypeSnapshot)}',
                                      tone: StatusTone.danger,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            Text(
                              DecimalUtils.formatUzs(item.lineTotal),
                              style: AppTypography.tabular(
                                const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.inkPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: const BoxDecoration(
                    color: AppColors.surface,
                    border: Border(top: BorderSide(color: AppColors.border)),
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed:
                          hasReturnable
                              ? () => _openReturnSheet(context, ref, items)
                              : null,
                      icon: const Icon(Icons.assignment_return_outlined),
                      label: const Text(AppStringsUz.returnAction),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _ReturnSheet extends ConsumerStatefulWidget {
  const _ReturnSheet({required this.saleId, required this.items});

  final String saleId;
  final List<LocalSaleItem> items;

  @override
  ConsumerState<_ReturnSheet> createState() => _ReturnSheetState();
}

class _ReturnSheetState extends ConsumerState<_ReturnSheet> {
  late final Map<String, TextEditingController> _qtyControllers;
  final _noteController = TextEditingController();
  String? _errorText;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _qtyControllers = {
      for (final item in widget.items) item.id: TextEditingController(),
    };
  }

  @override
  void dispose() {
    for (final ctrl in _qtyControllers.values) {
      ctrl.dispose();
    }
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final lines = <ReturnLineInput>[];
    for (final item in widget.items) {
      final raw = _qtyControllers[item.id]!.text.trim();
      if (raw.isEmpty) continue;
      final parsed = DecimalUtils.tryParse(raw);
      if (parsed == null || parsed <= Decimal.zero) {
        setState(() => _errorText = AppStringsUz.writeOffInvalidQty);
        return;
      }
      lines.add(
        ReturnLineInput(
          saleItemId: item.id,
          productId: item.productId,
          quantity: parsed,
        ),
      );
    }

    if (lines.isEmpty) {
      setState(() => _errorText = AppStringsUz.returnSelectAtLeastOne);
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    try {
      await ref
          .read(salesControllerProvider)
          .submitReturn(
            saleId: widget.saleId,
            lines: lines,
            note: _noteController.text,
          );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } on SalesOperationException catch (e) {
      if (mounted) {
        setState(() {
          _errorText = e.message;
          _submitting = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorText = AppStringsUz.unknownError;
          _submitting = false;
        });
      }
    }
  }

  void _fillAllMax() {
    for (final item in widget.items) {
      final remaining = item.quantity - item.returnedQuantity;
      _qtyControllers[item.id]!.text = DecimalUtils.formatQty(remaining);
    }
    setState(() => _errorText = null);
  }

  Decimal _computeRefundTotal() {
    var total = Decimal.zero;
    for (final item in widget.items) {
      final raw = _qtyControllers[item.id]!.text.trim();
      if (raw.isEmpty) continue;
      final parsed = DecimalUtils.tryParse(raw);
      if (parsed == null || parsed <= Decimal.zero) continue;
      total += DecimalUtils.roundMoney(parsed * item.unitPrice);
    }
    return DecimalUtils.roundMoney(total);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final refundTotal = _computeRefundTotal();

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    AppStringsUz.returnAction,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _fillAllMax,
                  child: const Text('Hammasini to\'ldirish'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            ...widget.items.map((item) {
              final remaining = item.quantity - item.returnedQuantity;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.productNameSnapshot,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            'Maks: ${DecimalUtils.formatQty(remaining, unitType: item.unitTypeSnapshot)}',
                            style: AppTypography.tabular(
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: AppColors.inkMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _qtyControllers[item.id],
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          DecimalTextInputFormatter(decimalRange: 3),
                        ],
                        onChanged: (_) => setState(() => _errorText = null),
                        decoration: const InputDecoration(hintText: '0'),
                      ),
                    ),
                  ],
                ),
              );
            }),
            TextField(
              controller: _noteController,
              decoration: const InputDecoration(
                labelText: AppStringsUz.returnNoteHint,
              ),
            ),
            if (refundTotal > Decimal.zero) ...[
              const SizedBox(height: AppSpacing.md),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.crimsonBg,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: AppColors.crimsonBorder),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Qaytariladigan summa',
                      style: TextStyle(
                        color: AppColors.crimsonInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      DecimalUtils.formatUzs(refundTotal),
                      style: AppTypography.tabular(
                        const TextStyle(
                          color: AppColors.crimsonInk,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_errorText != null) ...[
              const SizedBox(height: AppSpacing.md),
              AppAlertBanner(
                message: _errorText!,
                tone: AppAlertTone.danger,
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              child: const Text(AppStringsUz.returnAction),
            ),
          ],
        ),
      ),
    );
  }
}
