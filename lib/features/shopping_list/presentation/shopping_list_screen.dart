import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_input_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/remote/reports_api.dart';
import '../../inventory/domain/receipt_models.dart';
import '../../inventory/presentation/inventory_controller.dart';
import '../../inventory/presentation/receipt_line_sheet.dart';
import 'shopping_list_controller.dart';

enum _ShoppingFilter { all, urgent, remaining, picked }

class ShoppingListScreen extends ConsumerStatefulWidget {
  const ShoppingListScreen({super.key});

  @override
  ConsumerState<ShoppingListScreen> createState() => _ShoppingListScreenState();
}

class _ShoppingListScreenState extends ConsumerState<ShoppingListScreen> {
  final _searchController = TextEditingController();
  final _budgetController = TextEditingController();
  String _query = '';
  _ShoppingFilter _filter = _ShoppingFilter.all;
  String? _selectedCategory;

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
    _budgetController.dispose();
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
      sellingPrice: item.sellingPrice > Decimal.zero ? item.sellingPrice : null,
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

  String _itemRecommendationText(ShoppingListItemDto item) {
    if (item.recommendedPackages != null && item.packageQty > Decimal.one) {
      return '${item.recommendedPackages} ${item.packageName ?? 'qadoq'} '
          '(${DecimalUtils.formatQty(item.recommendedQty, unitType: item.unitType)})';
    }
    return DecimalUtils.formatQty(
      item.recommendedQty,
      unitType: item.unitType,
    );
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

    final urgent = targets
        .where((i) => i.urgency == 'critical' || i.urgency == 'high')
        .toList(growable: false);
    final normal = targets
        .where((i) => i.urgency != 'critical' && i.urgency != 'high')
        .toList(growable: false);

    final buf =
        StringBuffer()
          ..writeln('Bozorlik ro\'yxati (${resp.coverageDays} kunlik):');

    if (urgent.isNotEmpty) {
      buf.writeln('');
      buf.writeln('SHOSHILINCH:');
      for (var i = 0; i < urgent.length; i++) {
        final item = urgent[i];
        buf.writeln(
          '${i + 1}. ${item.name} — ${_itemRecommendationText(item)}',
        );
      }
    }

    if (normal.isNotEmpty) {
      buf.writeln('');
      if (urgent.isNotEmpty) buf.writeln('QOLGANLAR:');
      for (var i = 0; i < normal.length; i++) {
        final item = normal[i];
        buf.writeln(
          '${i + 1}. ${item.name} — ${_itemRecommendationText(item)}',
        );
      }
    }

    buf.writeln('');
    buf.writeln(
      'Taxminiy byudjet: ${DecimalUtils.formatUzs(resp.totalPackageBudget)}',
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

    final categories = <String>{
      for (final item in resp?.items ?? const <ShoppingListItemDto>[])
        if (item.categoryName != null && item.categoryName!.trim().isNotEmpty)
          item.categoryName!.trim(),
    }.toList(growable: false)..sort();

    final urgentItemsCount =
        resp?.items
            .where((i) => i.urgency == 'critical' || i.urgency == 'high')
            .length ??
        0;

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
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<int>(
                  segments: const [
                    ButtonSegment<int>(value: 3, label: Text('3 kun')),
                    ButtonSegment<int>(value: 7, label: Text('7 kun')),
                    ButtonSegment<int>(value: 14, label: Text('14 kun')),
                  ],
                  selected: <int>{state.coverageDays},
                  onSelectionChanged: (sel) {
                    unawaited(
                      ref
                          .read(shoppingListControllerProvider.notifier)
                          .load(coverageDays: sel.first),
                    );
                  },
                ),
              ),
              if (resp != null && resp.items.isNotEmpty) ...[
                const SizedBox(width: 8),
                IconButton.outlined(
                  tooltip: 'Telegram uchun nusxalash',
                  onPressed:
                      () => unawaited(
                        _copyShoppingList(resp, state.pickedItems),
                      ),
                  icon: const Icon(Icons.copy_rounded, size: 19),
                ),
              ],
            ],
          ),
        ),
        if (resp != null && resp.items.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.inkPrimary,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Qadoqlab olish byudjeti',
                              style: TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 11.5,
                              ),
                            ),
                            Text(
                              DecimalUtils.formatUzs(resp.totalPackageBudget),
                              style: AppTypography.tabular(
                                const TextStyle(
                                  color: Colors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (resp.totalExpectedProfit > Decimal.zero)
                        StatusPill(
                          label:
                              '+${DecimalUtils.formatUzs(resp.totalExpectedProfit)} foyda',
                          tone: StatusTone.success,
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(
                        '${state.pickedCount} / ${resp.items.length} ta olindi',
                        style: AppTypography.tabular(
                          const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFCBD5E1),
                          ),
                        ),
                      ),
                      if (urgentItemsCount > 0) ...[
                        const SizedBox(width: 10),
                        Text(
                          '• $urgentItemsCount shoshilinch (${DecimalUtils.formatUzs(resp.urgentEstimatedBudget)})',
                          style: AppTypography.tabular(
                            const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFFCA5A5),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    child: LinearProgressIndicator(
                      value: state.pickedCount / resp.items.length,
                      minHeight: 5,
                      backgroundColor: const Color(0xFF334155),
                      color: AppColors.emerald,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _budgetController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: false,
                          ),
                          inputFormatters: [
                            DecimalTextInputFormatter(decimalRange: 0),
                          ],
                          decoration: const InputDecoration(
                            labelText: "Cho'ntak byudjeti (so'm)",
                            hintText: 'Masalan: 2000000',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () {
                          final parsed = DecimalUtils.tryParse(
                            _budgetController.text,
                          );
                          if (parsed != null && parsed > Decimal.zero) {
                            unawaited(
                              ref
                                  .read(shoppingListControllerProvider.notifier)
                                  .load(
                                    coverageDays: state.coverageDays,
                                    maxBudget: parsed,
                                  ),
                            );
                          }
                        },
                        child: const Text("Qo'llash"),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final mln in [1, 2, 3, 5])
                        ActionChip(
                          label: Text('$mln mln'),
                          onPressed: () {
                            final amount = Decimal.fromInt(mln * 1000000);
                            _budgetController.text = amount.toString();
                            unawaited(
                              ref
                                  .read(shoppingListControllerProvider.notifier)
                                  .load(
                                    coverageDays: state.coverageDays,
                                    maxBudget: amount,
                                  ),
                            );
                          },
                        ),
                      if (state.maxBudget != null)
                        ActionChip(
                          label: const Text('Tozalash'),
                          onPressed: () {
                            _budgetController.clear();
                            unawaited(
                              ref
                                  .read(shoppingListControllerProvider.notifier)
                                  .load(
                                    coverageDays: state.coverageDays,
                                    clearMaxBudget: true,
                                  ),
                            );
                          },
                        ),
                      if (state.maxBudget != null)
                        StatusPill(
                          label:
                              "Byudjetga sig'di: ${resp.items.where((e) => e.withinBudget).length} / ${resp.items.length} ta tovar",
                          tone: StatusTone.brand,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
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
                      if (urgentItemsCount > 0) ...[
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Text('Shoshilinch ($urgentItemsCount)'),
                          selected: _filter == _ShoppingFilter.urgent,
                          onSelected:
                              (_) => setState(
                                () => _filter = _ShoppingFilter.urgent,
                              ),
                        ),
                      ],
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
                      if (categories.length > 1)
                        ...categories.map(
                          (cat) => Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: FilterChip(
                              label: Text(cat),
                              selected: _selectedCategory == cat,
                              onSelected:
                                  (sel) => setState(
                                    () => _selectedCategory = sel ? cat : null,
                                  ),
                            ),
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
                () => ref
                    .read(shoppingListControllerProvider.notifier)
                    .load(coverageDays: state.coverageDays),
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
                              () => ref
                                  .read(shoppingListControllerProvider.notifier)
                                  .load(coverageDays: state.coverageDays),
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
                          if (_filter == _ShoppingFilter.urgent &&
                              item.urgency != 'critical' &&
                              item.urgency != 'high') {
                            return false;
                          }
                          if (_filter == _ShoppingFilter.remaining && isPicked) {
                            return false;
                          }
                          if (_filter == _ShoppingFilter.picked && !isPicked) {
                            return false;
                          }
                          if (_selectedCategory != null &&
                              item.categoryName != _selectedCategory) {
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
                                    _selectedCategory = null;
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
                            final recText = _itemRecommendationText(item);
                            final isCritical = item.urgency == 'critical';
                            final isHigh = item.urgency == 'high';
                            final displayCost =
                                isPicked
                                    ? picked.lineCost
                                    : (item.packageEstimatedCost ??
                                        item.estimatedCost);
                            final outOfBudget =
                                state.maxBudget != null && !item.withinBudget;

                            return Opacity(
                              opacity: outOfBudget ? 0.48 : 1.0,
                              child: AppSurfaceCard(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 10,
                              ),
                              borderColor:
                                  isPicked
                                      ? AppColors.emeraldBorder
                                      : (isCritical
                                          ? AppColors.crimsonBorder
                                          : AppColors.border),
                              onTap: () => _pickItem(item),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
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
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                item.name,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  color: AppColors.inkPrimary,
                                                ),
                                              ),
                                            ),
                                            if (item.abcClass == 'A' ||
                                                item.abcClass == 'B') ...[
                                              const SizedBox(width: 6),
                                              StatusPill(
                                                label: item.abcClass,
                                                tone:
                                                    item.abcClass == 'A'
                                                        ? StatusTone.brand
                                                        : StatusTone.neutral,
                                              ),
                                            ],
                                            if (outOfBudget) ...[
                                              const SizedBox(width: 6),
                                              const StatusPill(
                                                label: 'Byudjetdan tashqari',
                                                tone: StatusTone.warning,
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        if (!isPicked &&
                                            (isCritical ||
                                                isHigh ||
                                                item.reason.isNotEmpty))
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 4,
                                            ),
                                            child: Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                if (isCritical)
                                                  const StatusPill(
                                                    label: 'Shoshilinch',
                                                    tone: StatusTone.danger,
                                                  )
                                                else if (isHigh)
                                                  const StatusPill(
                                                    label: 'Yaqin',
                                                    tone: StatusTone.warning,
                                                  ),
                                                if (item.reason.isNotEmpty)
                                                  Text(
                                                    item.reason,
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color:
                                                          isCritical
                                                              ? AppColors
                                                                  .crimsonInk
                                                              : AppColors
                                                                  .inkSecondary,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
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
                                        if (!isPicked &&
                                            item.expectedProfit >
                                                Decimal.zero) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            [
                                              if (item.categoryName != null)
                                                item.categoryName!,
                                              'Kutilayotgan foyda: +${DecimalUtils.formatUzs(item.expectedProfit)}',
                                            ].join(' • '),
                                            style: AppTypography.tabular(
                                              const TextStyle(
                                                fontSize: 11.5,
                                                color: AppColors.emeraldInk,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      DecimalUtils.formatUzs(displayCost),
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
                                  ),
                                ],
                              ),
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
