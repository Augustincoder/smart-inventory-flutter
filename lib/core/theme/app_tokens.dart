import 'package:material_ui/material_ui.dart';

/// "Warm Swiss Fintech Ledger" design tokens.
///
/// Synthesis of Fold/Family/Five Cents structural craft with warm stone paper
/// ground (`#F5F4F0`), warm obsidian (`#141413`), and deep forest emerald (`#0F5D46`).
abstract final class AppColors {
  static const Color canvas = Color(0xFFF5F4F0);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceSubtle = Color(0xFFEFEEE9);
  static const Color surfaceMuted = Color(0xFFE7E5DE);

  static const Color inkPrimary = Color(0xFF141413);
  static const Color inkSecondary = Color(0xFF575650);
  static const Color inkMuted = Color(0xFF66655E);

  static const Color inkOnDarkMuted = Color(0xFFA8A7A0);
  static const Color inkOnDarkSubtle = Color(0xFFD6D5CE);

  static const Color border = Color(0xFFE6E4DC);
  static const Color borderStrong = Color(0xFFD3D0C6);
  static const Color borderHairline = Color(0x0D141413);

  static const Color brandSlate = Color(0xFF1C1C1A);

  static const Color emerald = Color(0xFF0F5D46);
  static const Color emeraldBright = Color(0xFF168362);
  static const Color emeraldBg = Color(0xFFECF6F2);
  static const Color emeraldBorder = Color(0xFFBCE2D4);
  static const Color emeraldInk = Color(0xFF0B4635);

  static const Color amber = Color(0xFFB45309);
  static const Color amberBg = Color(0xFFFEF7EC);
  static const Color amberBorder = Color(0xFFF5D8A8);
  static const Color amberInk = Color(0xFF853C08);

  static const Color crimson = Color(0xFFB42318);
  static const Color crimsonBg = Color(0xFFFDF2F1);
  static const Color crimsonBorder = Color(0xFFF6C7C2);
  static const Color crimsonInk = Color(0xFF8E1B12);

  static const Color infoBg = Color(0xFFF1F4F9);
  static const Color infoBorder = Color(0xFFD5DFEE);
  static const Color infoInk = Color(0xFF1E3A6D);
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
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 20;
  static const double sheet = 28;
  static const double pill = 999;
}

abstract final class AppShadows {
  static const List<BoxShadow> card = [
    BoxShadow(
      color: Color(0x0A141413),
      blurRadius: 12,
      offset: Offset(0, 2),
    ),
    BoxShadow(
      color: Color(0x05141413),
      blurRadius: 2,
      offset: Offset(0, 1),
    ),
  ];

  static const List<BoxShadow> floatingSheet = [
    BoxShadow(
      color: Color(0x1F141413),
      blurRadius: 28,
      offset: Offset(0, 10),
    ),
  ];

  static const List<BoxShadow> subtlePill = [
    BoxShadow(
      color: Color(0x0D141413),
      blurRadius: 4,
      offset: Offset(0, 1),
    ),
  ];
}

abstract final class AppMotion {
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration medium = Duration(milliseconds: 220);
  static const Curve easeOut = Cubic(0.22, 1, 0.36, 1);
}

abstract final class AppTypography {
  static const String headingFamily = 'PlusJakartaSans';
  static const String bodyFamily = 'Inter';

  /// Applies [Inter] tabular numerals so UZS amounts & quantities align vertically.
  static TextStyle tabular(TextStyle? base) {
    return (base ?? const TextStyle()).copyWith(
      fontFamily: bodyFamily,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  /// Display figure style in [PlusJakartaSans] with tabular numerals & tight tracking.
  static TextStyle displayFigure(
    double size, {
    Color color = AppColors.inkPrimary,
    FontWeight weight = FontWeight.w600,
  }) {
    return TextStyle(
      fontFamily: headingFamily,
      fontSize: size,
      fontWeight: weight,
      color: color,
      letterSpacing: -0.03 * size,
      height: 1.12,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }
}
