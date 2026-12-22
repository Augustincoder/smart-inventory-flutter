import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../core/widgets/money_field.dart';
import '../../../data/remote/reports_api.dart';
import '../../inventory/domain/receipt_models.dart';
import '../../inventory/presentation/inventory_controller.dart';
import '../../inventory/presentation/receipt_line_sheet.dart';
import '../../inventory/presentation/widgets/receipt_confirm_sheet.dart';
import '../domain/shopping_list_copy_builder.dart';
import 'shopping_list_controller.dart';

enum _ShoppingFilter { all, urgent, remaining, picked }

extension on _ShoppingFilter {
  String get label => switch (this) {
    _ShoppingFilter.all => 'Barchasi',
    _ShoppingFilter.urgent => 'Shoshilinch',
    _ShoppingFilter.remaining => 'Qolgan',
    _ShoppingFilter.picked => 'Olindi',
  };
}

/// One row of the shopping list, pre-shaped for search/sort.
///
/// Lowercasing the name once per response (instead of per keystroke) keeps
/// typing inside a long list responsive.
class _ShoppingRow {
  const _ShoppingRow({required this.item, required this.searchName});

  final ShoppingListItemDto item;
  final String searchName;
}

/// Vertical budget of the screen is the real constraint here: the header is
/// intentionally kept to two compact rows so the bazaar list owns the screen.
class ShoppingListScreen extends ConsumerStatefulWidget {
  const ShoppingListScreen({super.key});

  @override
  ConsumerState<ShoppingListScreen> createState() => _ShoppingListScreenState();
}

class _ShoppingListScreenState extends ConsumerState<ShoppingListScreen> {
  final _searchController = TextEditingController();
  Timer? _searchDebounce;
  String _query = '';
  _ShoppingFilter _filter = _ShoppingFilter.all;
  String? _selectedCategory;

