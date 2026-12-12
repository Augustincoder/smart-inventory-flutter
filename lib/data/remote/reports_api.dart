import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/dio_client.dart';
import '../../core/utils/decimal_utils.dart';

final reportsApiProvider = Provider<ReportsApi>((ref) {
  return ReportsApi(ref.watch(dioProvider));
});

Decimal _parseDec(dynamic raw, [String fallback = '0']) {
  if (raw == null) return Decimal.parse(fallback);
  return Decimal.tryParse(raw.toString()) ?? Decimal.parse(fallback);
}

class ShoppingListItemDto {
  ShoppingListItemDto({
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
    this.categoryId,
    this.categoryName,
    Decimal? sellingPrice,
    this.urgency = 'normal',
    this.reason = '',
    this.abcClass = 'C',
    this.packageEstimatedCost,
    Decimal? expectedProfit,
    this.stockoutDays = 0,
    this.withinBudget = true,
  }) : sellingPrice = sellingPrice ?? Decimal.zero,
       expectedProfit = expectedProfit ?? Decimal.zero;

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
  final String? categoryId;
  final String? categoryName;
  final Decimal sellingPrice;
  final String urgency;
  final String reason;
  final String abcClass;
  final Decimal? packageEstimatedCost;
  final Decimal expectedProfit;
  final int stockoutDays;
  final bool withinBudget;

  factory ShoppingListItemDto.fromJson(Map<String, dynamic> json) {
    return ShoppingListItemDto(
      productId: json['product_id'] as String,
      name: json['name'] as String,
      unitType: json['unit_type'] as String,
      packageName: json['package_name'] as String?,
      packageQty: _parseDec(json['package_qty'], '1'),
      currentStock: _parseDec(json['current_stock']),
      minStock: _parseDec(json['min_stock']),
      avgDailySales: _parseDec(json['avg_daily_sales']),
      daysOfStock:
          json['days_of_stock'] == null
              ? null
              : _parseDec(json['days_of_stock']),
      targetStock: _parseDec(json['target_stock']),
      recommendedQty: _parseDec(json['recommended_qty']),
      recommendedPackages: (json['recommended_packages'] as num?)?.toInt(),
      costPrice: _parseDec(json['cost_price']),
      estimatedCost: _parseDec(json['estimated_cost']),
      categoryId: json['category_id'] as String?,
      categoryName: json['category_name'] as String?,
      sellingPrice: _parseDec(json['selling_price']),
      urgency: (json['urgency'] as String?) ?? 'normal',
      reason: (json['reason'] as String?) ?? '',
      abcClass: (json['abc_class'] as String?) ?? 'C',
      packageEstimatedCost:
          json['package_estimated_cost'] == null
              ? null
              : _parseDec(json['package_estimated_cost']),
      expectedProfit: _parseDec(json['expected_profit']),
      stockoutDays: (json['stockout_days'] as num?)?.toInt() ?? 0,
      withinBudget: json['within_budget'] as bool? ?? true,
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
      'category_id': categoryId,
      'category_name': categoryName,
      'selling_price': DecimalUtils.toApiMoneyString(sellingPrice),
      'urgency': urgency,
      'reason': reason,
      'abc_class': abcClass,
      'package_estimated_cost':
          packageEstimatedCost == null
              ? null
              : DecimalUtils.toApiMoneyString(packageEstimatedCost!),
      'expected_profit': DecimalUtils.toApiMoneyString(expectedProfit),
      'stockout_days': stockoutDays,
      'within_budget': withinBudget,
    };
  }
}

class ShoppingListResponseDto {
  ShoppingListResponseDto({
    required this.coverageDays,
    required this.lookbackDays,
    required this.items,
    required this.totalEstimatedBudget,
    this.urgentCount = 0,
    Decimal? urgentEstimatedBudget,
    Decimal? totalPackageBudget,
    Decimal? totalExpectedProfit,
  }) : urgentEstimatedBudget = urgentEstimatedBudget ?? Decimal.zero,
       totalPackageBudget = totalPackageBudget ?? totalEstimatedBudget,
       totalExpectedProfit = totalExpectedProfit ?? Decimal.zero;

  final int coverageDays;
  final int lookbackDays;
  final List<ShoppingListItemDto> items;
  final Decimal totalEstimatedBudget;
  final int urgentCount;
  final Decimal urgentEstimatedBudget;
  final Decimal totalPackageBudget;
  final Decimal totalExpectedProfit;

