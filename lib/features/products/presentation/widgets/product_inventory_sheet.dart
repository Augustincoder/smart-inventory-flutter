import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/network/failure_mapper.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/decimal_utils.dart';
import '../../../../core/utils/money_input_formatter.dart';
import '../../../../core/utils/package_calculator.dart';
import '../../../../core/widgets/app_ui_components.dart';
import '../../../../core/widgets/money_field.dart';
import '../../../../data/local/app_database.dart';
import '../../../../data/local/catalog_providers.dart';
import '../../../../data/local/daos/product_dao.dart';
import '../../../../data/remote/catalog_api.dart';
import '../../../../sync/sync_engine.dart';
import '../../domain/product_inventory_metrics.dart';
import '../../domain/unit_presets.dart';

/// Opens the business-first inventory hub sheet for an Owner catalog product.
///
/// Returns `true` when the selling price was updated so callers can react.
Future<bool?> showProductInventorySheet(
  BuildContext context, {
  required ProductWithEffectiveStock initialEntry,
  String? categoryName,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    builder: (_) => ProductInventorySheet(
      initialEntry: initialEntry,
      categoryName: categoryName,
    ),
  );
}

class ProductInventorySheet extends ConsumerStatefulWidget {
  const ProductInventorySheet({
    required this.initialEntry,
    this.categoryName,
    super.key,
  });

  final ProductWithEffectiveStock initialEntry;
  final String? categoryName;

  @override
  ConsumerState<ProductInventorySheet> createState() =>
      _ProductInventorySheetState();
}

