import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_inventory_app/core/theme/app_theme.dart';
import 'package:smart_inventory_app/core/widgets/money_field.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: Padding(padding: const EdgeInsets.all(12), child: child),
    ),
  );
}

void main() {
  testWidgets('keeps the same height as a plain TextFormField', (tester) async {
    final moneyController = TextEditingController(text: '1 200 000');

    await tester.pumpWidget(
      _wrap(
        Column(
          children: [
            SizedBox(
              width: 150,
              child: MoneyField(
                controller: moneyController,
                labelText: "To'lov summasi",
                suffixText: "so'm",
              ),
            ),
            SizedBox(
              width: 150,
              child: TextFormField(
                initialValue: '1 200 000',
                decoration: const InputDecoration(
                  labelText: "To'lov summasi",
                  suffixText: "so'm",
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final moneyHeight = tester
        .getSize(
          find.descendant(
            of: find.byType(MoneyField),
            matching: find.byType(TextFormField),
          ),
        )
        .height;
    final plainHeight = tester.getSize(find.byType(TextFormField).last).height;

    expect(moneyHeight, plainHeight);
    expect(tester.takeException(), isNull);
  });

  testWidgets('preserves a caller-provided decoration suffix and border', (
    tester,
  ) async {
    final controller = TextEditingController();

    await tester.pumpWidget(
      _wrap(
        MoneyField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: "Qo'shimcha to'lov",
            suffixIcon: Icon(Icons.calculate_rounded),
            filled: false,
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.calculate_rounded), findsOneWidget);
    expect(find.text('+000'), findsOneWidget);
    expect(find.text("Qo'shimcha to'lov"), findsOneWidget);
  });

  testWidgets('+000 appends thousands and reports the new text', (
    tester,
  ) async {
    final controller = TextEditingController(text: '30');
    String? reported;

    await tester.pumpWidget(
      _wrap(
        MoneyField(
          controller: controller,
          labelText: 'Summa',
          onChanged: (value) => reported = value,
        ),
      ),
    );

    await tester.tap(find.text('+000'));
    await tester.pump();

    expect(controller.text, '30 000');
    expect(reported, '30 000');
  });

  testWidgets('hides the +000 helper when disabled', (tester) async {
    await tester.pumpWidget(
      _wrap(
        MoneyField(
          controller: TextEditingController(text: '30 000'),
          enabled: false,
        ),
      ),
    );

    expect(find.text('+000'), findsNothing);
  });

  testWidgets('formats typed digits into grouped thousands', (tester) async {
    final controller = TextEditingController();

    await tester.pumpWidget(
      _wrap(MoneyField(controller: controller, labelText: 'Narx')),
    );

    await tester.enterText(find.byType(TextFormField), '120000');
    await tester.pump();

    expect(controller.text, '120 000');
  });
}