  factory ShoppingListResponseDto.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>? ?? const [];
    final totalBudget = _parseDec(json['total_estimated_budget']);
    return ShoppingListResponseDto(
      coverageDays: (json['coverage_days'] as num).toInt(),
      lookbackDays: (json['lookback_days'] as num).toInt(),
      items: rawItems
          .map((e) => ShoppingListItemDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      totalEstimatedBudget: totalBudget,
      urgentCount: (json['urgent_count'] as num?)?.toInt() ?? 0,
      urgentEstimatedBudget: _parseDec(json['urgent_estimated_budget']),
      totalPackageBudget:
          json['total_package_budget'] == null
              ? totalBudget
              : _parseDec(json['total_package_budget']),
      totalExpectedProfit: _parseDec(json['total_expected_profit']),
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
      'urgent_count': urgentCount,
      'urgent_estimated_budget': DecimalUtils.toApiMoneyString(
        urgentEstimatedBudget,
      ),
      'total_package_budget': DecimalUtils.toApiMoneyString(
        totalPackageBudget,
      ),
      'total_expected_profit': DecimalUtils.toApiMoneyString(
        totalExpectedProfit,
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
      totalQtySold: _parseDec(json['total_qty_sold']),
      totalRevenue: _parseDec(json['total_revenue']),
      totalCost: _parseDec(json['total_cost']),
      grossProfit: _parseDec(json['gross_profit']),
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
      currentStock: _parseDec(json['current_stock']),
    );
  }
}

class DailyTrendPointDto {
  const DailyTrendPointDto({
    required this.dateIso,
    required this.label,
    required this.revenue,
    required this.profit,
    required this.salesCount,
  });

  final String dateIso;
  final String label;
  final Decimal revenue;
  final Decimal profit;
  final int salesCount;

  factory DailyTrendPointDto.fromJson(Map<String, dynamic> json) {
    return DailyTrendPointDto(
      dateIso: json['date_iso'] as String,
      label: json['label'] as String,
      revenue: _parseDec(json['revenue']),
      profit: _parseDec(json['profit']),
      salesCount: (json['sales_count'] as num).toInt(),
    );
  }
}

class HourlyActivityPointDto {
  const HourlyActivityPointDto({
    required this.hour,
    required this.revenue,
    required this.salesCount,
  });

  final int hour;
  final Decimal revenue;
  final int salesCount;

  factory HourlyActivityPointDto.fromJson(Map<String, dynamic> json) {
    return HourlyActivityPointDto(
      hour: (json['hour'] as num).toInt(),
      revenue: _parseDec(json['revenue']),
      salesCount: (json['sales_count'] as num).toInt(),
    );
  }
}

class CategoryPerformanceDto {
  const CategoryPerformanceDto({
    this.categoryId,
    required this.categoryName,
    required this.revenue,
    required this.cost,
    required this.profit,
    required this.marginPct,
    required this.sharePct,
    required this.itemsSold,
  });

  final String? categoryId;
  final String categoryName;
  final Decimal revenue;
  final Decimal cost;
  final Decimal profit;
  final Decimal marginPct;
  final Decimal sharePct;
  final Decimal itemsSold;

  factory CategoryPerformanceDto.fromJson(Map<String, dynamic> json) {
    return CategoryPerformanceDto(
      categoryId: json['category_id'] as String?,
      categoryName: json['category_name'] as String,
      revenue: _parseDec(json['revenue']),
      cost: _parseDec(json['cost']),
      profit: _parseDec(json['profit']),
      marginPct: _parseDec(json['margin_pct']),
      sharePct: _parseDec(json['share_pct']),
      itemsSold: _parseDec(json['items_sold']),
    );
  }
}

class CashierPerformanceDto {
  const CashierPerformanceDto({
    required this.cashierId,
    required this.cashierName,
    required this.salesCount,
    required this.revenue,
    required this.debtAmount,
  });

  final String cashierId;
  final String cashierName;
  final int salesCount;
  final Decimal revenue;
  final Decimal debtAmount;

  factory CashierPerformanceDto.fromJson(Map<String, dynamic> json) {
    return CashierPerformanceDto(
      cashierId: json['cashier_id'] as String,
      cashierName: json['cashier_name'] as String,
      salesCount: (json['sales_count'] as num).toInt(),
      revenue: _parseDec(json['revenue']),
      debtAmount: _parseDec(json['debt_amount']),
    );
  }
}

class DeadStockItemDto {
  const DeadStockItemDto({
    required this.productId,
    required this.name,
    required this.unitType,
    required this.currentStock,
    required this.costPrice,
    required this.tiedUpValue,
  });