  // Memoized projection so a rebuild caused by a checkbox/progress update does
  // not re-filter, re-lowercase and re-sort every product again.
  ShoppingListResponseDto? _cacheResponse;
  Map<String, ReceiptLineDraft>? _cachePicked;
  _ShoppingFilter? _cacheFilter;
  String? _cacheCategory;
  String? _cacheQuery;
  List<_ShoppingRow> _cacheRows = const <_ShoppingRow>[];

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
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  /// Package base quantity is shown inside the receipt sheet; on the narrow
  /// row it only steals space from the stock figure.
  String _cardRecommendationText(ShoppingListItemDto item) {
    if (item.recommendedPackages != null && item.packageQty > Decimal.one) {
      return '${item.recommendedPackages} ${item.packageName ?? 'qadoq'}';
    }
    return DecimalUtils.formatQty(item.recommendedQty, unitType: item.unitType);
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    final normalized = value.trim().toLowerCase();
    if (normalized == _query) return;
    _searchDebounce = Timer(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      setState(() => _query = normalized);
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    if (_query.isNotEmpty) setState(() => _query = '');
  }

  Future<void> _pickItem(
    ShoppingListItemDto item, {
    ReceiptLineDraft? existing,
  }) async {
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
      initialMode:
          existing?.inputMode ??
          (hasPkg ? ReceiptInputMode.package : ReceiptInputMode.unit),
      initialQty:
          existing?.inputQty ??
          (hasPkg
              ? Decimal.fromInt(item.recommendedPackages!)
              : item.recommendedQty),
      initialCost: existing?.inputCost,
      initialPackageQtyOverride: existing?.packageQtyOverride,
      initialExpiryDate: existing?.expiryDate,
      initialNewSellingPrice: existing?.newSellingPrice,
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
    final remainingCount = resp.items
        .where((i) => !pickedItems.containsKey(i.productId))
        .length;
    final pickedCount = pickedItems.length;
    final allCount = resp.items.length;

    final scope = await showModalBottomSheet<ShoppingCopyScope>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Nusxalash varianti',
                style: Theme.of(sheetCtx).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                enabled: remainingCount > 0,
                leading: const Icon(Icons.pending_actions_outlined),
                title: const Text('Qolgan tovarlar'),
                subtitle: Text('$remainingCount ta'),
                onTap: () =>
                    Navigator.of(sheetCtx).pop(ShoppingCopyScope.remaining),
              ),
              ListTile(
                enabled: pickedCount > 0,
                leading: const Icon(Icons.check_circle_outline_rounded),
                title: const Text('Olingan tovarlar'),
                subtitle: Text('$pickedCount ta'),
                onTap: () =>
                    Navigator.of(sheetCtx).pop(ShoppingCopyScope.picked),
              ),
              ListTile(
                enabled: allCount > 0,
                leading: const Icon(Icons.list_alt_rounded),
                title: const Text('Barchasi'),
                subtitle: Text('$allCount ta'),
                onTap: () => Navigator.of(sheetCtx).pop(ShoppingCopyScope.all),
              ),
            ],
          ),
        ),
      ),
    );
    if (scope == null || !mounted) return;

    final text = ShoppingListCopyBuilder.buildText(
      response: resp,
      pickedItems: pickedItems,
      scope: scope,
    );
    if (text.isEmpty) return;

    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bozorlik ro\'yxati nusxalandi')),
      );
    }
  }

  Future<void> _convertToReceipt() async {
    final currentState = ref.read(shoppingListControllerProvider);
    if (currentState.isSubmitting || currentState.pickedItems.isEmpty) return;

    final hiddenCount =
        (currentState.pickedCount - currentState.visiblePickedCount).clamp(
          0,
          currentState.pickedCount,
        );
    final confirm = await showReceiptConfirmSheet(
      context,
      lines: currentState.pickedItems.values.toList(growable: false),
      isOwner: true,
      hiddenSelectedCount: hiddenCount,
      title: 'Bozorlikni kirimga aylantirish',
      confirmLabel: 'Kirimni saqlash',
    );
    if (confirm == null || !mounted) return;

    try {
      final result = await ref
          .read(shoppingListControllerProvider.notifier)
          .convertPickedToReceipt(
            supplierNote: confirm.supplierNote,
            paymentStatus: confirm.paymentStatus,
            paidAmount: confirm.paidAmount,
          );

      if (!mounted) return;
      if (result.status == ReceiptSubmitStatus.syncError) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.crimson,
            content: Text(
              result.errorMessage ?? 'Serverga sinxronlashda xatolik yuz berdi',
            ),
          ),
        );
        return;
      }
      final msg = result.status == ReceiptSubmitStatus.synced
          ? 'Kirim saqlandi va ombor qoldiqlari yangilandi!'
          : AppStringsUz.receiptSavedSuccess;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(msg)));
    } on InventoryOperationException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.crimson,
            content: Text(e.message),
          ),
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

  Future<void> _openBudgetSheet(ShoppingListState state) async {
    final result = await showModalBottomSheet<_BudgetSheetResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _BudgetSheet(
        currentBudget: state.maxBudget,
        estimatedTotal: state.response?.totalPackageBudget ?? Decimal.zero,
      ),
    );
    if (result == null || !mounted) return;

    unawaited(
      ref
          .read(shoppingListControllerProvider.notifier)
          .load(
            coverageDays: state.coverageDays,
            maxBudget: result.amount,
            clearMaxBudget: result.clear,
          ),
    );
  }

  Future<void> _openFilterSheet(
    ShoppingListResponseDto resp,
    ShoppingListState state,
    List<String> categories,
    int urgentCount,
  ) async {
    final result = await showModalBottomSheet<_FilterSheetResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FilterSheet(
        initialFilter: _filter,
        initialCategory: _selectedCategory,
        categories: categories,
        totalCount: resp.items.length,
        urgentCount: urgentCount,
        remainingCount: (resp.items.length - state.visiblePickedCount)
            .clamp(0, resp.items.length),
        pickedCount: state.visiblePickedCount,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _filter = result.filter;
      _selectedCategory = result.category;
    });
  }

  /// Filters and orders rows for the current response/filter/query.
  ///
  /// The comparator is total (unpicked → urgency → name) so the list never
  /// reshuffles arbitrarily between two identical builds.
  List<_ShoppingRow> _projectRows(ShoppingListState state) {
    final resp = state.response;
    if (resp == null) return const <_ShoppingRow>[];

    if (identical(_cacheResponse, resp) &&
        identical(_cachePicked, state.pickedItems) &&
        _cacheFilter == _filter &&
        _cacheCategory == _selectedCategory &&
        _cacheQuery == _query) {
      return _cacheRows;
    }

    final picked = state.pickedItems;
    final rows = <_ShoppingRow>[];
    for (final item in resp.items) {
      final isPicked = picked.containsKey(item.productId);
      if (_filter != _ShoppingFilter.all) {
        final matches = switch (_filter) {
          _ShoppingFilter.urgent =>
            item.urgency == 'critical' || item.urgency == 'high',
          _ShoppingFilter.remaining => !isPicked,
          _ShoppingFilter.picked => isPicked,
          _ShoppingFilter.all => true,
        };
        if (!matches) continue;
      }
      if (_selectedCategory != null && item.categoryName != _selectedCategory) {
        continue;
      }
      final searchName = item.name.toLowerCase();
      if (_query.isNotEmpty && !searchName.contains(_query)) continue;
      rows.add(_ShoppingRow(item: item, searchName: searchName));
    }

    int urgencyRank(String urgency) => switch (urgency) {
      'critical' => 0,
      'high' => 1,
      _ => 2,
    };

    int abcRank(String abcClass) => switch (abcClass) {
      'A' => 0,
      'B' => 1,
      _ => 2,
    };

    rows.sort((a, b) {
      final aPicked = picked.containsKey(a.item.productId);
      final bPicked = picked.containsKey(b.item.productId);
      if (aPicked != bPicked) return aPicked ? 1 : -1;
      final byUrgency = urgencyRank(
        a.item.urgency,
      ).compareTo(urgencyRank(b.item.urgency));
      if (byUrgency != 0) return byUrgency;
      final byAbc = abcRank(
        a.item.abcClass,
      ).compareTo(abcRank(b.item.abcClass));
      if (byAbc != 0) return byAbc;
      return a.searchName.compareTo(b.searchName);
    });

    _cacheResponse = resp;
    _cachePicked = state.pickedItems;
    _cacheFilter = _filter;
    _cacheCategory = _selectedCategory;
    _cacheQuery = _query;
    _cacheRows = rows;
    return rows;
  }

  List<String> _categoriesOf(ShoppingListResponseDto? resp) {
    if (resp == null) return const <String>[];
    return <String>{
      for (final item in resp.items)
        if (item.categoryName != null && item.categoryName!.trim().isNotEmpty)
          item.categoryName!.trim(),
    }.toList(growable: false)..sort();
  }

  int _urgentCountOf(ShoppingListResponseDto? resp) {
    if (resp == null) return 0;
    var count = 0;
    for (final item in resp.items) {
      if (item.urgency == 'critical' || item.urgency == 'high') count++;
    }
    return count;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(shoppingListControllerProvider);
    final resp = state.response;
    final categories = _categoriesOf(resp);
    final urgentCount = _urgentCountOf(resp);
    final rows = _projectRows(state);

    return Column(
      children: [
        if (state.fromCache)
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: AppAlertBanner(
              message: AppStringsUz.bozorlikCachedBanner,
              tone: AppAlertTone.warning,
              icon: Icons.offline_pin_outlined,
            ),
          ),
        if (resp != null)
          _buildHeader(
            state: state,
            resp: resp,
            categories: categories,
            urgentCount: urgentCount,
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ref
                .read(shoppingListControllerProvider.notifier)
                .load(coverageDays: state.coverageDays),
            child: _buildBody(
              state: state,
              resp: resp,
              rows: rows,
              categories: categories,
            ),
          ),
        ),
        if (resp != null && state.pickedCount > 0) _buildPickedFooter(state),
      ],
    );
  }

  Widget _buildHeader({
    required ShoppingListState state,
    required ShoppingListResponseDto resp,
    required List<String> categories,
    required int urgentCount,
  }) {
    final hasItems = resp.items.isNotEmpty;
    final activeFilterCount =
        (_filter != _ShoppingFilter.all ? 1 : 0) +
        (_selectedCategory != null ? 1 : 0);
    final total = resp.totalPackageBudget;
    final budget = state.maxBudget;
    final overBudget = budget != null && total > budget;

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 2,
            child: state.isLoading
                ? const LinearProgressIndicator(minHeight: 2)
                : null,
          ),
          if (hasItems)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      onChanged: _onSearchChanged,
                      textInputAction: TextInputAction.search,
                      style: const TextStyle(fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'Mahsulot qidirish...',
                        hintStyle: const TextStyle(
                          fontSize: 13.5,
                          color: AppColors.inkMuted,
                        ),
                        prefixIcon: const Icon(Icons.search_rounded, size: 19),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 38,
                          minHeight: 38,
                        ),
                        suffixIcon: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _searchController,
                          builder: (context, value, _) {
                            if (value.text.isEmpty) {
                              return const SizedBox.shrink();
                            }
                            return IconButton(
                              tooltip: 'Qidiruvni tozalash',
                              onPressed: _clearSearch,
                              icon: const Icon(Icons.clear_rounded, size: 17),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                            );
                          },
                        ),
                        suffixIconConstraints: const BoxConstraints(
                          minWidth: 0,
                          minHeight: 0,
                        ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 13,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _headerIconButton(
                    icon: Icons.account_balance_wallet_outlined,
                    tooltip: budget == null
                        ? "Cho'ntak byudjeti"
                        : 'Byudjet: ${DecimalUtils.formatUzs(budget)}',
                    active: budget != null,
                    onPressed: () => unawaited(_openBudgetSheet(state)),
                  ),
                  const SizedBox(width: 6),
                  _headerIconButton(
                    icon: Icons.copy_rounded,
                    tooltip: 'Ro\'yxatni nusxalash',
                    onPressed: () =>
                        unawaited(_copyShoppingList(resp, state.pickedItems)),
                  ),
                  const SizedBox(width: 6),
                  _headerIconButton(
                    icon: Icons.tune_rounded,
                    tooltip: activeFilterCount == 0
                        ? 'Filtrlar'
                        : 'Filtrlar ($activeFilterCount ta faol)',
                    active: activeFilterCount > 0,
                    onPressed: () => unawaited(
                      _openFilterSheet(resp, state, categories, urgentCount),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Row(
              children: [
                _CoveragePill(
                  days: state.coverageDays,
                  onSelected: (days) => unawaited(
                    ref
                        .read(shoppingListControllerProvider.notifier)
                        .load(coverageDays: days),
                  ),
                ),
                if (hasItems) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text:
                                '${state.visiblePickedCount}/${resp.items.length} olindi',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.inkSecondary,
                            ),
                          ),
                          if (urgentCount > 0)
                            TextSpan(
                              text: ' · $urgentCount shoshilinch',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.crimsonInk,
                              ),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.tabular(
                        const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  // The header prints a compact `≈ 1.8 mln / 2 mln`; the full
                  // wording stays available to screen readers.
                  Semantics(
                    label:
                        '${AppStringsUz.estimatedBudgetLabel}: '
                        '${DecimalUtils.formatUzs(total)}'
                        '${budget == null ? '' : ', byudjet: ${DecimalUtils.formatUzs(budget)}'}',
                    excludeSemantics: true,
                    child: Text(
                      budget == null
                          ? '≈ ${_compactUzs(total)}'
                          : '≈ ${_compactUzs(total)} / ${_compactUzs(budget)}',
                      style: AppTypography.tabular(
                        TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: overBudget
                              ? AppColors.crimsonInk
                              : AppColors.inkPrimary,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (activeFilterCount > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_filter != _ShoppingFilter.all)
                      _activeFilterChip(
                        label: _filter.label,
                        onDeleted: () =>
                            setState(() => _filter = _ShoppingFilter.all),
                      ),
                    if (_selectedCategory != null)
                      _activeFilterChip(
                        label: _selectedCategory!,
                        onDeleted: () =>
                            setState(() => _selectedCategory = null),
                      ),
                    TextButton(
                      onPressed: () => setState(() {
                        _filter = _ShoppingFilter.all;
                        _selectedCategory = null;
                      }),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        tapTargetSize: MaterialTapTargetSize.padded,
                        visualDensity: VisualDensity.compact,
                        foregroundColor: AppColors.inkMuted,
                      ),
                      child: const Text(
                        'Tozalash',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (hasItems && budget != null) ...[
            Builder(
              builder: (_) {
                final spent = state.pickedTotalCost;
                final left = DecimalUtils.roundMoney(budget - spent);
                final isExceeded = left < Decimal.zero;
                final progress = budget > Decimal.zero
                    ? (DecimalUtils.divideAndRound(spent, budget, 3)
                            .toDouble())
                        .clamp(0.0, 1.0)
                    : 0.0;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Byudjet: ${_compactUzs(budget)}',
                              style: AppTypography.tabular(
                                const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.inkSecondary,
                                ),
                              ),
                            ),
                          ),
                          Text(
                            'Sarflandi: ${_compactUzs(spent)}',
                            style: AppTypography.tabular(
                              const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.inkPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            isExceeded
                                ? 'Oshdi: ${_compactUzs(left.abs())}'
                                : 'Qoldi: ${_compactUzs(left)}',
                            style: AppTypography.tabular(
                              TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: isExceeded
                                    ? AppColors.crimsonInk
                                    : AppColors.emeraldInk,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 4,
                          backgroundColor: AppColors.border,
                          color: isExceeded
                              ? AppColors.crimson
                              : AppColors.emerald,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
          if (hasItems)
            LinearProgressIndicator(
              value: (state.visiblePickedCount / resp.items.length)
                  .clamp(0.0, 1.0),
              minHeight: 3,
              backgroundColor: AppColors.border,
              color: AppColors.emerald,
            ),
        ],
      ),
    );
  }

  Widget _buildBody({
    required ShoppingListState state,
    required ShoppingListResponseDto? resp,
    required List<_ShoppingRow> rows,
    required List<String> categories,
  }) {
    if (state.isLoading && resp == null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        children: const [
          AppSkeletonBox(height: 70, radius: AppRadius.lg),
          SizedBox(height: 6),
          AppSkeletonBox(height: 70, radius: AppRadius.lg),
          SizedBox(height: 6),
          AppSkeletonBox(height: 70, radius: AppRadius.lg),
          SizedBox(height: 6),
          AppSkeletonBox(height: 70, radius: AppRadius.lg),
        ],
      );
    }

    if (resp == null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          AppErrorState(
            message: state.errorMessage ?? AppStringsUz.bozorlikEmpty,
            onRetry: () => ref
                .read(shoppingListControllerProvider.notifier)
                .load(coverageDays: state.coverageDays),
          ),
        ],
      );
    }

    if (resp.items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: const [
          AppEmptyState(
            icon: Icons.check_circle_outline_rounded,
            title: AppStringsUz.bozorlikEmpty,
            subtitle: 'Barcha tovarlar zaxirasi yetarli',
          ),
        ],
      );
    }

    if (rows.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          AppEmptyState(
            icon: Icons.filter_list_off_rounded,
            title: 'Mos tovarlar topilmadi',
            subtitle: 'Filtrni yoki qidiruvni tozalab ko\'ring',
            actionLabel: 'Filtrlarni tozalash',
            onAction: () {
              _clearSearch();
              setState(() {
                _filter = _ShoppingFilter.all;
                _selectedCategory = null;
              });
            },
          ),
        ],
      );
    }

    // Unpicked rows stay on top (checked goods drop below), but the boundary
    // is labelled so the move is explained instead of feeling like a jump.
    final pickedItems = state.pickedItems;
    final splitIndex = rows.indexWhere(
      (row) => pickedItems.containsKey(row.item.productId),
    );
    final showPickedHeader = splitIndex > 0;
    final headerIndex = showPickedHeader ? splitIndex : -1;

    return ListView.separated(
      key: const ValueKey('bozorlik-list'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
      itemCount: rows.length + (showPickedHeader ? 1 : 0),
      addAutomaticKeepAlives: false,
      separatorBuilder: (_, index) =>
          SizedBox(height: index == headerIndex - 1 ? 12 : 6),
      itemBuilder: (context, index) {
        if (index == headerIndex) {
          return _PickedSectionHeader(count: rows.length - splitIndex);
        }
        final item =
            rows[showPickedHeader && index > headerIndex ? index - 1 : index]
                .item;
        final picked = state.pickedItems[item.productId];
        final outOfBudget = state.maxBudget != null && !item.withinBudget;
        return _ShoppingItemCard(
          key: ValueKey(item.productId),
          item: item,
          picked: picked,
          recommendation: _cardRecommendationText(item),
          outOfBudget: outOfBudget,
          onTap: () => unawaited(_pickItem(item, existing: picked)),
          onToggle: () {
            if (picked == null) {
              unawaited(_pickItem(item));
            } else {
              ref
                  .read(shoppingListControllerProvider.notifier)
                  .unmarkItem(item.productId);
            }
          },
        );
      },
    );
  }

  Widget _buildPickedFooter(ShoppingListState state) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  AppStringsUz.pickedTotalLabel,
                  style: TextStyle(fontSize: 12, color: AppColors.inkMuted),
                ),
                const SizedBox(height: 1),
                Text(
                  DecimalUtils.formatUzs(state.pickedTotalCost),
                  style: AppTypography.tabular(
                    const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.inkPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: TactilePress(
              enabled: !state.isSubmitting,
              child: FilledButton(
                onPressed: state.isSubmitting ? null : _convertToReceipt,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: state.isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.inventory_rounded, size: 18),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              AppStringsUz.convertToReceiptShort(
                                state.pickedCount,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _headerIconButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    bool active = false,
  }) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        maximumSize: const Size(48, 48),
        padding: EdgeInsets.zero,
        backgroundColor: active ? AppColors.emeraldBg : AppColors.surface,
        foregroundColor: active ? AppColors.emeraldInk : AppColors.inkSecondary,
        side: BorderSide(
          color: active ? AppColors.emeraldBorder : AppColors.border,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
      icon: Icon(icon, size: 19),
    );
  }

  Widget _activeFilterChip({
    required String label,
    required VoidCallback onDeleted,
  }) {
    return InputChip(
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
      onDeleted: onDeleted,
      deleteIcon: const Icon(Icons.close_rounded, size: 14),
      deleteIconColor: AppColors.inkMuted,
      backgroundColor: AppColors.surfaceSubtle,
      side: const BorderSide(color: AppColors.border),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      labelPadding: const EdgeInsets.symmetric(horizontal: 2),
    );
  }
}

/// Compact `7 kun` menu pill; coverage drives every recommendation, so it
/// stays one tap away without owning a full toolbar row.
class _CoveragePill extends StatelessWidget {
  const _CoveragePill({required this.days, required this.onSelected});

  final int days;
  final ValueChanged<int> onSelected;

  static const _options = <(int, String)>[
    (3, '3 kun — tez tugaydigan'),
    (7, '7 kun — haftalik'),
    (14, '14 kun — ikki haftalik'),
  ];

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      tooltip: 'Bozorlik davri',
      initialValue: days,
      position: PopupMenuPosition.under,
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final (value, label) in _options)
          PopupMenuItem<int>(
            value: value,
            child: Row(
              children: [
                Icon(
                  value == days
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                  size: 17,
                  color: value == days ? AppColors.emerald : AppColors.inkMuted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontWeight: value == days
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        height: 30,
        padding: const EdgeInsets.only(left: 10, right: 6),
        decoration: BoxDecoration(
          color: AppColors.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.event_repeat_rounded,
              size: 14,
              color: AppColors.inkMuted,
            ),
            const SizedBox(width: 5),
            Text(
              '$days kun',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.inkSecondary,
              ),
            ),
            const Icon(
              Icons.expand_more_rounded,
              size: 16,
              color: AppColors.inkMuted,
            ),
          ],
        ),
      ),
    );
  }
}

