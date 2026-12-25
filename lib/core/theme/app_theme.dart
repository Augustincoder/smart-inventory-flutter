import 'package:material_ui/material_ui.dart';

import 'app_tokens.dart';

/// Production Material 3 theme built from the "Warm Swiss Fintech Ledger" tokens.
abstract final class AppTheme {
  static TextTheme _buildTextTheme() {
    const h = AppTypography.headingFamily;
    const b = AppTypography.bodyFamily;

    return const TextTheme(
      displayLarge: TextStyle(
        fontFamily: h,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.0,
        color: AppColors.inkPrimary,
      ),
      displayMedium: TextStyle(
        fontFamily: h,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
        color: AppColors.inkPrimary,
      ),
      displaySmall: TextStyle(
        fontFamily: h,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.6,
        color: AppColors.inkPrimary,
      ),
      headlineLarge: TextStyle(
        fontFamily: h,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        color: AppColors.inkPrimary,
      ),
      headlineMedium: TextStyle(
        fontFamily: h,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.5,
        color: AppColors.inkPrimary,
      ),
      headlineSmall: TextStyle(
        fontFamily: h,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
        color: AppColors.inkPrimary,
      ),
      titleLarge: TextStyle(
        fontFamily: h,
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
        color: AppColors.inkPrimary,
      ),
      titleMedium: TextStyle(
        fontFamily: h,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.25,
        color: AppColors.inkPrimary,
      ),
      titleSmall: TextStyle(
        fontFamily: h,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        color: AppColors.inkPrimary,
      ),
      bodyLarge: TextStyle(
        fontFamily: b,
        fontSize: 15,
        fontWeight: FontWeight.w400,
        color: AppColors.inkPrimary,
      ),
      bodyMedium: TextStyle(
        fontFamily: b,
        fontSize: 14,
        fontWeight: FontWeight.w400,
        color: AppColors.inkPrimary,
      ),
      bodySmall: TextStyle(
        fontFamily: b,
        fontSize: 12,
        fontWeight: FontWeight.w400,
        color: AppColors.inkSecondary,
      ),
      labelLarge: TextStyle(
        fontFamily: h,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        color: AppColors.inkPrimary,
      ),
      labelMedium: TextStyle(
        fontFamily: b,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: AppColors.inkSecondary,
      ),
      labelSmall: TextStyle(
        fontFamily: b,
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: AppColors.inkMuted,
      ),
    );
  }

  static ThemeData light() {
    const colorScheme = ColorScheme.light(
      primary: AppColors.brandSlate,
      onPrimary: Colors.white,
      secondary: AppColors.emerald,
      onSecondary: Colors.white,
      surface: AppColors.surface,
      onSurface: AppColors.inkPrimary,
      onSurfaceVariant: AppColors.inkSecondary,
      error: AppColors.crimson,
      onError: Colors.white,
      outline: AppColors.border,
      outlineVariant: AppColors.borderStrong,
    );

    return ThemeData(
      useMaterial3: true,
      fontFamily: AppTypography.bodyFamily,
      textTheme: _buildTextTheme(),
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.canvas,
      dividerTheme: const DividerThemeData(
        color: AppColors.border,
        thickness: 0.5,
        space: 0.5,
      ),
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: AppColors.canvas,
        foregroundColor: AppColors.inkPrimary,
        surfaceTintColor: Colors.transparent,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        elevation: 0,
        backgroundColor: AppColors.surface,
        indicatorColor: Colors.transparent,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected ? AppColors.inkPrimary : AppColors.inkMuted,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: AppTypography.headingFamily,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? AppColors.inkPrimary : AppColors.inkMuted,
          );
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.emerald,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 50),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          textStyle: const TextStyle(
            fontFamily: AppTypography.headingFamily,
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.15,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.inkPrimary,
          backgroundColor: AppColors.surface,
          minimumSize: const Size(48, 48),
          side: const BorderSide(color: AppColors.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          textStyle: const TextStyle(
            fontFamily: AppTypography.headingFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.brandSlate,
          minimumSize: const Size(48, 48),
          textStyle: const TextStyle(
            fontFamily: AppTypography.headingFamily,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.selected)
                ? AppColors.brandSlate
                : AppColors.surfaceSubtle;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.selected)
                ? Colors.white
                : AppColors.inkSecondary;
          }),
          side: WidgetStateProperty.all(BorderSide.none),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.surface,
        selectedColor: AppColors.brandSlate,
        checkmarkColor: Colors.white,
        side: const BorderSide(color: AppColors.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        labelStyle: const TextStyle(
          fontFamily: AppTypography.bodyFamily,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: AppColors.inkSecondary,
        ),
        secondaryLabelStyle: const TextStyle(
          fontFamily: AppTypography.bodyFamily,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: Colors.white,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: AppColors.inkPrimary,
        unselectedLabelColor: AppColors.inkSecondary,
        indicatorColor: AppColors.brandSlate,
        indicatorSize: TabBarIndicatorSize.tab,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surfaceSubtle,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 13,
        ),
        labelStyle: const TextStyle(color: AppColors.inkSecondary),
        hintStyle: const TextStyle(color: AppColors.inkMuted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: const BorderSide(color: AppColors.brandSlate, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: const BorderSide(color: AppColors.crimson),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: const BorderSide(color: AppColors.crimson, width: 1.5),
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: AppColors.surface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: const BorderSide(color: AppColors.borderHairline),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        showDragHandle: true,
        dragHandleColor: AppColors.borderStrong,
        dragHandleSize: Size(36, 4),
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.sheet),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.inkPrimary,
        contentTextStyle: const TextStyle(
          fontFamily: AppTypography.bodyFamily,
          color: Colors.white,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
    );
  }
}