  final String productId;
  final String name;
  final String unitType;
  final Decimal currentStock;
  final Decimal costPrice;
  final Decimal tiedUpValue;

  factory DeadStockItemDto.fromJson(Map<String, dynamic> json) {
    return DeadStockItemDto(
      productId: json['product_id'] as String,
      name: json['name'] as String,
      unitType: json['unit_type'] as String,
      currentStock: _parseDec(json['current_stock']),
      costPrice: _parseDec(json['cost_price']),
      tiedUpValue: _parseDec(json['tied_up_value']),
    );
  }
}

class BusinessInsightDto {
  const BusinessInsightDto({
    required this.tone,
    required this.title,
    required this.detail,
    this.actionRoute,
  });

  final String tone;
  final String title;
  final String detail;
  final String? actionRoute;

  factory BusinessInsightDto.fromJson(Map<String, dynamic> json) {
    return BusinessInsightDto(
      tone: json['tone'] as String,
      title: json['title'] as String,
      detail: json['detail'] as String,
      actionRoute: json['action_route'] as String?,
    );
  }
}

class SummaryReportResponseDto {
  SummaryReportResponseDto({
    required this.dateFrom,
    required this.dateTo,
    required this.totalRevenue,
    required this.totalCost,
    required this.grossProfit,
    required this.salesCount,
    required this.paymentBreakdown,
    required this.top10Products,
    required this.negativeStockProducts,
    Decimal? averageBasket,
    Decimal? grossMarginPct,
    Decimal? returnsTotal,
    Decimal? writeOffsCost,
    Decimal? netProfit,
    Decimal? previousRevenue,
    Decimal? previousProfit,
    this.previousSalesCount = 0,
    this.revenueChangePct,
    this.profitChangePct,
    this.dailySeries = const <DailyTrendPointDto>[],
    this.hourlySeries = const <HourlyActivityPointDto>[],
    this.categoryBreakdown = const <CategoryPerformanceDto>[],
    this.cashierBreakdown = const <CashierPerformanceDto>[],
    this.deadStockProducts = const <DeadStockItemDto>[],
    this.deadStockCount = 0,
    Decimal? deadStockTotalValue,
    Decimal? totalExpenses,
    Decimal? trueNetProfit,
    Decimal? totalReceivableDebt,
    Decimal? totalSupplierDebt,
    this.expiringSoonCount = 0,
    this.insights = const <BusinessInsightDto>[],
  }) : averageBasket = averageBasket ?? Decimal.zero,
       grossMarginPct = grossMarginPct ?? Decimal.zero,
       returnsTotal = returnsTotal ?? Decimal.zero,
       writeOffsCost = writeOffsCost ?? Decimal.zero,
       netProfit = netProfit ?? grossProfit,
       previousRevenue = previousRevenue ?? Decimal.zero,
       previousProfit = previousProfit ?? Decimal.zero,
       deadStockTotalValue = deadStockTotalValue ?? Decimal.zero,
       totalExpenses = totalExpenses ?? Decimal.zero,
       trueNetProfit = trueNetProfit ?? (netProfit ?? grossProfit),
       totalReceivableDebt = totalReceivableDebt ?? Decimal.zero,
       totalSupplierDebt = totalSupplierDebt ?? Decimal.zero;

  final DateTime dateFrom;
  final DateTime dateTo;
  final Decimal totalRevenue;
  final Decimal totalCost;
  final Decimal grossProfit;
  final int salesCount;
  final Map<String, Decimal> paymentBreakdown;
  final List<TopProductItemDto> top10Products;
  final List<NegativeStockItemDto> negativeStockProducts;
  final Decimal averageBasket;
  final Decimal grossMarginPct;
  final Decimal returnsTotal;
  final Decimal writeOffsCost;
  final Decimal netProfit;
  final Decimal previousRevenue;
  final Decimal previousProfit;
  final int previousSalesCount;
  final Decimal? revenueChangePct;
  final Decimal? profitChangePct;
  final List<DailyTrendPointDto> dailySeries;
  final List<HourlyActivityPointDto> hourlySeries;
  final List<CategoryPerformanceDto> categoryBreakdown;
  final List<CashierPerformanceDto> cashierBreakdown;
  final List<DeadStockItemDto> deadStockProducts;
  final int deadStockCount;
  final Decimal deadStockTotalValue;
  final Decimal totalExpenses;
  final Decimal trueNetProfit;
  final Decimal totalReceivableDebt;
  final Decimal totalSupplierDebt;
  final int expiringSoonCount;
  final List<BusinessInsightDto> insights;

