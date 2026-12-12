import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/remote/reports_api.dart';
import '../../inventory/domain/receipt_models.dart';
import '../../inventory/presentation/inventory_controller.dart';
import '../../inventory/presentation/receipt_line_sheet.dart';
import 'shopping_list_controller.dart';

enum _ShoppingFilter { all, remaining, picked }

class ShoppingListScreen extends ConsumerStatefulWidget {
  const ShoppingListScreen({super.key});

  @override
  ConsumerState<ShoppingListScreen> createState() => _ShoppingListScreenState();
}

class _ShoppingListScreenState extends ConsumerState<ShoppingListScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  _ShoppingFilter _filter = _ShoppingFilter.all;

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

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _pickItem(ShoppingListItemDto item) async {
    final hasPkg =
        item.packageQty > Decimal.one && item.recommendedPackages != null;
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
      currentStock: item.currentStock,
    );
    if (draft != null && mounted) {
      ref.read(shoppingListControllerProvider.notifier).markItemPicked(draft);
    }
  }

  Future<void> _copyShoppingList(
    ShoppingListResponseDto resp,
    Map<String, ReceiptLineDraft> pickedItems,
  ) async {
    final remaining = resp.items
        .where((i) => !pickedItems.containsKey(i.productId))
        .toList(growable: false);
    final targets = remaining.isNotEmpty ? remaining : resp.items;
    if (targets.isEmpty) return;

    final buf = StringBuffer()..writeln('Bozorlik ro\'yxati:');
    for (var i = 0; i < targets.length; i++) {
      final item = targets[i];
      final recText =
          item.recommendedPackages != null && item.packageQty > Decimal.one
              ? '${item.recommendedPackages} ${item.packageName ?? 'qadoq'} (${DecimalUtils.formatQty(item.recommendedQty, unitType: item.unitType)})'
              : DecimalUtils.formatQty(
                item.recommendedQty,
                unitType: item.unitType,
              );
      buf.writeln('${i + 1}. ${item.name} — $recText');
    }
    buf.writeln(
      'Taxminiy summa: ${DecimalUtils.formatUzs(resp.totalEstimatedBudget)}',
    );

    await Clipboard.setData(ClipboardData(text: buf.toString().trimRight()));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bozorlik ro\'yxati nusxalandi')),
      );
    }
  }

  Future<void> _convertToReceipt() async {
    final supplierNote = await showDialog<String>(
      context: context,
      builder: (_) => const _SupplierNoteDialog(),
    );

    if (supplierNote == null || !mounted) return;

    try {
      final result = await ref
          .read(shoppingListControllerProvider.notifier)
          .convertPickedToReceipt(supplierNote: supplierNote);

      if (mounted) {
        final msg =
            result.status == ReceiptSubmitStatus.synced
                ? 'Kirim saqlandi va ombor qoldiqlari yangilandi!'
                : AppStringsUz.receiptSavedSuccess;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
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
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: AppAlertBanner(
              message: AppStringsUz.bozorlikCachedBanner,
              tone: AppAlertTone.warning,
              icon: Icons.offline_pin_outlined,
            ),
          ),
        if (resp != null && resp.items.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(
              children: [
                Text(
                  '${state.pickedCount} / ${resp.items.length} ta olindi',
                  style: AppTypography.tabular(
                    const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.inkSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    child: LinearProgressIndicator(
                      value: state.pickedCount / resp.items.length,
                      minHeight: 6,
                      backgroundColor: AppColors.border,
                      color: AppColors.emerald,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Telegram uchun nusxalash',
                  visualDensity: VisualDensity.compact,
                  onPressed:
                      () => unawaited(
                        _copyShoppingList(resp, state.pickedItems),
                      ),
                  icon: const Icon(Icons.copy_rounded, size: 19),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  onChanged: (val) => setState(() => _query = val),
                  decoration: InputDecoration(
                    hintText: 'Bozorlikdan qidirish...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon:
                        _query.isEmpty
                            ? null
                            : IconButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                              icon: const Icon(Icons.clear_rounded),
                            ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      ChoiceChip(
                        label: Text('Barchasi (${resp.items.length})'),
                        selected: _filter == _ShoppingFilter.all,
                        onSelected:
                            (_) =>
                                setState(() => _filter = _ShoppingFilter.all),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: Text(
                          'Qolgan (${resp.items.length - state.pickedCount})',
                        ),
                        selected: _filter == _ShoppingFilter.remaining,
                        onSelected:
                            (_) => setState(
                              () => _filter = _ShoppingFilter.remaining,
                            ),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: Text('Olindi (${state.pickedCount})'),
                        selected: _filter == _ShoppingFilter.picked,
                        onSelected:
                            (_) => setState(
                              () => _filter = _ShoppingFilter.picked,
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        Expanded(
          child: RefreshIndicator(
            onRefresh:
                () => ref.read(shoppingListControllerProvider.notifier).load(),
            child:
                state.isLoading && resp == null
                    ? ListView(
                      padding: const EdgeInsets.all(12),
                      children: const [
                        AppSkeletonBox(height: 74, radius: AppRadius.lg),
                        SizedBox(height: 8),
                        AppSkeletonBox(height: 74, radius: AppRadius.lg),
                        SizedBox(height: 8),
                        AppSkeletonBox(height: 74, radius: AppRadius.lg),
                      ],
                    )
                    : resp == null
                    ? ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        AppErrorState(
                          message:
                              state.errorMessage ?? AppStringsUz.bozorlikEmpty,
                          onRetry:
                              () =>
                                  ref
                                      .read(
                                        shoppingListControllerProvider.notifier,
                                      )
                                      .load(),
                        ),
                      ],
                    )
                    : resp.items.isEmpty
                    ? ListView(
                      padding: const EdgeInsets.all(24),
                      children: const [
                        AppEmptyState(
                          icon: Icons.check_circle_outline_rounded,
                          title: AppStringsUz.bozorlikEmpty,
                          subtitle: 'Barcha tovarlar zaxirasi yetarli',
                        ),
                      ],
                    )
                    : Builder(
                      builder: (context) {
                        final q = _query.trim().toLowerCase();
                        final visible = resp.items.where((item) {
                          final isPicked =
                              state.pickedItems.containsKey(item.productId);
                          if (_filter == _ShoppingFilter.remaining && isPicked) {
                            return false;
                          }
                          if (_filter == _ShoppingFilter.picked && !isPicked) {
                            return false;
                          }
                          if (q.isNotEmpty &&
                              !item.name.toLowerCase().contains(q)) {
                            return false;
                          }
                          return true;
                        }).toList(growable: false);

                        if (_filter == _ShoppingFilter.all) {
                          visible.sort((a, b) {
                            final aPicked =
                                state.pickedItems.containsKey(a.productId);
                            final bPicked =
                                state.pickedItems.containsKey(b.productId);
                            if (aPicked == bPicked) return 0;
                            return aPicked ? 1 : -1;
                          });
                        }

                        if (visible.isEmpty) {
                          return ListView(
                            padding: const EdgeInsets.all(24),
                            children: [
                              AppEmptyState(
                                icon: Icons.filter_list_off_rounded,
                                title: 'Mos tovarlar topilmadi',
                                subtitle:
                                    'Filtrni yoki qidiruvni tozalab ko\'ring',
                                actionLabel: 'Filtrlarni tozalash',
                                onAction: () {
                                  _searchController.clear();
                                  setState(() {
                                    _query = '';
                                    _filter = _ShoppingFilter.all;
                                  });
                                },
                              ),
                            ],
                          );
                        }

                        return ListView.separated(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          itemCount: visible.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final item = visible[index];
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

                        return AppSurfaceCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                          borderColor:
                              isPicked
                                  ? AppColors.emeraldBorder
                                  : AppColors.border,
                          onTap: () => _pickItem(item),
                          child: Row(
                            children: [
                              Checkbox(
                                activeColor: AppColors.emerald,
                                value: isPicked,
                                onChanged: (checked) {
                                  if (checked == true) {
                                    unawaited(_pickItem(item));
                                  } else {
                                    ref
                                        .read(
                                          shoppingListControllerProvider
                                              .notifier,
                                        )
                                        .unmarkItem(item.productId);
                                  }
                                },
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.inkPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      isPicked
                                          ? 'Olindi: +${DecimalUtils.formatQty(picked.resolvedBaseQty, unitType: item.unitType)}'
                                          : 'Qoldiq: ${DecimalUtils.formatQty(item.currentStock, unitType: item.unitType)} • Tavsiya: $recText',
                                      style: AppTypography.tabular(
                                        TextStyle(
                                          fontSize: 12.5,
                                          color:
                                              isPicked
                                                  ? AppColors.emeraldInk
                                                  : AppColors.inkSecondary,
                                          fontWeight:
                                              isPicked
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                DecimalUtils.formatUzs(
                                  isPicked
                                      ? picked.lineCost
                                      : item.estimatedCost,
                                ),
                                style: AppTypography.tabular(
                                  TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color:
                                        isPicked
                                            ? AppColors.emeraldInk
                                            : AppColors.inkPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                      },
                    ),
          ),
        ),
        if (resp != null)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(top: BorderSide(color: AppColors.border)),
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
                      style: const TextStyle(color: AppColors.inkSecondary),
                    ),
                    Text(
                      DecimalUtils.formatUzs(
                        state.pickedCount > 0
                            ? state.pickedTotalCost
                            : resp.totalEstimatedBudget,
                      ),
                      style: AppTypography.tabular(
                        Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColors.inkPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TactilePress(
                  enabled: state.pickedCount > 0,
                  child: FilledButton.icon(
                    onPressed:
                        state.pickedCount == 0 ? null : _convertToReceipt,
                    icon: const Icon(Icons.inventory_rounded),
                    label: Text(
                      AppStringsUz.convertToReceiptButton(state.pickedCount),
                    ),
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
