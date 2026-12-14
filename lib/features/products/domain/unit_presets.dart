import 'package:decimal/decimal.dart';

import '../../../core/utils/decimal_utils.dart';

class PackagePreset {
  const PackagePreset({required this.name, required this.qtyValue});

  final String name;
  final int qtyValue;

  Decimal get qty => Decimal.fromInt(qtyValue);

  String chipLabel(String shortLabel) {
    final cap = '${name[0].toUpperCase()}${name.substring(1)}';
    return '$cap ($qtyValue $shortLabel)';
  }
}

class UnitSpec {
  const UnitSpec({
    required this.unitType,
    required this.segmentLabel,
    required this.shortLabel,
    required this.descriptionUz,
    required this.packageToggleTitle,
    required this.packageNameHint,
    required this.defaultPackageName,
    required this.presets,
    required this.unitQuickStockChips,
  });

  final String unitType;
  final String segmentLabel;
  final String shortLabel;
  final String descriptionUz;
  final String packageToggleTitle;
  final String packageNameHint;
  final String defaultPackageName;
  final List<PackagePreset> presets;
  final List<int> unitQuickStockChips;

  String qtyInsideLabel(String? customPackName) {
    final trimmed = customPackName?.trim() ?? '';
    final pack = trimmed.isEmpty ? defaultPackageName : trimmed;
    if (unitType == 'pcs') {
      return '1 $pack ichida nechta dona?';
    }
    return '1 $pack ichida necha $shortLabel?';
  }

  static const UnitSpec pcs = UnitSpec(
    unitType: 'pcs',
    segmentLabel: 'Dona',
    shortLabel: 'dona',
    descriptionUz:
        "Mijozga donalab sotiladi (ichimlik, shokolad, sovun, butilkali yog', shampun, tuxum).",
    packageToggleTitle: 'Qadoqda keladi (blok, quti)',
    packageNameHint: 'blok, quti, lotok',
    defaultPackageName: 'blok',
    presets: [
      PackagePreset(name: 'blok', qtyValue: 6),
      PackagePreset(name: 'upakovka', qtyValue: 10),
      PackagePreset(name: 'blok', qtyValue: 12),
      PackagePreset(name: 'quti', qtyValue: 20),
      PackagePreset(name: 'karobka', qtyValue: 24),
      PackagePreset(name: 'lotok', qtyValue: 30),
    ],
    unitQuickStockChips: [1, 5, 10, 20],
  );

  static const UnitSpec kg = UnitSpec(
    unitType: 'kg',
    segmentLabel: 'Kg',
    shortLabel: 'kg',
    descriptionUz:
        'Tarozida tortib sotiladi (shakar, un, guruch, sabzavot, konfet, pechenye).',
    packageToggleTitle: 'Qop / yashikda keladi',
    packageNameHint: 'qop, setka, yashik, karobka',
    defaultPackageName: 'qop',
    presets: [
      PackagePreset(name: 'karobka', qtyValue: 5),
      PackagePreset(name: 'yashik', qtyValue: 10),
      PackagePreset(name: 'qop', qtyValue: 25),
      PackagePreset(name: 'setka', qtyValue: 30),
      PackagePreset(name: 'qop', qtyValue: 50),
    ],
    unitQuickStockChips: [1, 5, 10, 25],
  );

  static const UnitSpec liter = UnitSpec(
    unitType: 'l',
    segmentLabel: 'Litr',
    shortLabel: 'litr',
    descriptionUz:
        "Quyib o'lchab sotiladi (razlivnoy yog', sut, gel). Butilkali suv yoki yog' uchun 'Dona' tanlang!",
    packageToggleTitle: 'Kanistra / bidonda keladi',
    packageNameHint: 'kanistra, bidon, bochka',
    defaultPackageName: 'kanistra',
    presets: [
      PackagePreset(name: 'kanistra', qtyValue: 5),
      PackagePreset(name: 'bidon', qtyValue: 10),
      PackagePreset(name: 'kanistra', qtyValue: 20),
      PackagePreset(name: 'bochka', qtyValue: 50),
    ],
    unitQuickStockChips: [1, 5, 10, 20],
  );

  static UnitSpec forType(String unitType) {
    return switch (unitType) {
      'kg' => kg,
      'l' => liter,
      _ => pcs,
    };
  }

  static bool isPresetPackName(String raw) {
    final normalized = raw.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    for (final spec in [pcs, kg, liter]) {
      for (final p in spec.presets) {
        if (p.name.toLowerCase() == normalized) return true;
      }
    }
    return false;
  }
}

/// Packaging values ready for a create/update product request.
///
/// A product sold without a package keeps `qty = 1` and an empty `name`,
/// which is exactly what the API expects, so every screen writes the same
/// shape (`blok/qop ⇄ dona/kg`) no matter where the product was created.
class ResolvedPackage {
  const ResolvedPackage._({required this.qty, required this.name});

  final Decimal qty;
  final String name;

  bool get hasPackage => qty > Decimal.one;

  /// Returns `null` when a package was requested but its size is unusable
  /// (must be more than one base unit).
  static ResolvedPackage? resolve({
    required UnitSpec spec,
    required bool hasPackage,
    required String rawName,
    required String rawQty,
  }) {
    if (!hasPackage) {
      return ResolvedPackage._(qty: Decimal.one, name: '');
    }
    final parsed = DecimalUtils.tryParse(rawQty);
    if (parsed == null || parsed <= Decimal.one) return null;
    final name = rawName.trim();
    return ResolvedPackage._(
      qty: DecimalUtils.roundQty(parsed),
      name: name.isEmpty ? spec.defaultPackageName : name,
    );
  }
}