  factory SummaryReportResponseDto.fromJson(Map<String, dynamic> json) {
    final rawBreakdown =
        json['payment_breakdown'] as Map<String, dynamic>? ?? const {};
    final breakdown = <String, Decimal>{
      for (final e in rawBreakdown.entries)
        e.key: _parseDec(e.value),
    };
    final rawTop = json['top_10_products'] as List<dynamic>? ?? const [];
    final rawNeg =
        json['negative_stock_products'] as List<dynamic>? ?? const [];
    final rawDaily = json['daily_series'] as List<dynamic>? ?? const [];
    final rawHourly = json['hourly_series'] as List<dynamic>? ?? const [];
    final rawCat = json['category_breakdown'] as List<dynamic>? ?? const [];
    final rawCashier = json['cashier_breakdown'] as List<dynamic>? ?? const [];
    final rawDead = json['dead_stock_products'] as List<dynamic>? ?? const [];
    final rawInsights = json['insights'] as List<dynamic>? ?? const [];

    final grossProfit = _parseDec(json['gross_profit']);

    return SummaryReportResponseDto(
      dateFrom: DateTime.parse(json['date_from'] as String),
      dateTo: DateTime.parse(json['date_to'] as String),
      totalRevenue: _parseDec(json['total_revenue']),
      totalCost: _parseDec(json['total_cost']),
      grossProfit: grossProfit,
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
      averageBasket: _parseDec(json['average_basket']),
      grossMarginPct: _parseDec(json['gross_margin_pct']),
      returnsTotal: _parseDec(json['returns_total']),
      writeOffsCost: _parseDec(json['write_offs_cost']),
      netProfit:
          json['net_profit'] == null
              ? grossProfit
              : _parseDec(json['net_profit']),
      previousRevenue: _parseDec(json['previous_revenue']),
      previousProfit: _parseDec(json['previous_profit']),
      previousSalesCount: (json['previous_sales_count'] as num?)?.toInt() ?? 0,
      revenueChangePct:
          json['revenue_change_pct'] == null
              ? null
              : _parseDec(json['revenue_change_pct']),
      profitChangePct:
          json['profit_change_pct'] == null
              ? null
              : _parseDec(json['profit_change_pct']),
      dailySeries: rawDaily
          .map((e) => DailyTrendPointDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      hourlySeries: rawHourly
          .map(
            (e) => HourlyActivityPointDto.fromJson(e as Map<String, dynamic>),
          )
          .toList(growable: false),
      categoryBreakdown: rawCat
          .map(
            (e) => CategoryPerformanceDto.fromJson(e as Map<String, dynamic>),
          )
          .toList(growable: false),
      cashierBreakdown: rawCashier
          .map((e) => CashierPerformanceDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      deadStockProducts: rawDead
          .map((e) => DeadStockItemDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      deadStockCount: (json['dead_stock_count'] as num?)?.toInt() ?? 0,
      deadStockTotalValue: _parseDec(json['dead_stock_total_value']),
      totalExpenses: _parseDec(json['total_expenses']),
      trueNetProfit:
          json['true_net_profit'] == null
              ? (json['net_profit'] == null
                  ? grossProfit
                  : _parseDec(json['net_profit']))
              : _parseDec(json['true_net_profit']),
      totalReceivableDebt: _parseDec(json['total_receivable_debt']),
      totalSupplierDebt: _parseDec(json['total_supplier_debt']),
      expiringSoonCount: (json['expiring_soon_count'] as num?)?.toInt() ?? 0,
      insights: rawInsights
          .map((e) => BusinessInsightDto.fromJson(e as Map<String, dynamic>))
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
    Decimal? maxBudget,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/reports/shopping-list',
        queryParameters: <String, dynamic>{
          'coverage_days': coverageDays,
          'lookback_days': lookbackDays,
          if (maxBudget != null && maxBudget > Decimal.zero)
            'max_budget': DecimalUtils.toApiMoneyString(maxBudget),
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
