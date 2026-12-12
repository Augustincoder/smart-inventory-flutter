import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/dio_client.dart';
import '../../core/utils/decimal_utils.dart';
import '../../features/inventory/domain/receipt_models.dart';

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

class ParsedInvoiceLineDto {
  const ParsedInvoiceLineDto({
    required this.rawName,
    this.matchedProductId,
    this.matchedProductName,
    this.matchedUnitType,
    this.matchedPackageName,
    this.matchedPackageQty,
    this.matchedSellingPrice,
    this.matchedCostPrice,
    this.packageSize,
    required this.inputMode,
    required this.inputQty,
    required this.inputCost,
    required this.lineTotal,
    required this.confidence,
    this.warning,
  });

  final String rawName;
  final String? matchedProductId;
  final String? matchedProductName;
  final String? matchedUnitType;
  final String? matchedPackageName;
  final Decimal? matchedPackageQty;
  final Decimal? matchedSellingPrice;
  final Decimal? matchedCostPrice;
  final Decimal? packageSize;
  final ReceiptInputMode inputMode;
  final Decimal inputQty;
  final Decimal inputCost;
  final Decimal lineTotal;
  final String confidence;
  final String? warning;

  factory ParsedInvoiceLineDto.fromJson(Map<String, dynamic> json) {
    final modeRaw = (json['input_mode'] as String?) ?? 'unit';
    return ParsedInvoiceLineDto(
      rawName: (json['raw_name'] as String?) ?? '',
      matchedProductId: json['matched_product_id'] as String?,
      matchedProductName: json['matched_product_name'] as String?,
      matchedUnitType: json['matched_unit_type'] as String?,
      matchedPackageName: json['matched_package_name'] as String?,
      matchedPackageQty:
          json['matched_package_qty'] == null
              ? null
              : Decimal.parse(json['matched_package_qty'].toString()),
      matchedSellingPrice:
          json['matched_selling_price'] == null
              ? null
              : Decimal.parse(json['matched_selling_price'].toString()),
      matchedCostPrice:
          json['matched_cost_price'] == null
              ? null
              : Decimal.parse(json['matched_cost_price'].toString()),
      packageSize:
          json['package_size'] == null
              ? null
              : Decimal.parse(json['package_size'].toString()),
      inputMode:
          modeRaw == 'package'
              ? ReceiptInputMode.package
              : ReceiptInputMode.unit,
      inputQty: Decimal.parse(json['input_qty'].toString()),
      inputCost: Decimal.parse(json['input_cost'].toString()),
      lineTotal: Decimal.parse(json['line_total'].toString()),
      confidence: (json['confidence'] as String?) ?? 'medium',
      warning: json['warning'] as String?,
    );
  }
}

class ParsedInvoiceDto {
  const ParsedInvoiceDto({
    this.supplierNote,
    this.invoiceDate,
    this.extractedGrandTotal,
    required this.computedGrandTotal,
    this.warnings = const <String>[],
    required this.items,
  });

  final String? supplierNote;
  final String? invoiceDate;
  final Decimal? extractedGrandTotal;
  final Decimal computedGrandTotal;
  final List<String> warnings;
  final List<ParsedInvoiceLineDto> items;

  factory ParsedInvoiceDto.fromJson(Map<String, dynamic> json) {
    final rawWarnings = (json['warnings'] as List<dynamic>?) ?? const [];
    final rawItems = (json['items'] as List<dynamic>?) ?? const [];
    return ParsedInvoiceDto(
      supplierNote: json['supplier_note'] as String?,
      invoiceDate: json['invoice_date'] as String?,
      extractedGrandTotal:
          json['extracted_grand_total'] == null
              ? null
              : Decimal.parse(json['extracted_grand_total'].toString()),
      computedGrandTotal: Decimal.parse(
        json['computed_grand_total'].toString(),
      ),
      warnings: rawWarnings.map((w) => w.toString()).toList(growable: false),
      items: rawItems
          .map(
            (item) => ParsedInvoiceLineDto.fromJson(
              item as Map<String, dynamic>,
            ),
          )
          .toList(growable: false),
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

  Future<ParsedInvoiceDto> parseInvoiceImage({
    required Uint8List bytes,
    required String filename,
    required String mimeType,
  }) async {
    try {
      final formData = FormData.fromMap(<String, dynamic>{
        'file': MultipartFile.fromBytes(
          bytes,
          filename: filename,
          contentType: DioMediaType.parse(mimeType),
        ),
      });
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/inventory/receipts/parse-invoice',
        data: formData,
        options: Options(
          contentType: Headers.multipartFormDataContentType,
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 60),
        ),
      );
      return ParsedInvoiceDto.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
