import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_inventory_app/features/products/domain/unit_presets.dart';
import 'package:smart_inventory_app/features/products/presentation/widgets/package_editor.dart';

void main() {
  group('ResolvedPackage.resolve', () {
    test('returns qty=1 and empty name when hasPackage is false', () {
      final resolved = ResolvedPackage.resolve(
        spec: UnitSpec.pcs,
        hasPackage: false,
        rawName: 'blok',
        rawQty: '6',
      );
      expect(resolved, isNotNull);
      expect(resolved!.qty, Decimal.one);
      expect(resolved.name, '');
      expect(resolved.hasPackage, isFalse);
    });

    test('returns null when hasPackage is true but qty <= 1', () {
      expect(
        ResolvedPackage.resolve(
          spec: UnitSpec.pcs,
          hasPackage: true,
          rawName: 'blok',
          rawQty: '1',
        ),
        isNull,
      );
      expect(
        ResolvedPackage.resolve(
          spec: UnitSpec.kg,
          hasPackage: true,
          rawName: 'qop',
          rawQty: '',
        ),
        isNull,
      );
    });

    test('uses unit default package name when custom name is blank', () {
      final resolved = ResolvedPackage.resolve(
        spec: UnitSpec.kg,
        hasPackage: true,
        rawName: '   ',
        rawQty: '50',
      );
      expect(resolved, isNotNull);
      expect(resolved!.name, 'qop');
      expect(resolved.qty, Decimal.fromInt(50));
      expect(resolved.hasPackage, isTrue);
    });
  });

  group('PackageEditor widget', () {
    testWidgets('toggles package presets and renders live unit summary', (
      tester,
    ) async {
      final nameCtrl = TextEditingController();
      final qtyCtrl = TextEditingController();
      addTearDown(nameCtrl.dispose);
      addTearDown(qtyCtrl.dispose);

      var unitType = 'pcs';
      var hasPackage = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return Column(
                  children: [
                    Row(
                      children: [
                        TextButton(
                          onPressed: () => setState(() => unitType = 'kg'),
                          child: const Text('SwitchKg'),
                        ),
                        TextButton(
                          onPressed: () => setState(() => unitType = 'l'),
                          child: const Text('SwitchL'),
                        ),
                      ],
                    ),
                    PackageEditor(
                      unitType: unitType,
                      hasPackage: hasPackage,
                      onHasPackageChanged:
                          (v) => setState(() => hasPackage = v),
                      nameController: nameCtrl,
                      qtyController: qtyCtrl,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );

      expect(find.text(UnitSpec.pcs.packageToggleTitle), findsOneWidget);

      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(find.text('Blok (6 dona)'), findsOneWidget);

      await tester.tap(find.text('Blok (6 dona)'));
      await tester.pump();
      expect(find.text('1 blok = 6 dona'), findsOneWidget);

      await tester.tap(find.text('SwitchKg'));
      await tester.pump();
      expect(find.text(UnitSpec.kg.packageToggleTitle), findsOneWidget);
      expect(find.text('Qop (50 kg)'), findsOneWidget);

      await tester.tap(find.text('SwitchL'));
      await tester.pump();
      expect(find.text(UnitSpec.liter.packageToggleTitle), findsOneWidget);
      expect(find.text('Kanistra (20 litr)'), findsOneWidget);
    });
  });
}