/// Dense, scannable bazaar row: recommendation first, price/profit on the
/// right, urgency as a single short badge.
class _PickedSectionHeader extends StatelessWidget {
  const _PickedSectionHeader({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle_outline_rounded,
            size: 14,
            color: AppColors.inkMuted,
          ),
          const SizedBox(width: 6),
          const Text(
            'Olinganlar',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
              color: AppColors.inkSecondary,
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AppColors.border),
            ),
            child: Text(
              '$count',
              style: AppTypography.tabular(
                const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.inkSecondary,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          const Expanded(child: Divider(height: 1)),
        ],
      ),
    );
  }
}

class _ShoppingItemCard extends StatelessWidget {
  const _ShoppingItemCard({
    required this.item,
    required this.picked,
    required this.recommendation,
    required this.outOfBudget,
    required this.onTap,
    required this.onToggle,
    super.key,
  });

  final ShoppingListItemDto item;
  final ReceiptLineDraft? picked;
  final String recommendation;
  final bool outOfBudget;
  final VoidCallback onTap;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final isPicked = picked != null;
    final isCritical = item.urgency == 'critical';
    final isHigh = item.urgency == 'high';
    final displayCost = isPicked
        ? picked!.lineCost
        : (item.packageEstimatedCost ?? item.estimatedCost);
    final hasStatusLine =
        !isPicked && (isCritical || isHigh || item.reason.isNotEmpty);
    final categoryText = item.categoryName?.trim() ?? '';
    final rightMeta = categoryText;

