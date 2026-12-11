import 'package:material_ui/material_ui.dart';

/// "Tashkent Modern Retail Ledger" design tokens (Industrial Slate + Stock Emerald).
abstract final class AppColors {
  static const Color canvas = Color(0xFFF4F6F8);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceSubtle = Color(0xFFF8FAFC);

  static const Color inkPrimary = Color(0xFF0F172A);
  static const Color inkSecondary = Color(0xFF475569);
  static const Color inkMuted = Color(0xFF64748B);

  static const Color border = Color(0xFFE2E8F0);
  static const Color borderStrong = Color(0xFFCBD5E1);

  static const Color brandSlate = Color(0xFF1E293B);

  static const Color emerald = Color(0xFF059669);
  static const Color emeraldBg = Color(0xFFECFDF5);
  static const Color emeraldBorder = Color(0xFFA7F3D0);
  static const Color emeraldInk = Color(0xFF065F46);

  static const Color amber = Color(0xFFD97706);
  static const Color amberBg = Color(0xFFFFFBEB);
  static const Color amberBorder = Color(0xFFFDE68A);
  static const Color amberInk = Color(0xFF92400E);

  static const Color crimson = Color(0xFFDC2626);
  static const Color crimsonBg = Color(0xFFFEF2F2);
  static const Color crimsonBorder = Color(0xFFFECACA);
  static const Color crimsonInk = Color(0xFF991B1B);

  static const Color infoBg = Color(0xFFEFF6FF);
  static const Color infoBorder = Color(0xFFBFDBFE);
  static const Color infoInk = Color(0xFF1E40AF);
}

abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
}

abstract final class AppRadius {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double pill = 999;
}

abstract final class AppMotion {
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration medium = Duration(milliseconds: 220);
  static const Curve easeOut = Cubic(0.23, 1, 0.32, 1);
}

abstract final class AppTypography {
  /// Applies tabular numerals so UZS amounts & quantities align vertically.
  static TextStyle tabular(TextStyle? base) {
    return (base ?? const TextStyle()).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }
}