class _ProductInventorySheetState extends ConsumerState<ProductInventorySheet> {
  late final TextEditingController _priceController;
  late Decimal _currentSellingPrice;
  late bool _currentIsQuickPick;
  int? _selectedMarkupPct;
  bool _savingPrice = false;
  bool _savingQuickPick = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final p = widget.initialEntry.product;
    _currentSellingPrice = p.sellingPrice;
    _currentIsQuickPick = p.isQuickPick;
    _priceController = TextEditingController(
      text: MoneyInputFormatter.format(
        DecimalUtils.toInputMoneyString(p.sellingPrice),
      ),
    );
  }

  @override
  void dispose() {
    _priceController.dispose();
    super.dispose();
  }

  void _applyMarkup(Decimal cost, int pct) {
    unawaited(HapticFeedback.selectionClick());
    final target = ProductInventoryMetrics.markupPrice(
      costPrice: cost,
      markupPercent: pct,
    );
    final formatted = MoneyInputFormatter.format(
      DecimalUtils.toInputMoneyString(target),
    );
    _priceController.value = TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
    setState(() {
      _selectedMarkupPct = pct;
      _errorText = null;
    });
  }

  ProductUpsertRequest _buildRequest(
    LocalProduct p, {
    required Decimal sellingPrice,
    required bool isQuickPick,
  }) {
    return ProductUpsertRequest(
      categoryId: p.categoryId,
      barcode: p.barcode ?? '',
      shortCode: p.shortCode ?? '',
      name: p.name,
      unitType: p.unitType,
      packageName: p.packageName ?? '',
      packageQty: p.packageQty,
      costPrice: p.costPrice ?? Decimal.zero,
      sellingPrice: sellingPrice,
      minStock: p.minStock,
      isQuickPick: isQuickPick,
    );
  }

  Future<void> _savePrice(LocalProduct p) async {
    final parsed = DecimalUtils.tryParse(_priceController.text);
    if (parsed == null || parsed <= Decimal.zero) {
      setState(() => _errorText = "Sotuv narxi 0 dan katta bo'lishi shart");
      return;
    }

    setState(() {
      _savingPrice = true;
      _errorText = null;
    });

    try {
      await ref
          .read(catalogApiProvider)
          .updateProduct(
            p.id,
            _buildRequest(
              p,
              sellingPrice: parsed,
              isQuickPick: _currentIsQuickPick,
            ),
          );
      _currentSellingPrice = parsed;
      unawaited(ref.read(syncEngineProvider.notifier).syncNow());
      unawaited(HapticFeedback.mediumImpact());
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop(true);
      messenger.showSnackBar(
        const SnackBar(content: Text('Sotuv narxi yangilandi!')),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorText = FailureMapper.toUserMessage(e);
          _savingPrice = false;
        });
      }
    }
  }

  Future<void> _toggleQuickPick(LocalProduct p, bool nextValue) async {
    if (_savingQuickPick) return;
    final previous = _currentIsQuickPick;
    setState(() {
      _currentIsQuickPick = nextValue;
      _savingQuickPick = true;
      _errorText = null;
    });

    try {
      await ref
          .read(catalogApiProvider)
          .updateProduct(
            p.id,
            _buildRequest(
              p,
              sellingPrice: _currentSellingPrice,
              isQuickPick: nextValue,
            ),
          );
      unawaited(ref.read(syncEngineProvider.notifier).syncNow());
      unawaited(HapticFeedback.selectionClick());
      if (!mounted) return;
      setState(() => _savingQuickPick = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nextValue
                ? 'Kassa tezkor tugmalariga qo\'shildi'
                : 'Tezkor tugmalardan olib tashlandi',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _currentIsQuickPick = previous;
        _savingQuickPick = false;
        _errorText = FailureMapper.toUserMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry =
        ref.watch(productByIdProvider(widget.initialEntry.product.id)).value ??
        widget.initialEntry;
    final p = entry.product;
    final effectiveStock = entry.effectiveStock;
    final cost = p.costPrice;
    final hasCost = cost != null && cost > Decimal.zero;
    final effectiveEntry = ProductWithEffectiveStock(
      product: p.copyWith(sellingPrice: _currentSellingPrice),
      effectiveStock: effectiveStock,
    );
    final metrics = ProductInventoryMetrics.forProduct(effectiveEntry);
    final unitShort = UnitSpec.forType(p.unitType).shortLabel;
    final stockTone = effectiveStock < Decimal.zero
        ? StatusTone.danger
        : (effectiveStock <= p.minStock
              ? StatusTone.warning
              : StatusTone.success);

    final metaParts = <String>[
      if (widget.categoryName != null && widget.categoryName!.trim().isNotEmpty)
        widget.categoryName!.trim(),
      if (p.barcode != null && p.barcode!.trim().isNotEmpty) p.barcode!.trim(),
      if (p.shortCode != null && p.shortCode!.trim().isNotEmpty)
        'PLU: ${p.shortCode!.trim()}',
    ];
    final packBreakdown = PackageCalculator.formatPackBreakdown(
      stock: effectiveStock,
      packageQty: p.packageQty,
      packageName: p.packageName,
      unitType: p.unitType,
    );
    final packInfoParts = <String>[
      if (p.packageQty > Decimal.one)
        '1 ${p.packageName?.trim().isNotEmpty == true ? p.packageName!.trim() : 'qadoq'} = ${DecimalUtils.formatQty(p.packageQty, unitType: p.unitType)}',
      ?packBreakdown,
    ];

    final parsedPrice = DecimalUtils.tryParse(_priceController.text);
    final canSavePrice =
        !_savingPrice &&
        parsedPrice != null &&
        parsedPrice > Decimal.zero &&
        parsedPrice != _currentSellingPrice;

    final maxHeight = MediaQuery.sizeOf(context).height * 0.90;
    final viewInsetBottom = MediaQuery.viewInsetsOf(context).bottom;

    final heroLabel = hasCost && effectiveStock > Decimal.zero
        ? 'Ombordagi qiymat (tannarx)'
        : (effectiveStock > Decimal.zero
              ? 'Sotuv qiymati (tannarxsiz)'
              : 'Ombor holati');
    final heroValue = hasCost && effectiveStock > Decimal.zero
        ? DecimalUtils.formatUzs(metrics.stockCostValue)
        : (effectiveStock > Decimal.zero
              ? DecimalUtils.formatUzs(metrics.stockRetailValue)
              : (effectiveStock < Decimal.zero
                    ? 'Manfiy qoldiq'
                    : 'Tugagan (0)'));

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + viewInsetBottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: AppColors.inkPrimary,
                              ),
                        ),
                        if (metaParts.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            metaParts.join(' • '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.inkSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusPill(
                    label: DecimalUtils.formatQty(
                      effectiveStock,
                      unitType: p.unitType,
                    ),
                    tone: stockTone,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.inkPrimary,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                heroLabel,
                                style: const TextStyle(
                                  color: Color(0xFF94A3B8),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  heroValue,
                                  style: AppTypography.tabular(
                                    const TextStyle(
                                      color: Colors.white,
                                      fontSize: 21,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (metrics.isLossPrice) ...[
                          const SizedBox(width: 8),
                          const StatusPill(
                            label: 'Zararda!',
                            tone: StatusTone.danger,
                          ),
                        ] else if (metrics.marginPct != null) ...[
                          const SizedBox(width: 8),
                          StatusPill(
                            label: '${metrics.marginPct}% marja',
                            tone: StatusTone.success,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(height: 1, color: const Color(0xFF334155)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _SnapshotStat(
                            label: 'Tannarx',
                            value: hasCost
                                ? DecimalUtils.formatUzs(cost)
                                : 'Kiritilmagan',
                          ),
                        ),
                        Expanded(
                          child: _SnapshotStat(
                            label: 'Sotuv narxi',
                            value: DecimalUtils.formatUzs(
                              _currentSellingPrice,
                            ),
                          ),
                        ),
                        Expanded(
                          child: _SnapshotStat(
                            label: effectiveStock > Decimal.zero
                                ? 'Sotuv qiymati'
                                : 'Min. zaxira',
                            value: effectiveStock > Decimal.zero
                                ? DecimalUtils.formatUzs(
                                    metrics.stockRetailValue,
                                  )
                                : DecimalUtils.formatQty(
                                    p.minStock,
                                    unitType: p.unitType,
                                  ),
                            alignEnd: true,
                          ),
                        ),
                      ],
                    ),
                    if (packInfoParts.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        packInfoParts.join(' • '),
                        style: AppTypography.tabular(
                          const TextStyle(
                            color: Color(0xFFCBD5E1),
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: _HubActionTile(
                      icon: Icons.move_to_inbox_outlined,
                      label: 'Kirim',
                      backgroundColor: AppColors.emeraldBg,
                      borderColor: AppColors.emeraldBorder,
                      iconColor: AppColors.emeraldInk,
                      textColor: AppColors.emeraldInk,
                      onTap: () {
                        Navigator.of(context).pop();
                        context.go('/owner/inventory/receipt?productId=${p.id}');
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _HubActionTile(
                      icon: Icons.fact_check_outlined,
                      label: 'Reviziya',
                      backgroundColor: AppColors.surface,
                      borderColor: AppColors.borderStrong,
                      iconColor: AppColors.brandSlate,
                      textColor: AppColors.inkPrimary,
                      onTap: () {
                        Navigator.of(context).pop();
                        context.go(
                          '/owner/inventory/stocktaking?productId=${p.id}',
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _HubActionTile(
                      icon: Icons.remove_circle_outline_rounded,
                      label: 'Chiqarish',
                      backgroundColor: AppColors.crimsonBg,
                      borderColor: AppColors.crimsonBorder,
                      iconColor: AppColors.crimson,
                      textColor: AppColors.crimsonInk,
                      onTap: () {
                        Navigator.of(context).pop();
                        context.go(
                          '/sales/write-off?productId=${p.id}&from=inventory',
                        );
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              AppSurfaceCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.sell_outlined,
                          size: 18,
                          color: AppColors.emerald,
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Narxni tez yangilash',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.inkPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    MoneyField(
                      controller: _priceController,
                      labelText: "Yangi sotuv narxi (so'm)",
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) {
                        if (canSavePrice) unawaited(_savePrice(p));
                      },
                      style: AppTypography.tabular(
                        const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onChanged: (_) => setState(() {
                        _selectedMarkupPct = null;
                        _errorText = null;
                      }),
                    ),
                    if (hasCost) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final pct in const [15, 20, 25, 30])
                            ChoiceChip(
                              showCheckmark: false,
                              label: Text('+$pct%'),
                              selected: _selectedMarkupPct == pct,
                              onSelected: (_) => _applyMarkup(cost, pct),
                            ),
                        ],
                      ),
                    ],
                    if (hasCost &&
                        parsedPrice != null &&
                        parsedPrice > Decimal.zero) ...[
                      const SizedBox(height: 10),
                      _LiveProfitBanner(
                        parsedPrice: parsedPrice,
                        cost: cost,
                        stock: effectiveStock,
                        unitShort: unitShort,
                      ),
                    ],
                    if (_errorText != null) ...[
                      const SizedBox(height: 10),
                      AppAlertBanner(
                        message: _errorText!,
                        tone: AppAlertTone.danger,
                      ),
                    ],
                    const SizedBox(height: 12),
                    TactilePress(
                      enabled: canSavePrice,
                      child: FilledButton.icon(
                        onPressed: canSavePrice
                            ? () => unawaited(_savePrice(p))
                            : null,
                        icon: _savingPrice
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.check_rounded, size: 18),
                        label: const Text('Narxni saqlash'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              AppSurfaceCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.bolt_rounded,
                      size: 20,
                      color: AppColors.emerald,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Kassada "Tezkor tugma"ga qo\'shish',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.inkPrimary,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Sotuvchi tez topishi uchun kassa bosh ekranida ko\'rinadi',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (_savingQuickPick)
                      const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      Transform.scale(
                        scale: 0.85,
                        child: Switch(
                          activeThumbColor: AppColors.emerald,
                          value: _currentIsQuickPick,
                          onChanged: (val) =>
                              unawaited(_toggleQuickPick(p, val)),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Center(
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.inkSecondary,
                  ),
                  onPressed: () {
                    Navigator.of(context).pop();
                    context.go('/owner/products/${p.id}/edit');
                  },
                  icon: const Icon(Icons.tune_rounded, size: 17),
                  label: const Text("To'liq tahrirlash (shtrix-kod, nom, qadoq)"),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SnapshotStat extends StatelessWidget {
  const _SnapshotStat({
    required this.label,
    required this.value,
    this.alignEnd = false,
  });

  final String label;
  final String value;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
          child: Text(
            value,
            style: AppTypography.tabular(
              const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HubActionTile extends StatelessWidget {
  const _HubActionTile({
    required this.icon,
    required this.label,
    required this.backgroundColor,
    required this.borderColor,
    required this.iconColor,
    required this.textColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color backgroundColor;
  final Color borderColor;
  final Color iconColor;
  final Color textColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppSurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      backgroundColor: backgroundColor,
      borderColor: borderColor,
      borderRadius: AppRadius.md,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveProfitBanner extends StatelessWidget {
  const _LiveProfitBanner({
    required this.parsedPrice,
    required this.cost,
    required this.stock,
    required this.unitShort,
  });

  final Decimal parsedPrice;
  final Decimal cost;
  final Decimal stock;
  final String unitShort;

  @override
  Widget build(BuildContext context) {
    final unitProfit = DecimalUtils.roundMoney(parsedPrice - cost);
    if (unitProfit < Decimal.zero) {
      return AppAlertBanner(
        tone: AppAlertTone.danger,
        message:
            'Zarar: ${DecimalUtils.formatUzs(unitProfit)}/$unitShort (sotuv tannarxdan past)',
      );
    }
    if (unitProfit == Decimal.zero) {
      return const AppAlertBanner(
        tone: AppAlertTone.info,
        message: 'Tannarxda sotuv (0% marja)',
      );
    }
    final margin = DecimalUtils.divideAndRound(
      unitProfit * Decimal.fromInt(100),
      parsedPrice,
      1,
    );
    final totalExpectedProfit = stock > Decimal.zero
        ? DecimalUtils.roundMoney(unitProfit * stock)
        : null;
    final message = totalExpectedProfit != null
        ? '1 $unitShort foyda: +${DecimalUtils.formatUzs(unitProfit)} ($margin% marja)\n'
              'Qoldiqdan kutilayotgan foyda: +${DecimalUtils.formatUzs(totalExpectedProfit)}'
        : '1 $unitShort foyda: +${DecimalUtils.formatUzs(unitProfit)} ($margin% marja)';
    return AppAlertBanner(tone: AppAlertTone.success, message: message);
  }
}
