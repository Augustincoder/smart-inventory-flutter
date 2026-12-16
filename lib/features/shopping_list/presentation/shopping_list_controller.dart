import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../data/local/app_database.dart';
import '../../../data/remote/reports_api.dart';
import '../../inventory/domain/receipt_models.dart';
import '../../inventory/presentation/inventory_controller.dart';

class ShoppingListState {
  const ShoppingListState({
    this.isLoading = false,
    this.isSubmitting = false,
    this.fromCache = false,
    this.coverageDays = 7,
    this.maxBudget,
    this.errorMessage,
    this.response,
    this.pickedItems = const <String, ReceiptLineDraft>{},
  });

  final bool isLoading;
  final bool isSubmitting;
  final bool fromCache;
  final int coverageDays;
  final Decimal? maxBudget;
  final String? errorMessage;
  final ShoppingListResponseDto? response;
  final Map<String, ReceiptLineDraft> pickedItems;

  int get pickedCount => pickedItems.length;

  int get visiblePickedCount {
    final items = response?.items;
    if (items == null) return pickedItems.length;
    var count = 0;
    for (final item in items) {
      if (pickedItems.containsKey(item.productId)) count++;
    }
    return count;
  }

  Decimal get pickedTotalCost {
    var sum = Decimal.zero;
    for (final item in pickedItems.values) {
      sum += item.lineCost;
    }
    return DecimalUtils.roundMoney(sum);
  }

  ShoppingListState copyWith({
    bool? isLoading,
    bool? isSubmitting,
    bool? fromCache,
    int? coverageDays,
    Decimal? maxBudget,
    bool clearMaxBudget = false,
    String? errorMessage,
    bool clearError = false,
    ShoppingListResponseDto? response,
    Map<String, ReceiptLineDraft>? pickedItems,
  }) {
    return ShoppingListState(
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      fromCache: fromCache ?? this.fromCache,
      coverageDays: coverageDays ?? this.coverageDays,
      maxBudget: clearMaxBudget ? null : (maxBudget ?? this.maxBudget),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      response: response ?? this.response,
      pickedItems: pickedItems ?? this.pickedItems,
    );
  }
}

final shoppingListControllerProvider =
    NotifierProvider<ShoppingListController, ShoppingListState>(
      ShoppingListController.new,
    );

class ShoppingListController extends Notifier<ShoppingListState> {
  static const String _cacheKey = 'cached_shopping_list_json';
  int _loadSeq = 0;

  @override
  ShoppingListState build() => const ShoppingListState();

  Future<void> load({
    int? coverageDays,
    int lookbackDays = 14,
    Decimal? maxBudget,
    bool clearMaxBudget = false,
  }) async {
    final seq = ++_loadSeq;
    final targetDays = coverageDays ?? state.coverageDays;
    final targetBudget =
        clearMaxBudget ? null : (maxBudget ?? state.maxBudget);
    state = state.copyWith(
      isLoading: true,
      coverageDays: targetDays,
      maxBudget: targetBudget,
      clearMaxBudget: clearMaxBudget,
      clearError: true,
    );

    final db = ref.read(appDatabaseProvider);
    final reportsApi = ref.read(reportsApiProvider);
    final budgetSuffix =
        targetBudget == null ? '' : '_b_${targetBudget.toString()}';
    final cacheKey = '${_cacheKey}_$targetDays$budgetSuffix';

    try {
      final resp = await reportsApi.getShoppingList(
        coverageDays: targetDays,
        lookbackDays: lookbackDays,
        maxBudget: targetBudget,
      );
      if (!ref.mounted || seq != _loadSeq) return;
      await db.syncDao.setMeta(cacheKey, jsonEncode(resp.toJson()));
      if (targetDays == 7 && targetBudget == null) {
        await db.syncDao.setMeta(_cacheKey, jsonEncode(resp.toJson()));
      }
      if (!ref.mounted || seq != _loadSeq) return;
      state = state.copyWith(
        isLoading: false,
        fromCache: false,
        coverageDays: targetDays,
        maxBudget: targetBudget,
        clearMaxBudget: clearMaxBudget,
        response: resp,
        clearError: true,
      );
    } on ApiException catch (e) {
      if (!ref.mounted || seq != _loadSeq) return;
      final cachedRaw =
          await db.syncDao.getMeta(cacheKey) ??
          (targetDays == 7 && targetBudget == null
              ? await db.syncDao.getMeta(_cacheKey)
              : null);
      if (!ref.mounted || seq != _loadSeq) return;
      if (cachedRaw != null && cachedRaw.isNotEmpty) {
        try {
          final cached = ShoppingListResponseDto.fromJson(
            jsonDecode(cachedRaw) as Map<String, dynamic>,
          );
          state = state.copyWith(
            isLoading: false,
            fromCache: true,
            coverageDays: targetDays,
            response: cached,
            errorMessage: e.message,
          );
          return;
        } catch (_) {}
      }
      state = state.copyWith(
        isLoading: false,
        fromCache: false,
        errorMessage: e.message,
      );
    } catch (_) {
      if (!ref.mounted || seq != _loadSeq) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Bozorlik ro\'yxatini yuklashda xatolik yuz berdi',
      );
    }
  }

  void markItemPicked(ReceiptLineDraft draft) {
    final updated = Map<String, ReceiptLineDraft>.from(state.pickedItems);
    updated[draft.productId] = draft;
    state = state.copyWith(pickedItems: updated);
  }

  void unmarkItem(String productId) {
    if (!state.pickedItems.containsKey(productId)) return;
    final updated = Map<String, ReceiptLineDraft>.from(state.pickedItems)
      ..remove(productId);
    state = state.copyWith(pickedItems: updated);
  }

  /// Converts all picked Bozorlik items into a single offline `receipt` event.
  Future<ReceiptSubmitResult> convertPickedToReceipt({
    String? supplierNote,
  }) async {
    if (state.isSubmitting) {
      throw const InventoryOperationException(
        'Kirim allaqachon yuborilmoqda',
      );
    }
    final lines = state.pickedItems.values.toList(growable: false);
    final submittedIds = lines.map((l) => l.productId).toSet();
    state = state.copyWith(isSubmitting: true);
    try {
      final result = await ref
          .read(inventoryControllerProvider)
          .submitOfflineReceipt(lines: lines, supplierNote: supplierNote);

      if (!ref.mounted) return result;
      if (result.status != ReceiptSubmitStatus.syncError) {
        final remaining = Map<String, ReceiptLineDraft>.from(state.pickedItems)
          ..removeWhere((key, _) => submittedIds.contains(key));
        state = state.copyWith(isSubmitting: false, pickedItems: remaining);
        if (result.status == ReceiptSubmitStatus.synced) {
          unawaited(load());
        }
      } else {
        state = state.copyWith(isSubmitting: false);
      }
      return result;
    } catch (_) {
      if (ref.mounted) {
        state = state.copyWith(isSubmitting: false);
      }
      rethrow;
    }
  }
}
