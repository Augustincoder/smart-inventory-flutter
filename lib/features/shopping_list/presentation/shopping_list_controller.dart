import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/data_snapshot.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../data/local/app_database.dart';
import '../../../data/remote/reports_api.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';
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
  static const _uuid = Uuid();
  int _loadSeq = 0;
  bool _hasLocalPickedMutation = false;
  String? _pendingReceiptEventId;

  String _pickedDraftKey(String? userId) =>
      'bozorlik_picked:${userId ?? 'anon'}';

  @override
  ShoppingListState build() {
    _hasLocalPickedMutation = false;
    _pendingReceiptEventId = null;
    final initialUserId = ref.read(authControllerProvider).user?.id;

    // Isolate shopping list state strictly per authenticated user/role and
    // server origin so no data ever leaks across accounts (AUTH-01).
    ref.listen<(String?, UserRole?)>(
      authControllerProvider.select((s) => (s.user?.id, s.user?.role)),
      (prev, next) {
        if (prev != null && prev != next) {
          _loadSeq++;
          _hasLocalPickedMutation = false;
          _pendingReceiptEventId = null;
          state = const ShoppingListState();
          unawaited(_restorePickedDraft(next.$1));
        }
      },
    );
    ref.listen<String>(
      apiBaseUrlProvider,
      (prev, next) {
        if (prev != null && prev != next) {
          _loadSeq++;
          _hasLocalPickedMutation = false;
          _pendingReceiptEventId = null;
          state = const ShoppingListState();
        }
      },
    );

    unawaited(_restorePickedDraft(initialUserId));
    return const ShoppingListState();
  }

  Future<void> _restorePickedDraft(String? userId) async {
    try {
      final db = ref.read(appDatabaseProvider);
      final key = _pickedDraftKey(userId);
      final row = await (db.select(db.formDrafts)
            ..where((t) => t.draftKey.equals(key)))
          .getSingleOrNull();
      if (!ref.mounted || _hasLocalPickedMutation || row == null) return;
      final activeUserId = ref.read(authControllerProvider).user?.id;
      if (activeUserId != userId) return;

      final decoded = jsonDecode(row.payloadJson) as Map<String, dynamic>;
      final rawItems = decoded['pickedItems'];
      final restored = <String, ReceiptLineDraft>{};
      if (rawItems is Map) {
        for (final entry in rawItems.entries) {
          final val = entry.value;
          if (val is Map) {
            final draft = ReceiptLineDraft.fromDraftJson(
              val.cast<String, dynamic>(),
            );
            restored[draft.productId] = draft;
          }
        }
      }
      final savedEventId = decoded['pendingReceiptEventId'] as String?;
      if (savedEventId != null && savedEventId.trim().isNotEmpty) {
        _pendingReceiptEventId = savedEventId.trim();
      }
      if (restored.isNotEmpty) {
        state = state.copyWith(pickedItems: restored);
      }
    } catch (_) {
      // Never block Bozorlik startup if persisted draft recovery fails.
    }
  }

  void _persistPickedDraftAsync() {
    final userId = ref.read(authControllerProvider).user?.id;
    final db = ref.read(appDatabaseProvider);
    final key = _pickedDraftKey(userId);
    final items = state.pickedItems;
    if (items.isEmpty) {
      unawaited(
        (db.delete(db.formDrafts)..where((t) => t.draftKey.equals(key)))
            .go()
            .catchError((_) => 0),
      );
      return;
    }
    final payload = jsonEncode(<String, dynamic>{
      'pendingReceiptEventId': _pendingReceiptEventId,
      'pickedItems': <String, dynamic>{
        for (final entry in items.entries)
          entry.key: entry.value.toDraftJson(),
      },
    });
    unawaited(
      db
          .into(db.formDrafts)
          .insertOnConflictUpdate(
            FormDraftsCompanion(
              draftKey: Value(key),
              payloadJson: Value(payload),
              updatedAt: Value(DateTime.now().toUtc()),
            ),
          )
          .catchError((_) => 0),
    );
  }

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
      final isFromCache = resp.dataSource == DataSource.cache;
      if (!isFromCache) {
        await db.syncDao.setMeta(cacheKey, jsonEncode(resp.toJson()));
        if (targetDays == 7 && targetBudget == null) {
          await db.syncDao.setMeta(_cacheKey, jsonEncode(resp.toJson()));
        }
      }
      if (!ref.mounted || seq != _loadSeq) return;
      state = state.copyWith(
        isLoading: false,
        fromCache: isFromCache,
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
    _hasLocalPickedMutation = true;
    _pendingReceiptEventId ??= _uuid.v4();
    final updated = Map<String, ReceiptLineDraft>.from(state.pickedItems);
    updated[draft.productId] = draft;
    state = state.copyWith(pickedItems: updated);
    _persistPickedDraftAsync();
  }

  void unmarkItem(String productId) {
    if (!state.pickedItems.containsKey(productId)) return;
    _hasLocalPickedMutation = true;
    final updated = Map<String, ReceiptLineDraft>.from(state.pickedItems)
      ..remove(productId);
    if (updated.isEmpty) {
      _pendingReceiptEventId = null;
    }
    state = state.copyWith(pickedItems: updated);
    _persistPickedDraftAsync();
  }

  /// Converts all picked Bozorlik items into a single offline `receipt` event.
  Future<ReceiptSubmitResult> convertPickedToReceipt({
    String? supplierNote,
    String paymentStatus = 'paid',
    Decimal? paidAmount,
  }) async {
    if (state.isSubmitting) {
      throw const InventoryOperationException(
        'Kirim allaqachon yuborilmoqda',
      );
    }
    final lines = state.pickedItems.values.toList(growable: false);
    final submittedIds = lines.map((l) => l.productId).toSet();
    final eventId = _pendingReceiptEventId ?? _uuid.v4();
    _pendingReceiptEventId = eventId;
    state = state.copyWith(isSubmitting: true);
    try {
      final result = await ref
          .read(inventoryControllerProvider)
          .submitOfflineReceipt(
            lines: lines,
            supplierNote: supplierNote,
            paymentStatus: paymentStatus,
            paidAmount: paidAmount,
            eventId: eventId,
          );

      if (!ref.mounted) return result;
      if (result.status != ReceiptSubmitStatus.syncError) {
        _hasLocalPickedMutation = true;
        final remaining = Map<String, ReceiptLineDraft>.from(state.pickedItems)
          ..removeWhere((key, _) => submittedIds.contains(key));
        _pendingReceiptEventId = remaining.isEmpty ? null : _uuid.v4();
        state = state.copyWith(isSubmitting: false, pickedItems: remaining);
        _persistPickedDraftAsync();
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
