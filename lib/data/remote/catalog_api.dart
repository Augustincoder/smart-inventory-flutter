import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/dio_client.dart';
import '../../core/utils/decimal_utils.dart';

final catalogApiProvider = Provider<CatalogApi>((ref) {
  return CatalogApi(ref.watch(dioProvider));
});

/// Request payload for `POST /api/v1/products` and `PATCH /api/v1/products/{id}`.
///
/// Strictly omits `current_stock` (backend `extra="forbid"` rejects it with 422).
class ProductUpsertRequest {
  const ProductUpsertRequest({
    this.categoryId,
    this.barcode,
    this.shortCode,
    required this.name,
    required this.unitType,
    this.packageName,
    required this.packageQty,
    required this.costPrice,
    required this.sellingPrice,
    required this.minStock,
    required this.isQuickPick,
  });

  final String? categoryId;
  final String? barcode;
  final String? shortCode;
  final String name;
  final String unitType;
  final String? packageName;
  final Decimal packageQty;
  final Decimal costPrice;
  final Decimal sellingPrice;
  final Decimal minStock;
  final bool isQuickPick;

  static String? _cleanOptional(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'category_id': _cleanOptional(categoryId),
      'barcode': _cleanOptional(barcode),
      'short_code': _cleanOptional(shortCode),
      'name': name.trim(),
      'unit_type': unitType,
      'package_name': _cleanOptional(packageName),
      'package_qty': DecimalUtils.toApiQtyString(packageQty),
      'cost_price': DecimalUtils.toApiMoneyString(costPrice),
      'selling_price': DecimalUtils.toApiMoneyString(sellingPrice),
      'min_stock': DecimalUtils.toApiQtyString(minStock),
      'is_quick_pick': isQuickPick,
    };
  }
}

class CatalogApi {
  CatalogApi(this._dio);

  final Dio _dio;

  Future<Map<String, dynamic>> createCategory({
    required String name,
    int sortOrder = 0,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/categories',
        data: <String, dynamic>{
          'name': name.trim(),
          'sort_order': sortOrder,
        },
      );
      return response.data!;
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> deleteCategory(String categoryId) async {
    try {
      await _dio.delete<void>('/api/v1/categories/$categoryId');
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<Map<String, dynamic>> createProduct(ProductUpsertRequest req) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/products',
        data: req.toJson(),
      );
      return response.data!;
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<Map<String, dynamic>> updateProduct(
    String productId,
    ProductUpsertRequest req,
  ) async {
    try {
      final response = await _dio.patch<Map<String, dynamic>>(
        '/api/v1/products/$productId',
        data: req.toJson(),
      );
      return response.data!;
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> deleteProduct(String productId) async {
    try {
      await _dio.delete<void>('/api/v1/products/$productId');
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
