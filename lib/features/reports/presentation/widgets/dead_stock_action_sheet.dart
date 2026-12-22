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
import '../../../../core/widgets/app_ui_components.dart';
import '../../../../core/widgets/money_field.dart';
import '../../../../data/local/app_database.dart';
import '../../../../data/local/catalog_providers.dart';
import '../../../../data/remote/catalog_api.dart';
import '../../../../data/remote/reports_api.dart';
import '../../../../sync/sync_engine.dart';
import '../../../products/domain/unit_presets.dart';
import '../../domain/dead_stock_clearance_calc.dart';

/// Opens the business-focused quick clearance sheet for a slow-moving product.
///
/// Returns `true` when the product price was saved so the dashboard can reload.
Future<bool?> showDeadStockActionSheet(
  BuildContext context, {
  required DeadStockItemDto item,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    builder: (_) => DeadStockActionSheet(item: item),
  );
}

class DeadStockActionSheet extends ConsumerStatefulWidget {
  const DeadStockActionSheet({required this.item, super.key});

  final DeadStockItemDto item;

  @override
  ConsumerState<DeadStockActionSheet> createState() =>
      _DeadStockActionSheetState();
}

class _DeadStockActionSheetState extends ConsumerState<DeadStockActionSheet> {
  final _priceController = TextEditingController();

  bool _initializedFromProduct = false;
  Decimal? _currentSellingPrice;
  bool _currentIsQuickPick = false;
  String? _selectedPresetKey;
  bool _savingPrice = false;
  bool _savingQuickPick = false;
  String? _errorText;

  @override
  void dispose() {
    _priceController.dispose();
    super.dispose();
  }

  void _initFromProductIfNeeded(LocalProduct product) {
    if (_initializedFromProduct) return;
    _initializedFromProduct = true;
    _currentSellingPrice = product.sellingPrice;
    _currentIsQuickPick = product.isQuickPick;
    _priceController.text = MoneyInputFormatter.format(
      DecimalUtils.toInputMoneyString(product.sellingPrice),
    );
  }

