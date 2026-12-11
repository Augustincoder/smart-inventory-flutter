import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/dio_client.dart';
import '../../core/utils/decimal_utils.dart';

final reportsApiProvider = Provider<ReportsApi>((ref) {
  return ReportsApi(ref.watch(dioProvider));
});

class ShoppingListItemDto {
  const ShoppingListItemDto({
    required this.productId,
    required this.name,
    required this.unitType,
    this.packageName,
    required this.packageQty,
    required this.currentStock,
    required this.minStock,
    required this.avgDailySales,
    this.daysOfStock,
    required this.targetStock,
    required this.recommendedQty,
    this.recommendedPackages,
    required this.costPrice,
    required this.estimatedCost,
  });

  final String productId;
  final String name;
  final String unitType;
  final String? packageName;
  final Decimal packageQty;
  final Decimal currentStock;
  final Decimal minStock;
  final Decimal avgDailySales;
  final Decimal? daysOfStock;
  final Decimal targetStock;
  final Decimal recommendedQty;
  final int? recommendedPackages;
  final Decimal costPrice;
  final Decimal estimatedCost;

  factory ShoppingListItemDto.fromJson(Map<String, dynamic> json) {
    return ShoppingListItemDto(
      productId: json['product_id'] as String,
      name: json['name'] as String,
      unitType: json['unit_type'] as String,
      packageName: json['package_name'] as String?,
      packageQty: Decimal.parse(json['package_qty'].toString()),
      currentStock: Decimal.parse(json['current_stock'].toString()),
      minStock: Decimal.parse(json['min_stock'].toString()),
      avgDailySales: Decimal.parse(json['avg_daily_sales'].toString()),
      daysOfStock:
          json['days_of_stock'] == null
              ? null
              : Decimal.parse(json['days_of_stock'].toString()),
      targetStock: Decimal.parse(json['target_stock'].toString()),
      recommendedQty: Decimal.parse(json['recommended_qty'].toString()),
      recommendedPackages: (json['recommended_packages'] as num?)?.toInt(),
      costPrice: Decimal.parse(json['cost_price'].toString()),
      estimatedCost: Decimal.parse(json['estimated_cost'].toString()),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'product_id': productId,
      'name': name,
      'unit_type': unitType,
      'package_name': packageName,
      'package_qty': DecimalUtils.toApiQtyString(packageQty),
      'current_stock': DecimalUtils.toApiQtyString(currentStock),
      'min_stock': DecimalUtils.toApiQtyString(minStock),
      'avg_daily_sales': DecimalUtils.toApiQtyString(avgDailySales),
      'days_of_stock':
          daysOfStock == null
              ? null
              : DecimalUtils.toApiQtyString(daysOfStock!),
      'target_stock': DecimalUtils.toApiQtyString(targetStock),
      'recommended_qty': DecimalUtils.toApiQtyString(recommendedQty),
      'recommended_packages': recommendedPackages,
      'cost_price': DecimalUtils.toApiMoneyString(costPrice),
      'estimated_cost': DecimalUtils.toApiMoneyString(estimatedCost),
    };
  }
}

class ShoppingListResponseDto {
  const ShoppingListResponseDto({
    required this.coverageDays,
    required this.lookbackDays,
    required this.items,
    required this.totalEstimatedBudget,
  });

  final int coverageDays;
  final int lookbackDays;
  final List<ShoppingListItemDto> items;
  final Decimal totalEstimatedBudget;

  factory ShoppingListResponseDto.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>? ?? const [];
    return ShoppingListResponseDto(
      coverageDays: (json['coverage_days'] as num).toInt(),
      lookbackDays: (json['lookback_days'] as num).toInt(),
      items: rawItems
          .map((e) => ShoppingListItemDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      totalEstimatedBudget: Decimal.parse(
        json['total_estimated_budget'].toString(),
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'coverage_days': coverageDays,
      'lookback_days': lookbackDays,
      'items': items.map((e) => e.toJson()).toList(growable: false),
      'total_estimated_budget': DecimalUtils.toApiMoneyString(
        totalEstimatedBudget,
      ),
    };
  }
}

class TopProductItemDto {
  const TopProductItemDto({
    required this.productId,
    required this.name,
    required this.unitType,
    required this.totalQtySold,
    required this.totalRevenue,
    required this.totalCost,
    required this.grossProfit,
  });

