import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/package_calculator.dart';
import '../../../core/utils/quantity_policy.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/local/catalog_providers.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../scanner/presentation/android_camera_scanner.dart';
import '../domain/pos_models.dart';
import 'checkout_sheet.dart';
import 'dumb_scale_sheet.dart';
import 'pos_controller.dart';

class PosScreen extends ConsumerStatefulWidget {
  const PosScreen({super.key});

  @override
  ConsumerState<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends ConsumerState<PosScreen> {
  final _searchController = TextEditingController();
  final _cartScrollController = ScrollController();
  Timer? _feedbackTimer;
  Timer? _searchDebounce;
  String? _lastScannedLabel;
  bool _scannerExpanded = false;
  bool _scannerPaused = false;
  bool _priceCheckMode = false;

  void _setScannerExpanded(bool expanded) {
    if (expanded) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    setState(() {
      _scannerExpanded = expanded;
      if (!expanded) {
        _priceCheckMode = false;
      }
    });
    ref.read(posScannerActiveProvider.notifier).setActive(expanded);
  }

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    _searchDebounce?.cancel();
    _searchController.dispose();
    _cartScrollController.dispose();
    if (_scannerExpanded) {
      try {
        ref.read(posScannerActiveProvider.notifier).setActive(false);
      } catch (_) {}
    }
    super.dispose();
  }

