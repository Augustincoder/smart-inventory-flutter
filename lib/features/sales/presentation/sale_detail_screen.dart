import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/utils/decimal_utils.dart';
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
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Chek topilmadi'),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => context.go('/sales'),
                  child: const Text('Orqaga'),
                ),
              ],
            ),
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              IconButton(
                                onPressed: () => context.go('/sales'),
                                icon: const Icon(Icons.arrow_back_rounded),
                              ),
                              Expanded(
                                child: Text(
                                  DecimalUtils.formatUzs(sale.totalAmount),
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.bold),
                                ),
                              ),
                              Chip(
                                label: Text(_paymentLabel(sale.paymentType)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Sana: ${DateFormat('dd.MM.yyyy HH:mm').format(sale.soldAt.toLocal())}'
                            '${sale.note != null ? '\nIzoh: ${sale.note}' : ''}',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return Card(
                        child: ListTile(
                          title: Text(
                            item.productNameSnapshot,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${DecimalUtils.formatQty(item.quantity, unitType: item.unitTypeSnapshot)} × '
                                '${DecimalUtils.formatUzs(item.unitPrice)}',
                              ),
                              if (item.returnedQuantity > Decimal.zero)
                                Text(
                                  'Qaytarilgan: ${DecimalUtils.formatQty(item.returnedQuantity, unitType: item.unitTypeSnapshot)}',
                                  style: TextStyle(
                                    color: Colors.red.shade700,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
                          ),
                          trailing: Text(
                            DecimalUtils.formatUzs(item.lineTotal),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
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
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              AppStringsUz.returnAction,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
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
                            style: Theme.of(context).textTheme.bodySmall,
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
            if (_errorText != null) ...[
              const SizedBox(height: 12),
              Text(
                _errorText!,
                style: const TextStyle(
                  color: Colors.red,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 16),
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
