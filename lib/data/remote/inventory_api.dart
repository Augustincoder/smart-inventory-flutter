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

Decimal _reqDec(Object? raw, String field) =>
    DecimalUtils.parseRequiredDecimal(raw, field);

Decimal _decOrDefault(Object? raw, String field, [String fallback = '0']) =>
    DecimalUtils.parseDecimalOrDefault(raw, field, defaultValue: fallback);

Decimal? _decOrNull(Object? raw, String field) =>
    DecimalUtils.parseOptionalDecimal(raw, field);

class AdjustmentResponseDto {
  const AdjustmentResponseDto({
    required this.status,
    required this.currentStock,
  });

  final String status;
  final Decimal currentStock;

  factory AdjustmentResponseDto.fromJson(Map<String, dynamic> json) {
    return AdjustmentResponseDto(
      status: (json['status'] as String?) ?? 'ok',
      currentStock: _reqDec(json['current_stock'], 'current_stock'),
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
    this.hasInvalidQuantity = false,
    this.hasInvalidCost = false,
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
  final bool hasInvalidQuantity;
  final bool hasInvalidCost;

  factory ParsedInvoiceLineDto.fromJson(Map<String, dynamic> json) {
    final modeRaw = (json['input_mode'] as String?) ?? 'unit';
    final rawQty = DecimalUtils.tryParse(json['input_qty']?.toString());
    final rawCost = DecimalUtils.tryParse(json['input_cost']?.toString());
    final invalidQty = rawQty == null || rawQty <= Decimal.zero;
    final invalidCost = rawCost == null || rawCost < Decimal.zero;
    final warnings = <String>[
      if ((json['warning'] as String?)?.trim().isNotEmpty == true)
        (json['warning'] as String).trim(),
      if (invalidQty) "Miqdor aniq o'qilmadi — qo'lda tekshiring",
      if (invalidCost) "Narx aniq o'qilmadi — qo'lda tekshiring",
    ];
    return ParsedInvoiceLineDto(
      rawName: (json['raw_name'] as String?) ?? '',
      matchedProductId: json['matched_product_id'] as String?,
      matchedProductName: json['matched_product_name'] as String?,
      matchedUnitType: json['matched_unit_type'] as String?,
      matchedPackageName: json['matched_package_name'] as String?,
      matchedPackageQty: _decOrNull(
        json['matched_package_qty'],
        'matched_package_qty',
      ),
      matchedSellingPrice: _decOrNull(
        json['matched_selling_price'],
        'matched_selling_price',
      ),
      matchedCostPrice: _decOrNull(
        json['matched_cost_price'],
        'matched_cost_price',
      ),
      packageSize: _decOrNull(json['package_size'], 'package_size'),
      inputMode:
          modeRaw == 'package'
              ? ReceiptInputMode.package
              : ReceiptInputMode.unit,
      inputQty: invalidQty ? Decimal.zero : rawQty,
      inputCost: invalidCost ? Decimal.zero : rawCost,
      lineTotal: _decOrDefault(json['line_total'], 'line_total'),
      confidence: (json['confidence'] as String?) ?? 'medium',
      warning: warnings.isEmpty ? null : warnings.join(' • '),
      hasInvalidQuantity: invalidQty,
      hasInvalidCost: invalidCost,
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
      extractedGrandTotal: _decOrNull(
        json['extracted_grand_total'],
        'extracted_grand_total',
      ),
      computedGrandTotal: _decOrDefault(
        json['computed_grand_total'],
        'computed_grand_total',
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
    Uint8List? bytes,
    String? imagePath,
    required String filename,
    required String mimeType,
  }) async {
    if (bytes == null && (imagePath == null || imagePath.isEmpty)) {
      throw ArgumentError('Either bytes or imagePath must be provided');
    }
    Future<FormData> buildFormData() async {
      final file =
          imagePath != null && imagePath.isNotEmpty
              ? await MultipartFile.fromFile(
                imagePath,
                filename: filename,
                contentType: DioMediaType.parse(mimeType),
              )
              : MultipartFile.fromBytes(
                bytes!,
                filename: filename,
                contentType: DioMediaType.parse(mimeType),
              );
      return FormData.fromMap(<String, dynamic>{'file': file});
    }

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/inventory/receipts/parse-invoice',
        data: await buildFormData(),
        options: Options(
          contentType: Headers.multipartFormDataContentType,
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 60),
          extra: <String, dynamic>{
            AuthQueuedInterceptor.retryDataFactoryExtra: buildFormData,
          },
        ),
      );
      return ParsedInvoiceDto.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