  void _showAddedFeedback(String productName) {
    _feedbackTimer?.cancel();
    unawaited(HapticFeedback.lightImpact());
    if (!mounted) return;
    setState(() => _lastScannedLabel = "Qo'shildi: $productName");
    _feedbackTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) {
        setState(() => _lastScannedLabel = null);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_cartScrollController.hasClients) {
        unawaited(
          _cartScrollController.animateTo(
            _cartScrollController.position.maxScrollExtent,
            duration: AppMotion.fast,
            curve: AppMotion.easeOut,
          ),
        );
      }
    });
  }

  Future<void> _handleProductSelection(ProductWithEffectiveStock entry) async {
    if (_priceCheckMode) {
      await _showPriceCheckSheet(entry);
      return;
    }
    await _onProductSelected(entry);
  }

  String _cartCountLabel(PosState posState) {
    if (posState.totalLineCount != posState.uniqueProductCount) {
      return '${posState.uniqueProductCount} xil (${posState.totalLineCount} qator)';
    }
    return '${posState.uniqueProductCount} xil';
  }

  Future<void> _onProductSelected(ProductWithEffectiveStock entry) async {
    if (entry.product.unitType == 'kg') {
      setState(() => _scannerPaused = true);
      try {
        final result = await showDumbScaleSheet(context, entry);
        if (result != null && mounted) {
          ref
              .read(posControllerProvider.notifier)
              .addWeightedProduct(
                entry,
                quantity: result.quantity,
                lineTotal: result.lineTotal,
                enteredByPrice: result.enteredByPrice,
              );
          _showAddedFeedback(entry.product.name);
        }
      } finally {
        if (mounted) setState(() => _scannerPaused = false);
      }
      return;
    }

    ref.read(posControllerProvider.notifier).addUnitProduct(entry);
    _showAddedFeedback(entry.product.name);
  }

  Future<void> _editCartItemQuantity(CartItem item) async {
    if (item.product.unitType == 'kg') {
      final entry = ProductWithEffectiveStock(
        product: item.product,
        effectiveStock: item.effectiveStock,
      );
      setState(() => _scannerPaused = true);
      try {
        final result = await showDumbScaleSheet(
          context,
          entry,
          initialQuantity: item.quantity,
          initialLineTotal: item.lineTotal,
          initialEnteredByPrice: item.enteredByPrice,
        );
        if (result != null && mounted) {
          ref
              .read(posControllerProvider.notifier)
              .updateWeightedLine(
                item.lineKey,
                quantity: result.quantity,
                lineTotal: result.lineTotal,
                enteredByPrice: result.enteredByPrice,
              );
        }
      } finally {
        if (mounted) setState(() => _scannerPaused = false);
      }
      return;
    }

    final edited = await showDialog<Decimal>(
      context: context,
      builder: (_) => _EditQtyDialog(item: item),
    );
    if (edited != null && mounted) {
      ref
          .read(posControllerProvider.notifier)
          .setLineQuantity(item.lineKey, edited);
    }
  }

  Future<void> _confirmClearCart() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Savatni tozalash'),
        content: const Text(
          'Savatdagi barcha mahsulotlar olib tashlanadi. Davom etasizmi?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text(AppStringsUz.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.crimson),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Tozalash'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      ref.read(posControllerProvider.notifier).clearCart();
    }
  }

  Future<void> _onBarcodeScanned(String code) async {
    if (_scannerPaused) return;
    setState(() => _scannerPaused = true);
    try {
      final entry = await ref
          .read(posControllerProvider.notifier)
          .lookupByCode(code);
      if (!mounted) return;

      if (entry == null) {
        unawaited(HapticFeedback.heavyImpact());
        final isOwner =
            ref.read(authControllerProvider).user?.role == UserRole.owner;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${AppStringsUz.scannerProductNotFound}: $code'),
            duration: const Duration(seconds: 3),
            action: isOwner
                ? SnackBarAction(
                    label: "Qo'shish",
                    onPressed: () => context.go(
                      '/owner/products/new?barcode=${Uri.encodeComponent(code)}',
                    ),
                  )
                : null,
          ),
        );
        return;
      }

      unawaited(HapticFeedback.mediumImpact());
      await _handleProductSelection(entry);
    } finally {
      if (mounted) setState(() => _scannerPaused = false);
    }
  }

  Future<void> _showPriceCheckSheet(ProductWithEffectiveStock entry) async {
    final p = entry.product;
    final packName = PackageCalculator.normalizedPackName(p.packageName);
    final packBreakdown = PackageCalculator.formatPackBreakdown(
      stock: entry.effectiveStock,
      packageQty: p.packageQty,
      packageName: p.packageName,
      unitType: p.unitType,
    );

    final addToCart = await showAppFloatingSheet<bool>(
      context: context,
      builder: (sheetCtx) {
        final isLow = entry.effectiveStock <= p.minStock;
        final isNeg = entry.effectiveStock < Decimal.zero;
        return AppFloatingSheetFrame(
          title: p.name,
          subtitle: [
            if (p.barcode != null && p.barcode!.isNotEmpty)
              'Shtrix-kod: ${p.barcode}',
            if (p.shortCode != null && p.shortCode!.isNotEmpty)
              'PLU: ${p.shortCode}',
          ].join(' • '),
          trailing: StatusPill(
            label: DecimalUtils.formatQty(
              entry.effectiveStock,
              unitType: p.unitType,
            ),
            tone: isNeg
                ? StatusTone.danger
                : (isLow ? StatusTone.warning : StatusTone.success),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.emeraldBg,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sotuv narxi',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.emeraldInk,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      p.unitType == 'kg'
                          ? '${DecimalUtils.formatUzs(p.sellingPrice)} / kg'
                          : DecimalUtils.formatUzs(p.sellingPrice),
                      style: AppTypography.displayFigure(
                        26,
                        color: AppColors.emeraldInk,
                        weight: FontWeight.w700,
                      ),
                    ),
                    if (p.packageQty > Decimal.one ||
                        packBreakdown != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        [
                          if (p.packageQty > Decimal.one)
                            '1 $packName = ${DecimalUtils.formatQty(p.packageQty, unitType: p.unitType)}',
                          if (packBreakdown != null) 'Qoldiq: $packBreakdown',
                        ].join(' • '),
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.emeraldInk,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.of(sheetCtx).pop(true),
                icon: const Icon(Icons.add_shopping_cart_rounded),
                label: const Text(AppStringsUz.addToCart),
              ),
            ],
          ),
        );
      },
    );

    if (addToCart == true && mounted) {
      await _onProductSelected(entry);
    }
  }

  Future<void> _confirmDiscardHeldCart(HeldCart cart, int index) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('Kutishdagi savat #${index + 1}'),
        content: const Text('Kechiktirilgan savatni o\'chirib tashlaysizmi?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text(AppStringsUz.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.crimson),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text(AppStringsUz.deleteEvent),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      ref.read(posControllerProvider.notifier).discardHeldCart(cart.id);
    }
  }

  Future<void> _openCheckout() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _scannerPaused = true);
    final PosCheckoutResult? result;
    try {
      final report = await ref
          .read(posControllerProvider.notifier)
          .revalidateCartAgainstCatalog();
      if (!mounted) return;
      if (report.hasChanges) {
        final lines = <String>[
          for (final c in report.priceChanges)
            '• ${c.productName}: ${DecimalUtils.formatUzs(c.oldUnitPrice)} → ${DecimalUtils.formatUzs(c.newUnitPrice)}',
          for (final name in report.removedProductNames)
            '• $name (katalogdan o\'chirilgan/nofaol)',
        ];
        final apply = await showDialog<bool>(
          context: context,
          builder: (dialogCtx) => AlertDialog(
            title: const Text('Savat narxlari yangilandi'),
            content: SingleChildScrollView(
              child: Text(
                'Katalogda o\'zgarishlar bor:\n\n${lines.join('\n')}\n\nYangilangan holatni qo\'llaysizmi?',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(false),
                child: const Text(AppStringsUz.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogCtx).pop(true),
                child: const Text('Yangilab davom etish'),
              ),
            ],
          ),
        );
        if (apply != true || !mounted) return;
        await ref
            .read(posControllerProvider.notifier)
            .applyFreshCatalogPrices();
        if (!mounted) return;
        if (ref.read(posControllerProvider).items.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Savatda faol mahsulot qolmadi'),
            ),
          );
          return;
        }
      }
      result = await showCheckoutSheet(context);
    } finally {
      if (mounted) setState(() => _scannerPaused = false);
    }
    if (result == null || !mounted) return;
    final saleId = result.saleId;

    final changeSuffix =
        result.changeDue != null && result.changeDue! > Decimal.zero
        ? ' • Qaytim: ${DecimalUtils.formatUzs(result.changeDue!)}'
        : '';
    final warningSuffix = result.negativeStockProductNames.isEmpty
        ? ''
        : ' • Manfiy qoldiq: ${result.negativeStockProductNames.join(', ')}';

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${AppStringsUz.saleCompleted} '
          '${DecimalUtils.formatUzs(result.totalAmount)}$changeSuffix$warningSuffix',
        ),
        duration: Duration(seconds: changeSuffix.isNotEmpty ? 5 : 4),
        action: SnackBarAction(
          label: 'Chek',
          onPressed: () => context.go('/sales/$saleId'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final posState = ref.watch(posControllerProvider);
    final quickPicksAsync = ref.watch(posQuickPicksProvider);
    final allProductsAsync = ref.watch(activeProductsProvider);
    final searchResultsAsync = ref.watch(posSearchResultsProvider);
    // Cashiers already reach receipts through the bottom "Cheklar" tab; only
    // owners (whose Sotuv tab has no history destination) need the shortcut.
    final isOwner = ref.watch(
      authControllerProvider.select(
        (state) => state.user?.role == UserRole.owner,
      ),
    );

    return Column(
      children: [
        Container(
          color: AppColors.canvas,
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Column(
            children: [
              if (_scannerExpanded) ...[
                AppPillTrack<bool>(
                  values: const [false, true],
                  selected: _priceCheckMode,
                  labelBuilder: (v) => v ? 'Narx tekshirish' : 'Sotuv',
                  onChanged: (v) => setState(() => _priceCheckMode = v),
                ),
                const SizedBox(height: 8),
                Container(
                  height: 196,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(
                      color: _priceCheckMode
                          ? AppColors.brandSlate
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: AndroidCameraScanner(
                    key: const ValueKey<String>('pos_camera_scanner'),
                    mode: ScannerMode.continuous,
                    paused: _scannerPaused,
                    deferFeedback: true,
                    onCodeDetected: (code) =>
                        unawaited(_onBarcodeScanned(code)),
                    onClose: () => _setScannerExpanded(false),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        boxShadow: AppShadows.card,
                      ),
                      child: TextField(
                        controller: _searchController,
                        onChanged: (val) {
                          _searchDebounce?.cancel();
                          _searchDebounce = Timer(
                            const Duration(milliseconds: 180),
                            () {
                              if (!mounted) return;
                              ref
                                  .read(posControllerProvider.notifier)
                                  .setSearchQuery(val);
                            },
                          );
                        },
                        onSubmitted: (val) {
                          _searchDebounce?.cancel();
                          ref
                              .read(posControllerProvider.notifier)
                              .setSearchQuery(val);
                        },
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: AppColors.surface,
                          hintText: AppStringsUz.searchProductHint,
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            color: AppColors.inkMuted,
                          ),
                          suffixIcon: posState.searchQuery.isEmpty
                              ? null
                              : IconButton(
                                  onPressed: () {
                                    _searchDebounce?.cancel();
                                    _searchController.clear();
                                    ref
                                        .read(posControllerProvider.notifier)
                                        .setSearchQuery('');
                                  },
                                  icon: const Icon(Icons.clear_rounded),
                                ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: _scannerExpanded
                          ? AppColors.inkPrimary
                          : AppColors.surface,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      boxShadow: AppShadows.card,
                    ),
                    child: IconButton(
                      tooltip: _scannerExpanded
                          ? AppStringsUz.scannerClose
                          : AppStringsUz.scannerOpen,
                      style: IconButton.styleFrom(
                        foregroundColor: _scannerExpanded
                            ? Colors.white
                            : AppColors.inkPrimary,
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => _setScannerExpanded(!_scannerExpanded),
                      icon: Icon(
                        _scannerExpanded
                            ? Icons.videocam_off_outlined
                            : Icons.qr_code_scanner_rounded,
                        size: 20,
                      ),
                    ),
                  ),
                  if (isOwner) ...[
                    const SizedBox(width: 6),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        boxShadow: AppShadows.card,
                      ),
                      child: IconButton(
                        tooltip: AppStringsUz.tabHistory,
                        style: IconButton.styleFrom(
                          foregroundColor: AppColors.inkPrimary,
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: () => context.go('/sales'),
                        icon: const Icon(Icons.receipt_long_rounded, size: 20),
                      ),
                    ),
                  ],
                ],
              ),
              if (posState.items.isNotEmpty)
                quickPicksAsync.when(
                  data: (picks) {
                    if (picks.isEmpty) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: SizedBox(
                        height: 42,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: picks.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, index) {
                            final entry = picks[index];
                            return ActionChip(
                              backgroundColor: AppColors.surfaceSubtle,
                              side: const BorderSide(color: AppColors.border),
                              avatar: const Icon(
                                Icons.bolt_rounded,
                                size: 16,
                                color: AppColors.emerald,
                              ),
                              label: Text(
                                '${entry.product.name} • ${DecimalUtils.formatUzs(entry.product.sellingPrice, withSuffix: false)}',
                                style: AppTypography.tabular(
                                  const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.inkPrimary,
                                  ),
                                ),
                              ),
                              onPressed: () =>
                                  unawaited(_handleProductSelection(entry)),
                            );
                          },
                        ),
                      ),
                    );
                  },
                  loading: () => const SizedBox.shrink(),
                  error: (_, _) => const SizedBox.shrink(),
                ),
              if (posState.heldCarts.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 42,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: posState.heldCarts.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final held = posState.heldCarts[idx];
                      return InputChip(
                        backgroundColor: AppColors.amberBg,
                        side: const BorderSide(color: AppColors.amberBorder),
                        avatar: const Icon(
                          Icons.pause_circle_filled_rounded,
                          size: 16,
                          color: AppColors.amber,
                        ),
                        label: Text(
                          'Kutishda #${idx + 1} • ${DecimalUtils.formatUzs(held.totalAmount, withSuffix: false)} (${held.lineCount})',
                          style: AppTypography.tabular(
                            const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.amberInk,
                            ),
                          ),
                        ),
                        onPressed: () {
                          unawaited(HapticFeedback.lightImpact());
                          ref
                              .read(posControllerProvider.notifier)
                              .resumeHeldCart(held.id);
                        },
                        onDeleted: () =>
                            unawaited(_confirmDiscardHeldCart(held, idx)),
                        deleteIconColor: AppColors.amberInk,
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
        if (posState.searchQuery.trim().isNotEmpty)
          Expanded(
            child: searchResultsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text('Xatolik: $err')),
              data: (results) {
                if (results.isEmpty) {
                  return const AppEmptyState(
                    icon: Icons.search_off_rounded,
                    title: AppStringsUz.scannerProductNotFound,
                    subtitle: 'Boshqa nom, shtrix-kod yoki PLU kod kiriting',
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  itemCount: results.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final entry = results[index];
                    final isOut = entry.effectiveStock <= Decimal.zero;
                    final isLow =
                        entry.effectiveStock <= entry.product.minStock;
                    return AppSurfaceCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      onTap: () {
                        _searchDebounce?.cancel();
                        FocusManager.instance.primaryFocus?.unfocus();
                        _searchController.clear();
                        ref
                            .read(posControllerProvider.notifier)
                            .setSearchQuery('');
                        unawaited(_handleProductSelection(entry));
                      },
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.product.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.inkPrimary,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  entry.product.unitType == 'kg'
                                      ? '${DecimalUtils.formatUzs(entry.product.sellingPrice)} / kg'
                                      : DecimalUtils.formatUzs(
                                          entry.product.sellingPrice,
                                        ),
                                  style: AppTypography.tabular(
                                    const TextStyle(
                                      color: AppColors.emeraldInk,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ),
                                if (entry.product.shortCode != null &&
                                    entry.product.shortCode!
                                        .trim()
                                        .isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    'PLU: ${entry.product.shortCode!.trim()}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.inkMuted,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          StatusPill(
                            icon: Icons.inventory_2_outlined,
                            label: DecimalUtils.formatQty(
                              entry.effectiveStock,
                              unitType: entry.product.unitType,
                            ),
                            tone: isOut
                                ? StatusTone.danger
                                : (isLow
                                      ? StatusTone.warning
                                      : StatusTone.neutral),
                          ),
                          const SizedBox(width: 8),
                          const Icon(
                            Icons.add_circle_rounded,
                            color: AppColors.emerald,
                            size: 26,
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          )
        else
          Expanded(
            child: posState.items.isEmpty
                ? _buildEmptyCartBody(
                    quickPicks:
                        quickPicksAsync.value ??
                        const <ProductWithEffectiveStock>[],
                    allProducts:
                        allProductsAsync.value ??
                        const <ProductWithEffectiveStock>[],
                  )
                : Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
                        child: Row(
                          children: [
                            Text(
                              'Savat • ${_cartCountLabel(posState)}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.inkSecondary,
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              tooltip: 'Savatni kechiktirish',
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              onPressed: posState.heldCarts.length >= 3
                                  ? null
                                  : () {
                                      final ok = ref
                                          .read(posControllerProvider.notifier)
                                          .holdCurrentCart();
                                      if (ok) {
                                        unawaited(HapticFeedback.lightImpact());
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'Savat kutishga olindi',
                                            ),
                                            duration: Duration(seconds: 2),
                                          ),
                                        );
                                      }
                                    },
                              icon: const Icon(
                                Icons.pause_circle_outline_rounded,
                                size: 20,
                                color: AppColors.inkSecondary,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Savatni tozalash',
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              onPressed: _confirmClearCart,
                              icon: const Icon(
                                Icons.delete_sweep_outlined,
                                size: 20,
                                color: AppColors.crimson,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: ListView.separated(
                          controller: _cartScrollController,
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.md,
                            4,
                            AppSpacing.md,
                            AppSpacing.md,
                          ),
                          itemCount: posState.items.length,
                          separatorBuilder: (_, _) => const ColoredBox(
                            color: AppColors.surface,
                            child: Divider(
                              height: 0.5,
                              thickness: 0.5,
                              indent: 16,
                              endIndent: 16,
                              color: AppColors.border,
                            ),
                          ),
                          itemBuilder: (context, index) {
                            final item = posState.items[index];
                            final willGoNegative = posState
                                .negativeStockProductIds
                                .contains(item.product.id);
                            final step = item.product.unitType == 'kg'
                                ? Decimal.parse('0.500')
                                : Decimal.one;
                            final willRemove = item.quantity <= step;
                            final isFirst = index == 0;
                            final isLast = index == posState.items.length - 1;
                            final rowRadius = BorderRadius.vertical(
                              top: isFirst
                                  ? const Radius.circular(AppRadius.lg)
                                  : Radius.zero,
                              bottom: isLast
                                  ? const Radius.circular(AppRadius.lg)
                                  : Radius.zero,
                            );
                            return Material(
                              color: willGoNegative
                                  ? AppColors.amberBg
                                  : AppColors.surface,
                              shape: RoundedRectangleBorder(
                                borderRadius: rowRadius,
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                borderRadius: rowRadius,
                                onTap: () =>
                                    unawaited(_editCartItemQuantity(item)),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    12,
                                    10,
                                    12,
                                  ),
                                  child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.product.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 15,
                                            color: AppColors.inkPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${DecimalUtils.formatQty(item.quantity, unitType: item.product.unitType)} × '
                                          '${DecimalUtils.formatUzs(item.unitPrice)}',
                                          style: AppTypography.tabular(
                                            const TextStyle(
                                              fontSize: 12.5,
                                              color: AppColors.inkSecondary,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                              DecimalUtils.formatUzs(
                                                item.lineTotal,
                                              ),
                                              style: AppTypography.tabular(
                                                const TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 15,
                                                  color: AppColors.inkPrimary,
                                                ),
                                              ),
                                            ),
                                            if (willGoNegative)
                                              const StatusPill(
                                                label: 'Manfiy',
                                                tone: StatusTone.warning,
                                                icon:
                                                    Icons.warning_amber_rounded,
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    decoration: BoxDecoration(
                                      color: AppColors.surfaceSubtle,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.pill,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          constraints: const BoxConstraints(
                                            minWidth: 44,
                                            minHeight: 44,
                                          ),
                                          onPressed: () => ref
                                              .read(
                                                posControllerProvider.notifier,
                                              )
                                              .decrementLine(item.lineKey),
                                          icon: Icon(
                                            willRemove
                                                ? Icons.delete_outline_rounded
                                                : Icons.remove_rounded,
                                            size: 18,
                                            color: willRemove
                                                ? AppColors.crimson
                                                : AppColors.inkPrimary,
                                          ),
                                        ),
                                        InkWell(
                                          borderRadius: BorderRadius.circular(
                                            AppRadius.pill,
                                          ),
                                          onTap: () => unawaited(
                                            _editCartItemQuantity(item),
                                          ),
                                          child: Container(
                                            constraints: const BoxConstraints(
                                              minWidth: 34,
                                              minHeight: 34,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppColors.surface,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    AppRadius.pill,
                                                  ),
                                              boxShadow: AppShadows.subtlePill,
                                            ),
                                            alignment: Alignment.center,
                                            child: Text(
                                              DecimalUtils.formatQty(
                                                item.quantity,
                                              ),
                                              style: AppTypography.tabular(
                                                const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 13.5,
                                                  color: AppColors.inkPrimary,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          constraints: const BoxConstraints(
                                            minWidth: 44,
                                            minHeight: 44,
                                          ),
                                          onPressed: () => ref
                                              .read(
                                                posControllerProvider.notifier,
                                              )
                                              .incrementLine(item.lineKey),
                                          icon: const Icon(
                                            Icons.add_rounded,
                                            size: 18,
                                            color: AppColors.emerald,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF201F1C), AppColors.inkPrimary],
              ),
              borderRadius: BorderRadius.circular(22),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x24141413),
                  blurRadius: 18,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 16,
                        child: AnimatedSwitcher(
                          duration: AppMotion.fast,
                          switchInCurve: AppMotion.easeOut,
                          child: _lastScannedLabel != null
                              ? Row(
                                  key: const ValueKey('scan-feedback'),
                                  children: [
                                    const Icon(
                                      Icons.check_circle_rounded,
                                      size: 13,
                                      color: Color(0xFF7CE8C1),
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        _lastScannedLabel!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Color(0xFF7CE8C1),
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : Text(
                                  '${_cartCountLabel(posState)} mahsulot',
                                  key: const ValueKey('cart-count'),
                                  style: const TextStyle(
                                    color: AppColors.inkOnDarkMuted,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          DecimalUtils.formatUzs(posState.totalAmount),
                          style: AppTypography.displayFigure(
                            22,
                            color: Colors.white,
                            weight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                TactilePress(
                  enabled: posState.items.isNotEmpty,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.emeraldBright,
                      disabledBackgroundColor: Colors.white.withValues(
                        alpha: 0.10,
                      ),
                      disabledForegroundColor: Colors.white.withValues(
                        alpha: 0.45,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: posState.items.isEmpty ? null : _openCheckout,
                    icon: const Icon(Icons.payments_rounded, size: 18),
                    label: const Text(AppStringsUz.checkoutButton),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
  Widget _buildQuickPickCard(ProductWithEffectiveStock entry) {
    final p = entry.product;
    final isOut = entry.effectiveStock <= Decimal.zero;
    final isLow = entry.effectiveStock <= p.minStock;
    final priceText = p.unitType == 'kg'
        ? '${DecimalUtils.formatUzs(p.sellingPrice)} / kg'
        : DecimalUtils.formatUzs(p.sellingPrice);
    return AppSurfaceCard(
      padding: const EdgeInsets.all(12),
      onTap: () => unawaited(_handleProductSelection(entry)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            p.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
              color: AppColors.inkPrimary,
            ),
          ),
          Text(
            'Qoldiq: ${DecimalUtils.formatQty(entry.effectiveStock, unitType: p.unitType)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.tabular(
              const TextStyle(
                fontSize: 12,
                color: AppColors.inkMuted,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  priceText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.tabular(
                    const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: AppColors.emeraldInk,
                    ),
                  ),
                ),
              ),
              if (isOut)
                const StatusPill(label: 'Tugagan', tone: StatusTone.danger)
              else if (isLow)
                const StatusPill(label: 'Kam', tone: StatusTone.warning)
              else if (p.unitType == 'kg')
                const StatusPill(label: 'kg', tone: StatusTone.neutral),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyCartBody({
    required List<ProductWithEffectiveStock> quickPicks,
    required List<ProductWithEffectiveStock> allProducts,
  }) {
    if (quickPicks.isEmpty && allProducts.isEmpty) {
      return AppEmptyState(
        icon: Icons.shopping_cart_outlined,
        title: 'Savat bo\'sh',
        subtitle: 'Shtrix-kod skanerlang yoki yuqoridan tovar qidiring',
        actionLabel: _scannerExpanded ? null : AppStringsUz.scannerOpen,
        onAction: _scannerExpanded ? null : () => _setScannerExpanded(true),
      );
    }

    final quickPickIds = quickPicks.map((e) => e.product.id).toSet();
    final catalogFallback = allProducts
        .where((e) => !quickPickIds.contains(e.product.id))
        .toList(growable: false);

    if (quickPicks.isNotEmpty && catalogFallback.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Row(
              children: [
                Icon(Icons.bolt_rounded, size: 16, color: AppColors.emerald),
                SizedBox(width: 6),
                Text(
                  AppStringsUz.quickPicksTitle,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.inkSecondary,
                  ),
                ),
                Spacer(),
              ],
            ),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.55,
              ),
              itemCount: quickPicks.length,
              itemBuilder: (context, idx) =>
                  _buildQuickPickCard(quickPicks[idx]),
            ),
          ),
        ],
      );
    }

    return CustomScrollView(
      slivers: [
        if (quickPicks.isNotEmpty) ...[
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Text(
                AppStringsUz.quickPicksTitle,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkSecondary,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                mainAxisExtent: 116,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, idx) => _buildQuickPickCard(quickPicks[idx]),
                childCount: quickPicks.length,
              ),
            ),
          ),
        ],
        if (catalogFallback.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  const Text(
                    'Barcha tovarlar',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkSecondary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${catalogFallback.length} xil',
                    style: AppTypography.tabular(
                      const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppColors.inkMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            sliver: SliverList.separated(
              itemCount: catalogFallback.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, idx) {
                final entry = catalogFallback[idx];
                final p = entry.product;
                final isOut = entry.effectiveStock <= Decimal.zero;
                final isLow = entry.effectiveStock <= p.minStock;
                return AppSurfaceCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  onTap: () => unawaited(_handleProductSelection(entry)),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                                color: AppColors.inkPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              p.unitType == 'kg'
                                  ? '${DecimalUtils.formatUzs(p.sellingPrice)} / kg'
                                  : DecimalUtils.formatUzs(p.sellingPrice),
                              style: AppTypography.tabular(
                                const TextStyle(
                                  color: AppColors.emeraldInk,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isOut || isLow)
                        StatusPill(
                          label: DecimalUtils.formatQty(
                            entry.effectiveStock,
                            unitType: p.unitType,
                          ),
                          tone: isOut
                              ? StatusTone.danger
                              : StatusTone.warning,
                        )
                      else
                        Text(
                          DecimalUtils.formatQty(
                            entry.effectiveStock,
                            unitType: p.unitType,
                          ),
                          style: AppTypography.tabular(
                            const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: AppColors.inkSecondary,
                            ),
                          ),
                        ),
                      const SizedBox(width: 8),
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: const Icon(
                          Icons.add_rounded,
                          color: AppColors.inkPrimary,
                          size: 18,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

class _EditQtyDialog extends StatefulWidget {
  const _EditQtyDialog({required this.item});

  final CartItem item;

  @override
  State<_EditQtyDialog> createState() => _EditQtyDialogState();
}

class _EditQtyDialogState extends State<_EditQtyDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: DecimalUtils.formatQty(widget.item.quantity),
    );
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = DecimalUtils.tryParse(_controller.text);
    if (parsed == null) return;
    if (parsed == Decimal.zero) {
      Navigator.of(context).pop(Decimal.zero);
      return;
    }
    final err = QuantityPolicy.validate(widget.item.product.unitType, parsed);
    if (err != null) {
      setState(() => _errorText = err);
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  void _applyQuickQty(Decimal qty) {
    _controller.text = DecimalUtils.formatQty(qty);
    _controller.selection = TextSelection.collapsed(
      offset: _controller.text.length,
    );
    setState(() => _errorText = null);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.item.product;
    final parsed = DecimalUtils.tryParse(_controller.text);
    final previewTotal = parsed != null && parsed > Decimal.zero
        ? DecimalUtils.roundMoney(parsed * widget.item.unitPrice)
        : null;
    final hasPack = p.packageQty > Decimal.one;
    final packName = (p.packageName != null && p.packageName!.trim().isNotEmpty)
        ? p.packageName!.trim()
        : 'qadoq';

    return AlertDialog(
      title: Row(
        children: [
          Expanded(
            child: Text(
              p.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: AppStringsUz.deleteEvent,
            onPressed: () => Navigator.of(context).pop(Decimal.zero),
            icon: const Icon(
              Icons.delete_outline_rounded,
              color: AppColors.crimson,
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.done,
              keyboardType: TextInputType.numberWithOptions(
                decimal: QuantityPolicy.allowsFraction(p.unitType),
              ),
              style: AppTypography.tabular(
                const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              inputFormatters: [QuantityPolicy.formatterForUnit(p.unitType)],
              onChanged: (_) => setState(() => _errorText = null),
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Miqdor (${DecimalUtils.unitLabel(p.unitType)})',
                errorText: _errorText,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final q in [2, 3, 5, 10])
                  ActionChip(
                    label: Text('$q'),
                    onPressed: () => _applyQuickQty(Decimal.fromInt(q)),
                  ),
                if (hasPack) ...[
                  ActionChip(
                    label: Text(
                      '1 $packName (${DecimalUtils.formatQty(p.packageQty)})',
                    ),
                    onPressed: () => _applyQuickQty(p.packageQty),
                  ),
                  ActionChip(
                    label: Text('2 $packName'),
                    onPressed: () =>
                        _applyQuickQty(p.packageQty * Decimal.fromInt(2)),
                  ),
                ],
              ],
            ),
            if (previewTotal != null) ...[
              const SizedBox(height: 10),
              Text(
                'Jami: ${DecimalUtils.formatUzs(previewTotal)}',
                style: AppTypography.tabular(
                  const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.emeraldInk,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(AppStringsUz.cancel),
        ),
        FilledButton(onPressed: _submit, child: const Text(AppStringsUz.save)),
      ],
    );
  }
}
