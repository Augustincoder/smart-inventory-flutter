import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/dio_client.dart';
import '../local/app_database.dart';

final syncApiProvider = Provider<SyncApi>((ref) {
  return SyncApi(ref.watch(dioProvider));
});

class SyncPushEventDto {
  const SyncPushEventDto({
    required this.eventId,
    required this.eventType,
    required this.occurredAt,
    required this.payload,
  });

  final String eventId;
  final String eventType;
  final DateTime occurredAt;
  final Map<String, dynamic> payload;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'event_id': eventId,
      'event_type': eventType,
      'occurred_at': occurredAt.toUtc().toIso8601String(),
      'payload': payload,
    };
  }
}

class SyncEventResultDto {
  const SyncEventResultDto({
    required this.eventId,
    required this.status,
    required this.warnings,
    this.errorCode,
    this.errorMessage,
  });

  final String eventId;
  final String status;
  final List<String> warnings;
  final String? errorCode;
  final String? errorMessage;

  factory SyncEventResultDto.fromJson(Map<String, dynamic> json) {
    final rawWarnings = json['warnings'] as List<dynamic>? ?? const [];
    return SyncEventResultDto(
      eventId: json['event_id'] as String,
      status: json['status'] as String,
      warnings: rawWarnings.map((e) => e.toString()).toList(growable: false),
      errorCode: json['error_code'] as String?,
      errorMessage: json['error_message'] as String?,
    );
  }
}

class SyncPushResponseDto {
  const SyncPushResponseDto({
    required this.serverTime,
    required this.results,
    this.updatedProducts = const <SyncProductDto>[],
  });

  final DateTime serverTime;
  final List<SyncEventResultDto> results;
  final List<SyncProductDto> updatedProducts;