  final String productId;
  final String name;
  final String unitType;
  final Decimal totalQtySold;
  final Decimal totalRevenue;
  final Decimal totalCost;
  final Decimal grossProfit;

  factory TopProductItemDto.fromJson(Map<String, dynamic> json) {
    return TopProductItemDto(
      productId: json['product_id'] as String,
      name: json['name'] as String,
      unitType: json['unit_type'] as String,
      totalQtySold: Decimal.parse(json['total_qty_sold'].toString()),
      totalRevenue: Decimal.parse(json['total_revenue'].toString()),
      totalCost: Decimal.parse(json['total_cost'].toString()),
      grossProfit: Decimal.parse(json['gross_profit'].toString()),
    );
  }
}

class NegativeStockItemDto {
  const NegativeStockItemDto({
    required this.productId,
    required this.name,
    required this.unitType,
    required this.currentStock,
  });

  final String productId;
  final String name;
  final String unitType;
  final Decimal currentStock;

  factory NegativeStockItemDto.fromJson(Map<String, dynamic> json) {
    return NegativeStockItemDto(
      productId: json['product_id'] as String,
      name: json['name'] as String,
      unitType: json['unit_type'] as String,
      currentStock: Decimal.parse(json['current_stock'].toString()),
    );
  }
}

class SummaryReportResponseDto {
  const SummaryReportResponseDto({
    required this.dateFrom,
    required this.dateTo,
    required this.totalRevenue,
    required this.totalCost,
    required this.grossProfit,
    required this.salesCount,
    required this.paymentBreakdown,
    required this.top10Products,
    required this.negativeStockProducts,
  });

  final DateTime dateFrom;
  final DateTime dateTo;
  final Decimal totalRevenue;
  final Decimal totalCost;
  final Decimal grossProfit;
  final int salesCount;
  final Map<String, Decimal> paymentBreakdown;
  final List<TopProductItemDto> top10Products;
  final List<NegativeStockItemDto> negativeStockProducts;

  factory SummaryReportResponseDto.fromJson(Map<String, dynamic> json) {
    final rawBreakdown =
        json['payment_breakdown'] as Map<String, dynamic>? ?? const {};
    final breakdown = <String, Decimal>{
      for (final e in rawBreakdown.entries)
        e.key: Decimal.parse(e.value.toString()),
    };
    final rawTop = json['top_10_products'] as List<dynamic>? ?? const [];
    final rawNeg =
        json['negative_stock_products'] as List<dynamic>? ?? const [];

    return SummaryReportResponseDto(
      dateFrom: DateTime.parse(json['date_from'] as String),
      dateTo: DateTime.parse(json['date_to'] as String),
      totalRevenue: Decimal.parse(json['total_revenue'].toString()),
      totalCost: Decimal.parse(json['total_cost'].toString()),
      grossProfit: Decimal.parse(json['gross_profit'].toString()),
      salesCount: (json['sales_count'] as num).toInt(),
      paymentBreakdown: breakdown,
      top10Products: rawTop
          .map((e) => TopProductItemDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      negativeStockProducts: rawNeg
          .map(
            (e) => NegativeStockItemDto.fromJson(e as Map<String, dynamic>),
          )
          .toList(growable: false),
    );
  }
}

class ReportsApi {
  ReportsApi(this._dio);

  final Dio _dio;

  Future<ShoppingListResponseDto> getShoppingList({
    int coverageDays = 7,
    int lookbackDays = 14,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/reports/shopping-list',
        queryParameters: <String, dynamic>{
          'coverage_days': coverageDays,
          'lookback_days': lookbackDays,
        },
      );
      return ShoppingListResponseDto.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<SummaryReportResponseDto> getSummary({
    required DateTime dateFrom,
    required DateTime dateTo,
  }) async {
    String fmtDate(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';

    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/reports/summary',
        queryParameters: <String, dynamic>{
          'date_from': fmtDate(dateFrom),
          'date_to': fmtDate(dateTo),
        },
      );
      return SummaryReportResponseDto.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
