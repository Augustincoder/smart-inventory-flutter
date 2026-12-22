import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/dio_client.dart';
import '../../core/utils/decimal_utils.dart';

final financeApiProvider = Provider<FinanceApi>((ref) {
  return FinanceApi(ref.watch(dioProvider));
});

Decimal _reqMoney(Object? raw, String field) =>
    DecimalUtils.parseRequiredMoney(raw, field);

Decimal _reqDec(Object? raw, String field) =>
    DecimalUtils.parseRequiredDecimal(raw, field);

class DebtCustomerDto {
  DebtCustomerDto({
    required this.id,
    required this.fullName,
    this.phone,
    this.note,
    required this.currentBalance,
    this.dueDate,
    this.creditLimit,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String fullName;
  final String? phone;
  final String? note;
  final Decimal currentBalance;
  final DateTime? dueDate;
  final Decimal? creditLimit;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory DebtCustomerDto.fromJson(Map<String, dynamic> json) {
    final rawDue = json['due_date'] as String?;
    return DebtCustomerDto(
      id: json['id'] as String,
      fullName: json['full_name'] as String,
      phone: json['phone'] as String?,
      note: json['note'] as String?,
      currentBalance: _reqMoney(json['current_balance'], 'current_balance'),
      dueDate: rawDue == null || rawDue.isEmpty ? null : DateTime.tryParse(rawDue),
      creditLimit: DecimalUtils.parseOptionalDecimal(
        json['credit_limit'],
        'credit_limit',
      ),
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }
}

class DebtCustomersListDto {
  DebtCustomersListDto({
    required this.customers,
    required this.totalReceivable,
    required this.debtorsCount,
  });

  final List<DebtCustomerDto> customers;
  final Decimal totalReceivable;
  final int debtorsCount;

  factory DebtCustomersListDto.fromJson(Map<String, dynamic> json) {
    final raw = json['customers'] as List<dynamic>? ?? const [];
    return DebtCustomersListDto(
      customers: raw
          .map((e) => DebtCustomerDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      totalReceivable: _reqMoney(json['total_receivable'], 'total_receivable'),
      debtorsCount: (json['debtors_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class DebtLedgerEntryDto {
  DebtLedgerEntryDto({
    required this.id,
    required this.customerId,
    required this.entryType,
    required this.amountDelta,
    required this.balanceAfter,
    this.paymentMethod,
    this.saleId,
    this.note,
    required this.occurredAt,
  });

  final String id;
  final String customerId;
  final String entryType;
  final Decimal amountDelta;
  final Decimal balanceAfter;
  final String? paymentMethod;
  final String? saleId;
  final String? note;
  final DateTime occurredAt;

  factory DebtLedgerEntryDto.fromJson(Map<String, dynamic> json) {
    return DebtLedgerEntryDto(
      id: json['id'] as String,
      customerId: json['customer_id'] as String,
      entryType: json['entry_type'] as String,
      amountDelta: _reqMoney(json['amount_delta'], 'amount_delta'),
      balanceAfter: _reqMoney(json['balance_after'], 'balance_after'),
      paymentMethod: json['payment_method'] as String?,
      saleId: json['sale_id'] as String?,
      note: json['note'] as String?,
      occurredAt: DateTime.parse(json['occurred_at'] as String),
    );
  }
}

class DebtCustomerDetailDto {
  DebtCustomerDetailDto({required this.customer, required this.entries});

  final DebtCustomerDto customer;
  final List<DebtLedgerEntryDto> entries;

  factory DebtCustomerDetailDto.fromJson(Map<String, dynamic> json) {
    final raw = json['entries'] as List<dynamic>? ?? const [];
    return DebtCustomerDetailDto(
      customer: DebtCustomerDto.fromJson(
        json['customer'] as Map<String, dynamic>,
      ),
      entries: raw
          .map((e) => DebtLedgerEntryDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
    );
  }
}

class StoreExpenseDto {
  StoreExpenseDto({
    required this.id,
    required this.category,
    required this.amount,
    required this.paymentType,
    this.note,
    required this.incurredAt,
  });

  final String id;
  final String category;
  final Decimal amount;
  final String paymentType;
  final String? note;
  final DateTime incurredAt;

  factory StoreExpenseDto.fromJson(Map<String, dynamic> json) {
    return StoreExpenseDto(
      id: json['id'] as String,
      category: json['category'] as String,
      amount: _reqMoney(json['amount'], 'amount'),
      paymentType: json['payment_type'] as String,
      note: json['note'] as String?,
      incurredAt: DateTime.parse(json['incurred_at'] as String),
    );
  }
}

class ExpensesListDto {
  ExpensesListDto({required this.items, required this.totalAmount});

  final List<StoreExpenseDto> items;
  final Decimal totalAmount;

  factory ExpensesListDto.fromJson(Map<String, dynamic> json) {
    final raw = json['items'] as List<dynamic>? ?? const [];
    return ExpensesListDto(
      items: raw
          .map((e) => StoreExpenseDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      totalAmount: _reqMoney(json['total_amount'], 'total_amount'),
    );
  }
}

class CashClosurePreviewDto {
  CashClosurePreviewDto({
    required this.targetDate,
    required this.suggestedOpeningCash,
    required this.cashSales,
    required this.debtCashCollected,
    required this.cashExpenses,
    required this.expectedCashWithoutOpening,
    required this.cardSales,
    required this.debtSales,
    required this.alreadyClosed,
  });

  final DateTime targetDate;
  final Decimal suggestedOpeningCash;
  final Decimal cashSales;
  final Decimal debtCashCollected;
  final Decimal cashExpenses;
  final Decimal expectedCashWithoutOpening;
  final Decimal cardSales;
  final Decimal debtSales;
  final bool alreadyClosed;

  factory CashClosurePreviewDto.fromJson(Map<String, dynamic> json) {
    return CashClosurePreviewDto(
      targetDate: DateTime.parse(json['target_date'] as String),
      suggestedOpeningCash: _reqMoney(
        json['suggested_opening_cash'],
        'suggested_opening_cash',
      ),
      cashSales: _reqMoney(json['cash_sales'], 'cash_sales'),
      debtCashCollected: _reqMoney(
        json['debt_cash_collected'],
        'debt_cash_collected',
      ),
      cashExpenses: _reqMoney(json['cash_expenses'], 'cash_expenses'),
      expectedCashWithoutOpening: _reqMoney(
        json['expected_cash_without_opening'],
        'expected_cash_without_opening',
      ),
      cardSales: _reqMoney(json['card_sales'], 'card_sales'),
      debtSales: _reqMoney(json['debt_sales'], 'debt_sales'),
      alreadyClosed: json['already_closed'] as bool? ?? false,
    );
  }
}

class CashClosureDto {
  CashClosureDto({
    required this.id,
    required this.closureDate,
    required this.openingCash,
    required this.cashSales,
    required this.debtCashCollected,
    required this.cashExpenses,
    required this.expectedCash,
    required this.actualCash,
    required this.difference,
    required this.cardSales,
    required this.debtSales,
    this.note,
    required this.closedAt,
  });

  final String id;
  final DateTime closureDate;
  final Decimal openingCash;
  final Decimal cashSales;
  final Decimal debtCashCollected;
  final Decimal cashExpenses;
  final Decimal expectedCash;
  final Decimal actualCash;
  final Decimal difference;
  final Decimal cardSales;
  final Decimal debtSales;
  final String? note;
  final DateTime closedAt;

  factory CashClosureDto.fromJson(Map<String, dynamic> json) {
    return CashClosureDto(
      id: json['id'] as String,
      closureDate: DateTime.parse(json['closure_date'] as String),
      openingCash: _reqMoney(json['opening_cash'], 'opening_cash'),
      cashSales: _reqMoney(json['cash_sales'], 'cash_sales'),
      debtCashCollected: _reqMoney(
        json['debt_cash_collected'],
        'debt_cash_collected',
      ),
      cashExpenses: _reqMoney(json['cash_expenses'], 'cash_expenses'),
      expectedCash: _reqMoney(json['expected_cash'], 'expected_cash'),
      actualCash: _reqMoney(json['actual_cash'], 'actual_cash'),
      difference: _reqMoney(json['difference'], 'difference'),
      cardSales: _reqMoney(json['card_sales'], 'card_sales'),
      debtSales: _reqMoney(json['debt_sales'], 'debt_sales'),
      note: json['note'] as String?,
      closedAt: DateTime.parse(json['closed_at'] as String),
    );
  }
}

class SupplierDebtReceiptDto {
  SupplierDebtReceiptDto({
    required this.receiptId,
    this.supplierNote,
    required this.totalCost,
    required this.paidAmount,
    required this.remainingDebt,
    required this.paymentStatus,
    required this.receivedAt,
  });

  final String receiptId;
  final String? supplierNote;
  final Decimal totalCost;
  final Decimal paidAmount;
  final Decimal remainingDebt;
  final String paymentStatus;
  final DateTime receivedAt;

  factory SupplierDebtReceiptDto.fromJson(Map<String, dynamic> json) {
    return SupplierDebtReceiptDto(
      receiptId: json['receipt_id'] as String,
      supplierNote: json['supplier_note'] as String?,
      totalCost: _reqMoney(json['total_cost'], 'total_cost'),
      paidAmount: _reqMoney(json['paid_amount'], 'paid_amount'),
      remainingDebt: _reqMoney(json['remaining_debt'], 'remaining_debt'),
      paymentStatus: json['payment_status'] as String,
      receivedAt: DateTime.parse(json['received_at'] as String),
    );
  }
}

class SupplierDebtsDto {
  SupplierDebtsDto({required this.items, required this.totalSupplierDebt});

  final List<SupplierDebtReceiptDto> items;
  final Decimal totalSupplierDebt;

  factory SupplierDebtsDto.fromJson(Map<String, dynamic> json) {
    final raw = json['items'] as List<dynamic>? ?? const [];
    return SupplierDebtsDto(
      items: raw
          .map(
            (e) => SupplierDebtReceiptDto.fromJson(e as Map<String, dynamic>),
          )
          .toList(growable: false),
      totalSupplierDebt: _reqMoney(
        json['total_supplier_debt'],
        'total_supplier_debt',
      ),
    );
  }
}

class ExpiringBatchDto {
  ExpiringBatchDto({
    required this.receiptItemId,
    required this.productId,
    required this.productName,
    required this.unitType,
    required this.currentStock,
    required this.batchQty,
    required this.expiryDate,
    required this.daysLeft,
    this.supplierNote,
  });

  final String receiptItemId;
  final String productId;
  final String productName;
  final String unitType;
  final Decimal currentStock;
  final Decimal batchQty;
  final DateTime expiryDate;
  final int daysLeft;
  final String? supplierNote;

  factory ExpiringBatchDto.fromJson(Map<String, dynamic> json) {
    return ExpiringBatchDto(
      receiptItemId: json['receipt_item_id'] as String,
      productId: json['product_id'] as String,
      productName: json['product_name'] as String,
      unitType: json['unit_type'] as String,
      currentStock: _reqDec(json['current_stock'], 'current_stock'),
      batchQty: _reqDec(json['batch_qty'], 'batch_qty'),
      expiryDate: DateTime.parse(json['expiry_date'] as String),
      daysLeft: (json['days_left'] as num).toInt(),
      supplierNote: json['supplier_note'] as String?,
    );
  }
}

class FinanceApi {
  FinanceApi(this._dio);

  final Dio _dio;

  String _fmtDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Future<DebtCustomersListDto> listDebtCustomers({
    String? search,
    bool onlyWithBalance = false,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/debts/customers',
        queryParameters: <String, dynamic>{
          if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
          'only_with_balance': onlyWithBalance,
        },
      );
      return DebtCustomersListDto.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<DebtCustomerDto> createDebtCustomer({
    required String fullName,
    String? phone,
    String? note,
    Decimal? openingBalance,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/debts/customers',
        data: <String, dynamic>{
          'full_name': fullName.trim(),
          'phone': phone?.trim().isEmpty ?? true ? null : phone!.trim(),
          'note': note?.trim().isEmpty ?? true ? null : note!.trim(),
          if (openingBalance != null && openingBalance > Decimal.zero)
            'opening_balance': DecimalUtils.toApiMoneyString(openingBalance),
        },
      );
      return DebtCustomerDto.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<DebtCustomerDetailDto> getDebtCustomerDetail(String customerId) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/debts/customers/$customerId',
      );
      return DebtCustomerDetailDto.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<DebtCustomerDto> payDebt({
    required String customerId,
    required String idempotencyKey,
    required Decimal amount,
    required String paymentMethod,
    String? note,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/debts/customers/$customerId/pay',
        data: <String, dynamic>{
          'idempotency_key': idempotencyKey,
          'amount': DecimalUtils.toApiMoneyString(amount),
          'payment_method': paymentMethod,
          'note': note?.trim().isEmpty ?? true ? null : note!.trim(),
        },
      );
      return DebtCustomerDto.fromJson(
        response.data!['customer'] as Map<String, dynamic>,
      );
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<ExpensesListDto> listExpenses({
    DateTime? dateFrom,
    DateTime? dateTo,
    String? category,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/finance/expenses',
        queryParameters: <String, dynamic>{
          if (dateFrom != null) 'date_from': _fmtDate(dateFrom),
          if (dateTo != null) 'date_to': _fmtDate(dateTo),
          'category': ?category,
        },
      );
      return ExpensesListDto.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<StoreExpenseDto> createExpense({
    required String category,
    required Decimal amount,
    required String paymentType,
    String? note,
    String? idempotencyKey,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/finance/expenses',
        data: <String, dynamic>{
          'category': category,
          'amount': DecimalUtils.toApiMoneyString(amount),
          'payment_type': paymentType,
          'note': note?.trim().isEmpty ?? true ? null : note!.trim(),
        },
        options: idempotencyKey != null && idempotencyKey.isNotEmpty
            ? Options(headers: <String, dynamic>{'Idempotency-Key': idempotencyKey})
            : null,
      );
      return StoreExpenseDto.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> deleteExpense(String expenseId) async {
    try {
      await _dio.delete<void>('/api/v1/finance/expenses/$expenseId');
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<CashClosurePreviewDto> getCashClosurePreview({
    DateTime? targetDate,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/finance/closures/preview',
        queryParameters: <String, dynamic>{
          if (targetDate != null) 'target_date': _fmtDate(targetDate),
        },
      );
      return CashClosurePreviewDto.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<CashClosureDto> createCashClosure({
    DateTime? closureDate,
    required Decimal openingCash,
    required Decimal actualCash,
    String? note,
    String? idempotencyKey,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/finance/closures',
        data: <String, dynamic>{
          if (closureDate != null) 'closure_date': _fmtDate(closureDate),
          'opening_cash': DecimalUtils.toApiMoneyString(openingCash),
          'actual_cash': DecimalUtils.toApiMoneyString(actualCash),
          'note': note?.trim().isEmpty ?? true ? null : note!.trim(),
        },
        options: idempotencyKey != null && idempotencyKey.isNotEmpty
            ? Options(headers: <String, dynamic>{'Idempotency-Key': idempotencyKey})
            : null,
      );
      return CashClosureDto.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<List<CashClosureDto>> listCashClosures() async {
    try {
      final response = await _dio.get<List<dynamic>>('/api/v1/finance/closures');
      return (response.data ?? const [])
          .map((e) => CashClosureDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<SupplierDebtsDto> getSupplierDebts() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/inventory/suppliers/debts',
      );
      return SupplierDebtsDto.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> paySupplierReceipt({
    required String receiptId,
    required Decimal amount,
    String? idempotencyKey,
  }) async {
    try {
      await _dio.post<Map<String, dynamic>>(
        '/api/v1/inventory/receipts/$receiptId/pay',
        data: <String, dynamic>{
          'amount': DecimalUtils.toApiMoneyString(amount),
        },
        options: idempotencyKey != null && idempotencyKey.isNotEmpty
            ? Options(headers: <String, dynamic>{'Idempotency-Key': idempotencyKey})
            : null,
      );
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<List<ExpiringBatchDto>> getExpiringBatches({int days = 14}) async {
    try {
      final response = await _dio.get<List<dynamic>>(
        '/api/v1/inventory/expiring',
        queryParameters: <String, dynamic>{'days': days},
      );
      return (response.data ?? const [])
          .map((e) => ExpiringBatchDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
