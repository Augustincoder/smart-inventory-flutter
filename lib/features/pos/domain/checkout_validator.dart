import 'package:decimal/decimal.dart';

import '../../../core/utils/decimal_utils.dart';
import '../../auth/domain/user_model.dart';
import '../domain/pos_models.dart';

class SalePayment {
  const SalePayment({
    required this.method,
    required this.amount,
  });

  final PaymentType method;
  final Decimal amount;
}

class CheckoutValidationException implements Exception {
  const CheckoutValidationException(this.message);

  final String message;

  @override
  String toString() => 'CheckoutValidationException: $message';
}

/// Shared discount validation rules for UI & `PosController.completeSale` (`POS-09`).
abstract final class DiscountPolicy {
  static final Decimal cashierMaxUzs = Decimal.fromInt(10000);
  static final Decimal cashierMaxPercent = Decimal.fromInt(10);

  static String? validate({
    required Decimal subtotal,
    required Decimal discount,
    required UserRole? role,
  }) {
    final cleanSubtotal = DecimalUtils.roundMoney(subtotal);
    final cleanDiscount = DecimalUtils.roundMoney(discount);
    if (cleanDiscount < Decimal.zero) {
      return 'Chegirma manfiy bo\'lishi mumkin emas';
    }
    if (cleanDiscount == Decimal.zero) return null;
    if (cleanSubtotal <= Decimal.zero || cleanDiscount >= cleanSubtotal) {
      return 'Chegirma jami summadan kichik bo\'lishi kerak';
    }
    if (role == UserRole.cashier) {
      final exceedsPct =
          (cleanDiscount * Decimal.fromInt(100)) >
          (cleanSubtotal * cashierMaxPercent);
      if (cleanDiscount > cashierMaxUzs || exceedsPct) {
        return 'Sotuvchi uchun maks. chegirma: 10% va 10 000 so\'m';
      }
    }
    return null;
  }
}

/// Validates checkout discount, totals, and structured payment rows (`FIN-02`, `POS-09`).
abstract final class CheckoutValidator {
  static List<SalePayment> validateAndResolvePayments({
    required PaymentType paymentType,
    required Decimal subtotal,
    required Decimal discount,
    required UserRole? role,
    List<SalePayment>? mixedPayments,
  }) {
    final discError = DiscountPolicy.validate(
      subtotal: subtotal,
      discount: discount,
      role: role,
    );
    if (discError != null) {
      throw CheckoutValidationException(discError);
    }

    final finalTotal = DecimalUtils.roundMoney(subtotal - discount);
    if (finalTotal <= Decimal.zero) {
      throw const CheckoutValidationException(
        'To\'lov summasi 0 dan katta bo\'lishi kerak',
      );
    }

    if (paymentType == PaymentType.mixed) {
      if (mixedPayments == null || mixedPayments.length < 2) {
        throw const CheckoutValidationException(
          'Aralash to\'lov uchun kamida 2 ta to\'lov usulini kiriting',
        );
      }
      var sum = Decimal.zero;
      final seenMethods = <PaymentType>{};
      final normalized = <SalePayment>[];
      for (final p in mixedPayments) {
        if (p.method == PaymentType.mixed) {
          throw const CheckoutValidationException(
            'Aralash to\'lov satri noto\'g\'ri',
          );
        }
        if (!seenMethods.add(p.method)) {
          throw const CheckoutValidationException(
            'Har bir to\'lov usulini faqat bir marta tanlang',
          );
        }
        final amt = DecimalUtils.roundMoney(p.amount);
        if (amt <= Decimal.zero) {
          throw const CheckoutValidationException(
            'Har bir to\'lov summasi 0 dan katta bo\'lishi kerak',
          );
        }
        sum += amt;
        normalized.add(SalePayment(method: p.method, amount: amt));
      }
      if (DecimalUtils.roundMoney(sum) != finalTotal) {
        throw const CheckoutValidationException(
          'To\'lovlar yig\'indisi jami summaga teng bo\'lishi kerak',
        );
      }
      return normalized;
    }

    return <SalePayment>[
      SalePayment(method: paymentType, amount: finalTotal),
    ];
  }
}
