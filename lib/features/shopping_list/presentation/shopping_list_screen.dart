import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../data/remote/reports_api.dart';
import '../../inventory/domain/receipt_models.dart';
import '../../inventory/presentation/receipt_line_sheet.dart';
import 'shopping_list_controller.dart';

class ShoppingListScreen extends ConsumerStatefulWidget {
  const ShoppingListScreen({super.key});

  @override
  ConsumerState<ShoppingListScreen> createState() => _ShoppingListScreenState();
}

class _ShoppingListScreenState extends ConsumerState<ShoppingListScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = ref.read(shoppingListControllerProvider);
      if (state.response == null && !state.isLoading) {
        unawaited(ref.read(shoppingListControllerProvider.notifier).load());
      }
    });
  }

  Future<void> _pickItem(ShoppingListItemDto item) async {
    final hasPkg = item.packageQty > Decimal.one && item.recommendedPackages != null;
    final draft = await showReceiptLineSheet(
      context,
      productId: item.productId,
      productName: item.name,
      unitType: item.unitType,
      packageName: item.packageName,
      packageQty: item.packageQty,
      defaultUnitCost: item.costPrice,
      initialMode: hasPkg ? ReceiptInputMode.package : ReceiptInputMode.unit,
      initialQty:
          hasPkg
              ? Decimal.fromInt(item.recommendedPackages!)
              : item.recommendedQty,
    );
    if (draft != null && mounted) {
      ref.read(shoppingListControllerProvider.notifier).markItemPicked(draft);
    }
  }

  Future<void> _convertToReceipt() async {
    final supplierNote = await showDialog<String>(
      context: context,
      builder: (_) => const _SupplierNoteDialog(),
    );

    if (supplierNote == null || !mounted) return;

    try {
      await ref
          .read(shoppingListControllerProvider.notifier)
          .convertPickedToReceipt(supplierNote: supplierNote);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStringsUz.receiptSavedSuccess)),
        );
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
    final state = ref.watch(shoppingListControllerProvider);
    final resp = state.response;

    return Column(
      children: [
        if (state.fromCache)
          Container(
            width: double.infinity,
            color: Colors.amber.shade50,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Icon(Icons.offline_pin_outlined,
                    size: 16, color: Colors.amber.shade900),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    AppStringsUz.bozorlikCachedBanner,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh:
                () => ref.read(shoppingListControllerProvider.notifier).load(),
            child:
                state.isLoading && resp == null
                    ? const Center(child: CircularProgressIndicator())
                    : resp == null
                    ? ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        Center(
                          child: Column(
                            children: [
                              Text(
                                state.errorMessage ?? AppStringsUz.bozorlikEmpty,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              FilledButton(
                                onPressed:
                                    () =>
                                        ref
                                            .read(
                                              shoppingListControllerProvider
                                                  .notifier,
                                            )
                                            .load(),
                                child: const Text(AppStringsUz.retryEvent),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                    : resp.items.isEmpty
                    ? ListView(
                      padding: const EdgeInsets.all(32),
                      children: [
                        Icon(
                          Icons.check_circle_outline_rounded,
                          size: 56,
                          color: Colors.green.shade600,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          AppStringsUz.bozorlikEmpty,
                          style: Theme.of(context).textTheme.titleMedium,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    )
                    : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: resp.items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = resp.items[index];
                        final picked = state.pickedItems[item.productId];
                        final isPicked = picked != null;

                        final recText =
                            item.recommendedPackages != null &&
                                    item.packageQty > Decimal.one
                                ? '${item.recommendedPackages} ${item.packageName ?? 'qadoq'} '
                                    '(${DecimalUtils.formatQty(item.recommendedQty, unitType: item.unitType)})'
                                : DecimalUtils.formatQty(
                                  item.recommendedQty,
                                  unitType: item.unitType,
                                );

                        return Card(
                          color: isPicked ? Colors.teal.shade50 : null,
                          child: ListTile(
                            onTap: () => _pickItem(item),
                            leading: Checkbox(
                              value: isPicked,
                              onChanged: (checked) {
                                if (checked == true) {
                                  unawaited(_pickItem(item));
                                } else {
                                  ref
                                      .read(
                                        shoppingListControllerProvider.notifier,
                                      )
                                      .unmarkItem(item.productId);
                                }
                              },
                            ),
                            title: Text(
                              item.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              isPicked
                                  ? 'Olindi: +${DecimalUtils.formatQty(picked.resolvedBaseQty, unitType: item.unitType)} • '
                                      '${DecimalUtils.formatUzs(picked.lineCost)}'
                                  : 'Qoldiq: ${DecimalUtils.formatQty(item.currentStock, unitType: item.unitType)} • '
                                      'Tavsiya: $recText',
                            ),
                            trailing: Text(
                              DecimalUtils.formatUzs(
                                isPicked ? picked.lineCost : item.estimatedCost,
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
          ),
        ),
        if (resp != null)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Colors.grey.shade200)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      state.pickedCount > 0
                          ? AppStringsUz.pickedTotalLabel
                          : AppStringsUz.estimatedBudgetLabel,
                    ),
                    Text(
                      DecimalUtils.formatUzs(
                        state.pickedCount > 0
                            ? state.pickedTotalCost
                            : resp.totalEstimatedBudget,
                      ),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: state.pickedCount == 0 ? null : _convertToReceipt,
                  icon: const Icon(Icons.inventory_rounded),
                  label: Text(
                    AppStringsUz.convertToReceiptButton(state.pickedCount),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SupplierNoteDialog extends StatefulWidget {
  const _SupplierNoteDialog();

  @override
  State<_SupplierNoteDialog> createState() => _SupplierNoteDialogState();
}

class _SupplierNoteDialogState extends State<_SupplierNoteDialog> {
  final _noteController = TextEditingController();

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(AppStringsUz.receiptTitle),
      content: TextField(
        controller: _noteController,
        decoration: const InputDecoration(
          labelText: AppStringsUz.supplierNoteHint,
          hintText: 'Masalan: Qo\'yliq bozor',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(AppStringsUz.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_noteController.text),
          child: const Text(AppStringsUz.save),
        ),
      ],
    );
  }
}