  factory SyncPushResponseDto.fromJson(Map<String, dynamic> json) {
    final rawResults = json['results'] as List<dynamic>? ?? const [];
    final rawProducts = json['updated_products'] as List<dynamic>? ?? const [];
    return SyncPushResponseDto(
      serverTime: DateTime.parse(json['server_time'] as String).toUtc(),
      results: rawResults
          .map((e) => SyncEventResultDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      updatedProducts: rawProducts
          .map((e) => SyncProductDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
    );
  }
}

class SyncCategoryDto {
  const SyncCategoryDto({
    required this.id,
    required this.name,
    required this.sortOrder,
    required this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String name;
  final int sortOrder;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory SyncCategoryDto.fromJson(Map<String, dynamic> json) {
    return SyncCategoryDto(
      id: json['id'] as String,
      name: json['name'] as String,
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      updatedAt: DateTime.parse(json['updated_at'] as String).toUtc(),
      deletedAt:
          json['deleted_at'] == null
              ? null
              : DateTime.parse(json['deleted_at'] as String).toUtc(),
    );
  }

  LocalCategoriesCompanion toCompanion() {
    return LocalCategoriesCompanion(
      id: Value(id),
      name: Value(name),
      sortOrder: Value(sortOrder),
      updatedAt: Value(updatedAt.toUtc()),
      deletedAt: Value(deletedAt?.toUtc()),
    );
  }
}

class SyncProductDto {
  const SyncProductDto({
    required this.id,
    this.categoryId,
    this.barcode,
    this.shortCode,
    required this.name,
    required this.unitType,
    this.packageName,
    required this.packageQty,
    required this.sellingPrice,
    this.costPrice,
    required this.minStock,
    required this.currentStock,
    required this.isQuickPick,
    required this.version,
    required this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String? categoryId;
  final String? barcode;
  final String? shortCode;
  final String name;
  final String unitType;
  final String? packageName;
  final Decimal packageQty;
  final Decimal sellingPrice;
  final Decimal? costPrice;
  final Decimal minStock;
  final Decimal currentStock;
  final bool isQuickPick;
  final int version;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  factory SyncProductDto.fromJson(Map<String, dynamic> json) {
    return SyncProductDto(
      id: json['id'] as String,
      categoryId: json['category_id'] as String?,
      barcode: json['barcode'] as String?,
      shortCode: json['short_code'] as String?,
      name: json['name'] as String,
      unitType: json['unit_type'] as String,
      packageName: json['package_name'] as String?,
      packageQty: Decimal.parse(json['package_qty'].toString()),
      sellingPrice: Decimal.parse(json['selling_price'].toString()),
      costPrice:
          json['cost_price'] == null
              ? null
              : Decimal.parse(json['cost_price'].toString()),
      minStock: Decimal.parse(json['min_stock'].toString()),
      currentStock: Decimal.parse(json['current_stock'].toString()),
      isQuickPick: (json['is_quick_pick'] as bool?) ?? false,
      version: (json['version'] as num?)?.toInt() ?? 1,
      updatedAt: DateTime.parse(json['updated_at'] as String).toUtc(),
      deletedAt:
          json['deleted_at'] == null
              ? null
              : DateTime.parse(json['deleted_at'] as String).toUtc(),
    );
  }

  LocalProductsCompanion toCompanion() {
    return LocalProductsCompanion(
      id: Value(id),
      categoryId: Value(categoryId),
      barcode: Value(barcode),
      shortCode: Value(shortCode),
      name: Value(name),
      unitType: Value(unitType),
      packageName: Value(packageName),
      packageQty: Value(packageQty),
      costPrice: Value(costPrice),
      sellingPrice: Value(sellingPrice),
      minStock: Value(minStock),
      serverStock: Value(currentStock),
      isQuickPick: Value(isQuickPick),
      version: Value(version),
      updatedAt: Value(updatedAt.toUtc()),
      deletedAt: Value(deletedAt?.toUtc()),
    );
  }
}

class SyncPullResponseDto {
  const SyncPullResponseDto({
    required this.serverTime,
    required this.categories,
    required this.products,
    this.isComplete = true,
    this.expectedProductCount,
    this.nextCursor,
    this.hasMore = false,
    this.snapshotRevision = 0,
  });

  final DateTime serverTime;
  final List<SyncCategoryDto> categories;
  final List<SyncProductDto> products;
  final bool isComplete;
  final int? expectedProductCount;
  final String? nextCursor;
  final bool hasMore;
  final int snapshotRevision;

  factory SyncPullResponseDto.fromJson(Map<String, dynamic> json) {
    final rawServerTime = json['server_time'];
    if (rawServerTime is! String || rawServerTime.isEmpty) {
      throw const FormatException(
        'Invalid sync pull response: missing server_time',
      );
    }
    if (!json.containsKey('categories') || json['categories'] is! List) {
      throw const FormatException(
        'Invalid sync pull response: missing categories list',
      );
    }
    if (!json.containsKey('products') || json['products'] is! List) {
      throw const FormatException(
        'Invalid sync pull response: missing products list',
      );
    }
    final rawCategories = json['categories'] as List<dynamic>;
    final rawProducts = json['products'] as List<dynamic>;
    final hasMore = (json['has_more'] as bool?) ?? false;
    return SyncPullResponseDto(
      serverTime: DateTime.parse(rawServerTime).toUtc(),
      categories: rawCategories
          .map((e) => SyncCategoryDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      products: rawProducts
          .map((e) => SyncProductDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      isComplete: (json['is_complete'] as bool?) ?? !hasMore,
      expectedProductCount: (json['expected_product_count'] as num?)?.toInt(),
      nextCursor: json['next_cursor'] as String?,
      hasMore: hasMore,
      snapshotRevision: (json['snapshot_revision'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Remote `/api/v1/sync/pull` and `/api/v1/sync/push` client.
class SyncApi {
  SyncApi(this._dio);

  final Dio _dio;
  static const int _maxPullPages = 100;

  Future<SyncPullResponseDto> pull({DateTime? since}) async {
    try {
      final categoriesById = <String, SyncCategoryDto>{};
      final productsById = <String, SyncProductDto>{};
      DateTime? serverTime;
      String? cursor;
      bool lastHasMore = false;
      int snapshotRevision = 0;

      for (var pageIndex = 0; pageIndex < _maxPullPages; pageIndex++) {
        final query = <String, dynamic>{};
        if (cursor != null && cursor.isNotEmpty) {
          query['cursor'] = cursor;
        } else if (since != null) {
          query['since'] = since.toUtc().toIso8601String();
        }

        final response = await _dio.get<Map<String, dynamic>>(
          '/api/v1/sync/pull',
          queryParameters: query.isEmpty ? null : query,
        );
        final page = SyncPullResponseDto.fromJson(response.data!);
        serverTime = page.serverTime;
        snapshotRevision = page.snapshotRevision;
        for (final cat in page.categories) {
          categoriesById[cat.id] = cat;
        }
        for (final prod in page.products) {
          productsById[prod.id] = prod;
        }

        lastHasMore = page.hasMore;
        final next = page.nextCursor;
        if (!page.hasMore || next == null || next.isEmpty) {
          break;
        }
        cursor = next;
      }

      return SyncPullResponseDto(
        serverTime: serverTime ?? DateTime.now().toUtc(),
        categories: categoriesById.values.toList(growable: false),
        products: productsById.values.toList(growable: false),
        isComplete: !lastHasMore,
        nextCursor: lastHasMore ? cursor : null,
        hasMore: lastHasMore,
        snapshotRevision: snapshotRevision,
      );
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<SyncPushResponseDto> push({
    required String deviceId,
    required List<SyncPushEventDto> events,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/sync/push',
        data: <String, dynamic>{
          'device_id': deviceId,
          'events': events.map((e) => e.toJson()).toList(growable: false),
        },
      );
      return SyncPushResponseDto.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
