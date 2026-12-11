import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/dio_client.dart';
import '../../core/utils/decimal_utils.dart';

final inventoryApiProvider = Provider<InventoryApi>((ref) {
  return InventoryApi(ref.watch(dioProvider));
});

class AdjustmentResponseDto {
  const AdjustmentResponseDto({
    required this.status,
    required this.currentStock,
  });

  final String status;
  final Decimal currentStock;

  factory AdjustmentResponseDto.fromJson(Map<String, dynamic> json) {
    return AdjustmentResponseDto(
      status: json['status'] as String,
      currentStock: Decimal.parse(json['current_stock'].toString()),
    );
  }
}

class InventoryApi {
  InventoryApi(this._dio);

  final Dio _dio;

  Future<AdjustmentResponseDto> createAdjustment({
    required String idempotencyKey,
    required String productId,
    required Decimal actualQty,
    required String note,
    required String deviceId,
    required DateTime occurredAt,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/inventory/adjustments',
        data: <String, dynamic>{
          'idempotency_key': idempotencyKey,
          'product_id': productId,
          'actual_qty': DecimalUtils.toApiQtyString(actualQty),
          'note': note.trim(),
          'device_id': deviceId,
          'occurred_at': occurredAt.toUtc().toIso8601String(),
        },
      );
      return AdjustmentResponseDto.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