    final priceColor = isPicked
        ? AppColors.emeraldInk
        : outOfBudget
        ? AppColors.amberInk
        : AppColors.inkPrimary;

    return AppSurfaceCard(
      padding: const EdgeInsets.fromLTRB(4, 7, 10, 7),
      backgroundColor: isPicked ? AppColors.emeraldBg : AppColors.surface,
      borderColor: isPicked
          ? AppColors.emeraldBorder
          : isCritical
          ? AppColors.crimsonBorder
          : outOfBudget
          ? AppColors.amberBorder
          : AppColors.border,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 42,
            height: 42,
            child: Checkbox(
              value: isPicked,
              activeColor: AppColors.emerald,
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: (_) => onToggle(),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: AppColors.inkPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                if (isPicked)
                  Text(
                    'Olindi: +${DecimalUtils.formatQty(picked!.resolvedBaseQty, unitType: item.unitType)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.tabular(
                      const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.emeraldInk,
                      ),
                    ),
                  )
                else
                  Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: 'Olish: '),
                        TextSpan(
                          text: recommendation,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.inkPrimary,
                          ),
                        ),
                        TextSpan(
                          text:
                              '  ·  Qoldiq: ${DecimalUtils.formatQty(item.currentStock, unitType: item.unitType)}',
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.tabular(
                      const TextStyle(
                        fontSize: 12,
                        color: AppColors.inkSecondary,
                      ),
                    ),
                  ),
                if (hasStatusLine) ...[
                  const SizedBox(height: 4),
                  Row(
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
                      if ((isCritical || isHigh) && item.reason.isNotEmpty)
                        const SizedBox(width: 6),
                      if (item.reason.isNotEmpty)
                        Flexible(
                          child: Text(
                            item.reason,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isCritical
                                  ? AppColors.crimsonInk
                                  : AppColors.inkMuted,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (outOfBudget && !isPicked) ...[
                      const Icon(
                        Icons.warning_amber_rounded,
                        size: 12,
                        color: AppColors.amberInk,
                      ),
                      const SizedBox(width: 2),
                    ],
                    Flexible(
                      child: Text(
                        DecimalUtils.formatUzs(displayCost),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: AppTypography.tabular(
                          TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: priceColor,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (!isPicked && item.expectedProfit > Decimal.zero) ...[
                  const SizedBox(height: 2),
                  Text(
                    '+${DecimalUtils.formatUzs(item.expectedProfit)} foyda',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: AppTypography.tabular(
                      const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.emeraldInk,
                      ),
                    ),
                  ),
                ],
                if (rightMeta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    rightMeta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.inkMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Formats a UZS amount into the shortest legible header label.
String _compactUzs(Decimal value) {
  final abs = value.abs();
  if (abs >= Decimal.fromInt(1000000)) {
    final millions = DecimalUtils.divideAndRound(
      value,
      Decimal.fromInt(1000000),
      1,
    );
    final text = millions.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    return '$text mln';
  }
  if (abs >= Decimal.fromInt(1000)) {
    final thousands = DecimalUtils.divideAndRound(
      value,
      Decimal.fromInt(1000),
      0,
    );
    return '${DecimalUtils.formatUzs(thousands, withSuffix: false)} ming';
  }
  return DecimalUtils.formatUzs(value, withSuffix: false);
}

class _BudgetSheetResult {
  const _BudgetSheetResult.apply(Decimal this.amount) : clear = false;
  const _BudgetSheetResult.clear() : amount = null, clear = true;

  final Decimal? amount;
  final bool clear;
}

/// Budget belongs to an occasional setup task, not to permanent screen chrome.
class _BudgetSheet extends StatefulWidget {
  const _BudgetSheet({
    required this.currentBudget,
    required this.estimatedTotal,
  });

  final Decimal? currentBudget;
  final Decimal estimatedTotal;

  @override
  State<_BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends State<_BudgetSheet> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.currentBudget == null
          ? ''
          : DecimalUtils.toInputMoneyString(widget.currentBudget!),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _apply() {
    final parsed = DecimalUtils.tryParse(_controller.text);
    if (parsed == null || parsed <= Decimal.zero) {
      setState(() => _errorText = 'Byudjet summasini kiriting');
      return;
    }
    Navigator.of(context).pop(_BudgetSheetResult.apply(parsed));
  }

  void _selectQuick(int millions) {
    final amount = Decimal.fromInt(millions * 1000000);
    _controller.text = DecimalUtils.toInputMoneyString(amount);
    setState(() => _errorText = null);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return AnimatedPadding(
      padding: EdgeInsets.only(bottom: bottomInset),
      duration: AppMotion.fast,
      curve: AppMotion.easeOut,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                "Cho'ntak byudjeti",
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                "Ro'yxat shu summa ichida belgilanadi. Sig'magan tovarlar sariq rangda ko'rsatiladi.",
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppColors.inkSecondary),
              ),
              const SizedBox(height: 16),
              MoneyField(
                controller: _controller,
                autofocus: true,
                decimalRange: 0,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: false,
                ),
                labelText: "Byudjet (so'm)",
                hintText: 'Masalan: 2 000 000',
                isDense: true,
                errorText: _errorText,
                onChanged: (_) => setState(() => _errorText = null),
                onSubmitted: (_) => _apply(),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final mln in const [1, 2, 3, 5])
                    ChoiceChip(
                      label: Text('$mln mln'),
                      selected:
                          DecimalUtils.tryParse(_controller.text) ==
                          Decimal.fromInt(mln * 1000000),
                      onSelected: (_) => _selectQuick(mln),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.receipt_long_outlined,
                      size: 16,
                      color: AppColors.inkMuted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        "Ro'yxatning taxminiy summasi: ${DecimalUtils.formatUzs(widget.estimatedTotal)}",
                        style: AppTypography.tabular(
                          const TextStyle(
                            fontSize: 12,
                            color: AppColors.inkSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: 8,
                overflowSpacing: 8,
                children: [
                  if (widget.currentBudget != null)
                    TextButton(
                      onPressed: () => Navigator.of(
                        context,
                      ).pop(const _BudgetSheetResult.clear()),
                      child: const Text('Byudjetni tozalash'),
                    ),
                  FilledButton(
                    onPressed: _apply,
                    child: const Text("Qo'llash"),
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

class _FilterSheetResult {
  const _FilterSheetResult({required this.filter, required this.category});

  final _ShoppingFilter filter;
  final String? category;
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.initialFilter,
    required this.initialCategory,
    required this.categories,
    required this.totalCount,
    required this.urgentCount,
    required this.remainingCount,
    required this.pickedCount,
  });

  final _ShoppingFilter initialFilter;
  final String? initialCategory;
  final List<String> categories;
  final int totalCount;
  final int urgentCount;
  final int remainingCount;
  final int pickedCount;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late _ShoppingFilter _filter;
  String? _category;

  @override
  void initState() {
    super.initState();
    _filter = widget.initialFilter;
    _category = widget.initialCategory;
  }

  int _countFor(_ShoppingFilter filter) => switch (filter) {
    _ShoppingFilter.all => widget.totalCount,
    _ShoppingFilter.urgent => widget.urgentCount,
    _ShoppingFilter.remaining => widget.remainingCount,
    _ShoppingFilter.picked => widget.pickedCount,
  };

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Filtrlar',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _SheetSectionLabel('Holat'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final filter in _ShoppingFilter.values)
                          if (filter != _ShoppingFilter.urgent ||
                              widget.urgentCount > 0)
                            ChoiceChip(
                              label: Text(
                                '${filter.label} (${_countFor(filter)})',
                              ),
                              selected: _filter == filter,
                              onSelected: (_) =>
                                  setState(() => _filter = filter),
                              visualDensity: VisualDensity.compact,
                            ),
                      ],
                    ),
                    if (widget.categories.length > 1) ...[
                      const SizedBox(height: 16),
                      const _SheetSectionLabel('Kategoriya'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilterChip(
                            label: const Text('Barchasi'),
                            selected: _category == null,
                            onSelected: (_) => setState(() => _category = null),
                            visualDensity: VisualDensity.compact,
                          ),
                          for (final category in widget.categories)
                            FilterChip(
                              label: Text(category),
                              selected: _category == category,
                              onSelected: (selected) => setState(
                                () => _category = selected ? category : null,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: 8,
              overflowSpacing: 8,
              children: [
                TextButton(
                  onPressed: () {
                    setState(() {
                      _filter = _ShoppingFilter.all;
                      _category = null;
                    });
                  },
                  child: const Text('Tozalash'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(
                    _FilterSheetResult(filter: _filter, category: _category),
                  ),
                  child: const Text("Ko'rsatish"),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetSectionLabel extends StatelessWidget {
  const _SheetSectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: AppColors.inkMuted,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}
