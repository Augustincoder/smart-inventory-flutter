import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/decimal_input_formatter.dart';
import '../../../../core/utils/decimal_utils.dart';
import '../../domain/unit_presets.dart';

/// The one place where "qadoq (blok/qop/kanistra) ⇄ dona/kg/litr" is defined.
///
/// The product form and every quick-create sheet inside stock receipt use this
/// widget, so a product created in a hurry at the bazaar gets the same
/// `package_name` / `package_qty` model as one created from the catalog:
///
/// * an explicit "qadoqda keladi" switch — no package is the default,
/// * presets for the current unit (`Blok (6 dona)`, `Qop (50 kg)`...),
/// * a free package name and "1 `<qadoq>` ichida necha `<dona>`?" field,
/// * a live `1 blok = 6 dona` summary before saving.
class PackageEditor extends StatefulWidget {
  const PackageEditor({
    required this.unitType,
    required this.hasPackage,
    required this.onHasPackageChanged,
    required this.nameController,
    required this.qtyController,
    this.onChanged,
    super.key,
  });

  final String unitType;
  final bool hasPackage;
  final ValueChanged<bool> onHasPackageChanged;
  final TextEditingController nameController;
  final TextEditingController qtyController;

  /// Fired after every edit (switch, preset, typing) so owners can rebuild
  /// their own previews and persist drafts.
  final VoidCallback? onChanged;

  @override
  State<PackageEditor> createState() => _PackageEditorState();
}

class _PackageEditorState extends State<PackageEditor> {
  @override
  void initState() {
    super.initState();
    widget.nameController.addListener(_handleTextChange);
    widget.qtyController.addListener(_handleTextChange);
  }

  @override
  void didUpdateWidget(covariant PackageEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.nameController != widget.nameController) {
      oldWidget.nameController.removeListener(_handleTextChange);
      widget.nameController.addListener(_handleTextChange);
    }
    if (oldWidget.qtyController != widget.qtyController) {
      oldWidget.qtyController.removeListener(_handleTextChange);
      widget.qtyController.addListener(_handleTextChange);
    }
  }

  @override
  void dispose() {
    widget.nameController.removeListener(_handleTextChange);
    widget.qtyController.removeListener(_handleTextChange);
    super.dispose();
  }

  void _handleTextChange() {
    if (!mounted) return;
    setState(() {});
    widget.onChanged?.call();
  }

  void _onToggle(bool value) {
    if (value) {
      final current = widget.qtyController.text.trim();
      if (current.isEmpty || current == '1') widget.qtyController.clear();
    }
    widget.onHasPackageChanged(value);
    widget.onChanged?.call();
  }

  void _applyPreset(PackagePreset preset) {
    widget.nameController.text = preset.name;
    widget.qtyController.text = DecimalUtils.formatQty(preset.qty);
  }

  @override
  Widget build(BuildContext context) {
    final spec = UnitSpec.forType(widget.unitType);
    final parsedQty = DecimalUtils.tryParse(widget.qtyController.text);
    final typedName = widget.nameController.text.trim();
    final packName = typedName.isEmpty ? spec.defaultPackageName : typedName;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: widget.hasPackage,
          onChanged: _onToggle,
          title: Text(
            spec.packageToggleTitle,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (widget.hasPackage) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final preset in spec.presets)
                ChoiceChip(
                  label: Text(preset.chipLabel(spec.shortLabel)),
                  selected:
                      typedName.toLowerCase() == preset.name.toLowerCase() &&
                      parsedQty == preset.qty,
                  onSelected: (_) => _applyPreset(preset),
                ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final nameField = TextFormField(
                controller: widget.nameController,
                decoration: InputDecoration(
                  labelText: 'Qadoq nomi',
                  hintText: spec.packageNameHint,
                ),
              );
              final qtyField = TextFormField(
                controller: widget.qtyController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [DecimalTextInputFormatter(decimalRange: 3)],
                decoration: InputDecoration(
                  labelText: spec.qtyInsideLabel(typedName),
                  hintText: '${spec.presets.first.qtyValue}',
                ),
              );
              if (constraints.maxWidth < 400) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    nameField,
                    const SizedBox(height: 10),
                    qtyField,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: nameField),
                  const SizedBox(width: 8),
                  Expanded(child: qtyField),
                ],
              );
            },
          ),
          if (parsedQty != null && parsedQty > Decimal.one) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: AppColors.emeraldBg,
                borderRadius: BorderRadius.circular(AppRadius.sm),
                border: Border.all(color: AppColors.emeraldBorder),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle_outline_rounded,
                    size: 16,
                    color: AppColors.emeraldInk,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '1 $packName = '
                      '${DecimalUtils.formatQty(parsedQty, unitType: widget.unitType)}',
                      style: AppTypography.tabular(
                        const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.emeraldInk,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }
}