  void _applyPreset({
    required String key,
    required Decimal targetPrice,
  }) {
    unawaited(HapticFeedback.selectionClick());
    final formatted = MoneyInputFormatter.format(
      DecimalUtils.toInputMoneyString(targetPrice),
    );
    _priceController.value = TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
    setState(() {
      _selectedPresetKey = key;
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
    final parsedPrice = DecimalUtils.tryParse(_priceController.text);
    if (parsedPrice == null || parsedPrice <= Decimal.zero) {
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
              sellingPrice: parsedPrice,
              isQuickPick: _currentIsQuickPick,
            ),
          );
      _currentSellingPrice = parsedPrice;
      unawaited(ref.read(syncEngineProvider.notifier).syncNow());
      unawaited(HapticFeedback.mediumImpact());
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop(true);
      messenger.showSnackBar(
        SnackBar(content: Text('${widget.item.name} narxi yangilandi')),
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
              sellingPrice: _currentSellingPrice ?? p.sellingPrice,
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
    final item = widget.item;
    final productEntry = ref
        .watch(productByIdProvider(item.productId))
        .value;
    final localProduct = productEntry?.product;
    if (localProduct != null) {
      _initFromProductIfNeeded(localProduct);
    }

    final effectiveStock = productEntry?.effectiveStock ?? item.currentStock;
    final effectiveCost =
        (localProduct?.costPrice != null &&
            localProduct!.costPrice! > Decimal.zero)
        ? localProduct.costPrice!
        : item.costPrice;
    final currentSelling = _currentSellingPrice ?? localProduct?.sellingPrice;
    final displayTiedUp = item.tiedUpValue > Decimal.zero
        ? item.tiedUpValue
        : DecimalUtils.roundMoney(effectiveCost * effectiveStock);
    final unitShort = UnitSpec.forType(item.unitType).shortLabel;
    final parsedPrice = DecimalUtils.tryParse(_priceController.text);
    final impact =
        (localProduct != null &&
            parsedPrice != null &&
            parsedPrice > Decimal.zero)
        ? DeadStockClearanceCalc.evaluate(
            newSellingPrice: parsedPrice,
            costPrice: effectiveCost,
            stock: effectiveStock,
            currentSellingPrice: currentSelling,
          )
        : null;
    final canSavePrice =
        localProduct != null &&
        !_savingPrice &&
        parsedPrice != null &&
        parsedPrice > Decimal.zero &&
        parsedPrice != currentSelling;

    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    final viewInsetBottom = MediaQuery.viewInsetsOf(context).bottom;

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
                    child: Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const StatusPill(
                    label: '30+ kun sotilmagan',
                    tone: StatusTone.warning,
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
                    const Text(
                      "Band mablag'",
                      style: TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      DecimalUtils.formatUzs(displayTiedUp),
                      style: AppTypography.tabular(
                        const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(height: 1, color: const Color(0xFF334155)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _SnapshotStat(
                            label: 'Qoldiq',
                            value: DecimalUtils.formatQty(
                              effectiveStock,
                              unitType: item.unitType,
                            ),
                          ),
                        ),
                        Expanded(
                          child: _SnapshotStat(
                            label: 'Tannarx',
                            value: DecimalUtils.formatUzs(effectiveCost),
                          ),
                        ),
                        Expanded(
                          child: _SnapshotStat(
                            label: 'Sotuv narxi',
                            value: currentSelling != null
                                ? DecimalUtils.formatUzs(currentSelling)
                                : '—',
                            alignEnd: true,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (localProduct != null) ...[
                const SizedBox(height: AppSpacing.md),
                AppSurfaceCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.local_offer_outlined,
                            size: 18,
                            color: AppColors.emerald,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Aksiya narxi (tez sotish)',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.inkPrimary,
                            ),
                          ),
                        ],
                      ),
                      if (currentSelling != null &&
                          currentSelling > Decimal.zero) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final pct in const [10, 20, 30])
                              ChoiceChip(
                                showCheckmark: false,
                                label: Text('-$pct%'),
                                selected: _selectedPresetKey == '-$pct',
                                onSelected: (_) => _applyPreset(
                                  key: '-$pct',
                                  targetPrice:
                                      DeadStockClearanceCalc.discountedPrice(
                                        sellingPrice: currentSelling,
                                        discountPercent: pct,
                                      ),
                                ),
                              ),
                            if (effectiveCost > Decimal.zero &&
                                effectiveCost < currentSelling)
                              ChoiceChip(
                                showCheckmark: false,
                                label: const Text('Tannarxda'),
                                selected: _selectedPresetKey == 'cost',
                                onSelected: (_) => _applyPreset(
                                  key: 'cost',
                                  targetPrice: effectiveCost,
                                ),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      MoneyField(
                        controller: _priceController,
                        labelText: "Yangi sotuv narxi (so'm)",
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) {
                          if (canSavePrice) unawaited(_savePrice(localProduct));
                        },
                        style: AppTypography.tabular(
                          const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onChanged: (_) => setState(() {
                          _selectedPresetKey = null;
                          _errorText = null;
                        }),
                      ),
                      if (impact != null) ...[
                        const SizedBox(height: 10),
                        _ImpactBanner(
                          impact: impact,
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
                              ? () => unawaited(_savePrice(localProduct))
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
                          label: Text(
                            impact?.discountFromCurrentPct != null
                                ? 'Aksiya narxini saqlash (-${impact!.discountFromCurrentPct}%)'
                                : 'Narxni yangilash',
                          ),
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
                              'Sotuvchi tez taklif qilishi uchun kassa ekranida ko\'rinadi',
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
                                unawaited(_toggleQuickPick(localProduct, val)),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: _QuickOperationTile(
                      icon: Icons.fact_check_outlined,
                      iconColor: AppColors.brandSlate,
                      title: 'Reviziya',
                      subtitle: 'Qoldiqni tekshirish',
                      onTap: () {
                        Navigator.of(context).pop();
                        context.go(
                          '/owner/inventory/stocktaking?productId=${item.productId}&from=dashboard',
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _QuickOperationTile(
                      icon: Icons.remove_circle_outline_rounded,
                      iconColor: AppColors.crimson,
                      backgroundColor: AppColors.crimsonBg,
                      borderColor: AppColors.crimsonBorder,
                      title: 'Hisobdan chiqarish',
                      subtitle: 'Yaroqsiz / buzilgan',
                      onTap: () {
                        Navigator.of(context).pop();
                        context.go(
                          Uri(
                            path: '/sales/write-off',
                            queryParameters: {
                              'productId': item.productId,
                              'qty': DecimalUtils.toApiQtyString(
                                effectiveStock,
                              ),
                              'reason': 'Muzlagan tovar',
                              'from': 'dashboard',
                            },
                          ).toString(),
                        );
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Center(
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.inkSecondary,
                  ),
                  onPressed: () {
                    Navigator.of(context).pop();
                    context.go(
                      '/owner/products/${item.productId}/edit?from=dashboard',
                    );
                  },
                  icon: const Icon(Icons.tune_rounded, size: 17),
                  label: const Text(
                    "To'liq tahrirlash (shtrix-kod, nom, toifa)",
                  ),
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

class _ImpactBanner extends StatelessWidget {
  const _ImpactBanner({required this.impact, required this.unitShort});

  final ClearanceImpact impact;
  final String unitShort;

  @override
  Widget build(BuildContext context) {
    return switch (impact.outcome) {
      ClearanceOutcome.profit => AppAlertBanner(
        tone: AppAlertTone.success,
        message:
            '1 $unitShort foyda: +${DecimalUtils.formatUzs(impact.unitProfit)}\n'
            'Jami tushum: ${DecimalUtils.formatUzs(impact.totalCashReturn)}',
      ),
      ClearanceOutcome.breakEven => AppAlertBanner(
        tone: AppAlertTone.info,
        message:
            'Tannarxda (zararsiz)\n'
            'Hammasi sotilsa ${DecimalUtils.formatUzs(impact.totalCashReturn)} naqd qaytadi',
      ),
      ClearanceOutcome.loss => AppAlertBanner(
        tone: AppAlertTone.danger,
        message:
            'Zarar: ${DecimalUtils.formatUzs(impact.unitProfit)}/$unitShort '
            '(jami ${DecimalUtils.formatUzs(impact.totalProfitOrLoss)})\n'
            'Qaytadigan naqd: ${DecimalUtils.formatUzs(impact.totalCashReturn)}',
      ),
    };
  }
}

class _QuickOperationTile extends StatelessWidget {
  const _QuickOperationTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.backgroundColor = AppColors.surface,
    this.borderColor = AppColors.border,
  });

  final IconData icon;
  final Color iconColor;
  final Color backgroundColor;
  final Color borderColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppSurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      backgroundColor: backgroundColor,
      borderColor: borderColor,
      borderRadius: AppRadius.md,
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: iconColor == AppColors.crimson
                        ? AppColors.crimsonInk
                        : AppColors.inkPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
