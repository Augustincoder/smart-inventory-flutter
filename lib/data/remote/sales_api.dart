import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/dio_client.dart';
import '../../core/utils/decimal_utils.dart';

final salesApiProvider = Provider<SalesApi>((ref) {
  return SalesApi(ref.watch(dioProvider));
});

class RemoteSaleItemDto {
  const RemoteSaleItemDto({
    required this.id,
    required this.productId,
    this.productName,
    this.unitType,
    required this.quantity,
    required this.returnedQuantity,
    required this.unitPrice,
    this.unitCostSnapshot,
    required this.lineTotal,
  });

  final String id;
  final String productId;
  final String? productName;
  final String? unitType;
  final Decimal quantity;
  final Decimal returnedQuantity;
  final Decimal unitPrice;
  final Decimal? unitCostSnapshot;
  final Decimal lineTotal;

  factory RemoteSaleItemDto.fromJson(Map<String, dynamic> json) {
    return RemoteSaleItemDto(
      id: json['id'] as String,
      productId: json['product_id'] as String,
      productName: json['product_name'] as String?,
      unitType: json['unit_type'] as String?,
      quantity: Decimal.parse(json['quantity'].toString()),
      returnedQuantity: Decimal.parse(json['returned_quantity'].toString()),
      unitPrice: Decimal.parse(json['unit_price'].toString()),
      unitCostSnapshot:
          json['unit_cost_snapshot'] == null
              ? null
              : Decimal.parse(json['unit_cost_snapshot'].toString()),
      lineTotal: Decimal.parse(json['line_total'].toString()),
    );
  }
}

class RemoteSaleDto {
  const RemoteSaleDto({
    required this.id,
    required this.cashierId,
    this.cashierName,
    required this.deviceId,
    required this.totalAmount,
    this.discountAmount,
    this.totalCost,
    required this.paymentType,
    this.note,
    required this.isReturned,
    required this.soldAt,
    required this.syncedAt,
    required this.items,
  });

  final String id;
  final String cashierId;
  final String? cashierName;
  final String deviceId;
  final Decimal totalAmount;
  final Decimal? discountAmount;
  final Decimal? totalCost;
  final String paymentType;
  final String? note;
  final bool isReturned;
  final DateTime soldAt;
  final DateTime syncedAt;
  final List<RemoteSaleItemDto> items;

  factory RemoteSaleDto.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>? ?? const [];
    return RemoteSaleDto(
      id: json['id'] as String,
      cashierId: json['cashier_id'] as String,
      cashierName: json['cashier_name'] as String?,
      deviceId: json['device_id'] as String,
      totalAmount: Decimal.parse(json['total_amount'].toString()),
      discountAmount: DecimalUtils.parseOptionalDecimal(
        json['discount_amount'],
        'discount_amount',
      ),
      totalCost:
          json['total_cost'] == null
              ? null
              : Decimal.parse(json['total_cost'].toString()),
      paymentType: json['payment_type'] as String,
      note: json['note'] as String?,
      isReturned: (json['is_returned'] as bool?) ?? false,
      soldAt: DateTime.parse(json['sold_at'] as String).toUtc(),
      syncedAt: DateTime.parse(json['synced_at'] as String).toUtc(),
      items: rawItems
          .map((e) => RemoteSaleItemDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
    );
  }
}

class SalesApi {
  SalesApi(this._dio);

  final Dio _dio;
  static final DateFormat _dateFmt = DateFormat('yyyy-MM-dd');

  Future<List<RemoteSaleDto>> listSales({
    DateTime? dateFrom,
    DateTime? dateTo,
    String? paymentType,
    String? search,
    int limit = 50,
    int offset = 0,
  }) async {
    try {
      final query = <String, dynamic>{
        'limit': limit,
        'offset': offset,
      };
      if (dateFrom != null) {
        query['date_from'] = _dateFmt.format(dateFrom);
      }
      if (dateTo != null) {
        query['date_to'] = _dateFmt.format(dateTo);
      }
      if (paymentType != null && paymentType.isNotEmpty) {
        query['payment_type'] = paymentType;
      }
      if (search != null && search.trim().isNotEmpty) {
        query['search'] = search.trim();
      }

      final response = await _dio.get<List<dynamic>>(
        '/api/v1/sales',
        queryParameters: query,
      );
      final raw = response.data ?? const [];
      return raw
          .map((e) => RemoteSaleDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<RemoteSaleDto> getSale(String saleId) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/sales/$saleId',
      );
      return RemoteSaleDto.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<RemoteSaleDto> returnSale({
    required String saleId,
    required String idempotencyKey,
    required String deviceId,
    required List<Map<String, dynamic>> items,
    String? note,
    required DateTime occurredAt,
  }) async {
    try {
      final cleanedNote = note?.trim();
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/sales/$saleId/return',
        data: <String, dynamic>{
          'idempotency_key': idempotencyKey,
          'device_id': deviceId,
          if (cleanedNote != null && cleanedNote.isNotEmpty) 'note': cleanedNote,
          'occurred_at': occurredAt.toUtc().toIso8601String(),
          'items': items,
        },
      );
      final body = response.data!;
      return RemoteSaleDto.fromJson(body['sale'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
