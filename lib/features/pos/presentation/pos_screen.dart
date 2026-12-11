import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_input_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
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
  String? _lastScannedLabel;
  bool _scannerExpanded = false;
  bool _scannerPaused = false;

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    _searchController.dispose();
    _cartScrollController.dispose();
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
    final entry =
        await ref.read(posControllerProvider.notifier).lookupByCode(code);
    if (!mounted) return;

    if (entry == null) {
      final isOwner =
          ref.read(authControllerProvider).user?.role == UserRole.owner;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${AppStringsUz.scannerProductNotFound}: $code'),
          duration: const Duration(seconds: 3),
          action:
              isOwner
                  ? SnackBarAction(
                    label: "Qo'shish",
                    onPressed:
                        () => context.go(
                          '/owner/products/new?barcode=${Uri.encodeComponent(code)}',
                        ),
                  )
                  : null,
        ),
      );
      return;
    }

    await _onProductSelected(entry);
  }

  Future<void> _openCheckout() async {
    setState(() => _scannerPaused = true);
    final PosCheckoutResult? result;
    try {
      result = await showCheckoutSheet(context);
    } finally {
      if (mounted) setState(() => _scannerPaused = false);
    }
    if (result == null || !mounted) return;

    final changeSuffix =
        result.changeDue != null && result.changeDue! > Decimal.zero
            ? ' • Qaytim: ${DecimalUtils.formatUzs(result.changeDue!)}'
            : '';
    final warningSuffix =
        result.negativeStockProductNames.isEmpty
            ? ''
            : ' • Manfiy qoldiq: ${result.negativeStockProductNames.join(', ')}';

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${AppStringsUz.saleCompleted} '
          '${DecimalUtils.formatUzs(result.totalAmount)}$changeSuffix$warningSuffix',
        ),
        duration: Duration(seconds: changeSuffix.isNotEmpty ? 5 : 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final posState = ref.watch(posControllerProvider);
    final quickPicksAsync = ref.watch(posQuickPicksProvider);
    final searchResultsAsync = ref.watch(posSearchResultsProvider);

    return Column(
      children: [
        Container(
          color: AppColors.surface,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            children: [
              if (_scannerExpanded) ...[
                SizedBox(
                  height: 196,
                  child: AndroidCameraScanner(
                    mode: ScannerMode.continuous,
                    onCodeDetected:
                        (code) => unawaited(_onBarcodeScanned(code)),
                    onClose: () => setState(() => _scannerExpanded = false),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      onChanged:
                          (val) => ref
                              .read(posControllerProvider.notifier)
                              .setSearchQuery(val),
                      decoration: InputDecoration(
                        hintText: AppStringsUz.searchProductHint,
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon:
                            posState.searchQuery.isEmpty
                                ? null
                                : IconButton(
                                  onPressed: () {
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
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      backgroundColor:
                          _scannerExpanded
                              ? AppColors.brandSlate
                              : AppColors.surfaceSubtle,
                      foregroundColor:
                          _scannerExpanded
                              ? Colors.white
                              : AppColors.inkPrimary,
                      side: const BorderSide(color: AppColors.border),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    onPressed:
                        () => setState(
                          () => _scannerExpanded = !_scannerExpanded,
                        ),
                    icon: Icon(
                      _scannerExpanded
                          ? Icons.videocam_off_outlined
                          : Icons.qr_code_scanner_rounded,
                      size: 20,
                    ),
                    label: Text(
                      _scannerExpanded
                          ? AppStringsUz.scannerClose
                          : AppStringsUz.scannerOpen,
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.outlined(
                    tooltip: AppStringsUz.tabHistory,
                    onPressed: () => context.go('/sales'),
                    icon: const Icon(Icons.receipt_long_rounded, size: 20),
                  ),
                ],
              ),
              quickPicksAsync.when(
                data: (picks) {
                  if (picks.isEmpty) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: SizedBox(
                      height: 38,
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
                            onPressed:
                                () => unawaited(_onProductSelected(entry)),
                          );
                        },
                      ),
                    ),
                  );
                },
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
              ),
              if (_lastScannedLabel != null) ...[
                const SizedBox(height: 8),
                AppAlertBanner(
                  message: _lastScannedLabel!,
                  tone: AppAlertTone.success,
                  icon: Icons.check_circle_outline_rounded,
                ),
              ],
            ],
          ),
        ),
        const Divider(height: 1),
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
                    final isLow = entry.effectiveStock <= Decimal.zero;
                    return AppSurfaceCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      onTap: () {
                        _searchController.clear();
                        ref
                            .read(posControllerProvider.notifier)
                            .setSearchQuery('');
                        unawaited(_onProductSelected(entry));
                      },
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.product.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.inkPrimary,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  DecimalUtils.formatUzs(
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
                              ],
                            ),
                          ),
                          StatusPill(
                            label: DecimalUtils.formatQty(
                              entry.effectiveStock,
                              unitType: entry.product.unitType,
                            ),
                            tone:
                                isLow ? StatusTone.warning : StatusTone.neutral,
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
            child:
                posState.items.isEmpty
                    ? AppEmptyState(
                      icon: Icons.shopping_cart_outlined,
                      title: 'Savat bo\'sh',
                      subtitle:
                          'Shtrix-kod skanerlang yoki yuqoridan tovar qidiring',
                      actionLabel:
                          _scannerExpanded ? null : AppStringsUz.scannerOpen,
                      onAction:
                          _scannerExpanded
                              ? null
                              : () => setState(() => _scannerExpanded = true),
                    )
                    : ListView.separated(
                      controller: _cartScrollController,
                      padding: const EdgeInsets.all(AppSpacing.md),
                      itemCount: posState.items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = posState.items[index];
                        final willGoNegative =
                            item.effectiveStock - item.quantity < Decimal.zero;
                        return AppSurfaceCard(
                          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                          borderColor:
                              willGoNegative
                                  ? AppColors.amberBorder
                                  : AppColors.border,
                          onTap:
                              item.product.unitType == 'kg'
                                  ? () => unawaited(_editCartItemQuantity(item))
                                  : null,
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            item.product.name,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 15,
                                              color: AppColors.inkPrimary,
                                            ),
                                          ),
                                        ),
                                      ],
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
                                    Row(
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
                                        if (willGoNegative) ...[
                                          const SizedBox(width: 8),
                                          const StatusPill(
                                            label: 'Manfiy',
                                            tone: StatusTone.warning,
                                            icon: Icons.warning_amber_rounded,
                                          ),
                                        ],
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
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      constraints: const BoxConstraints(
                                        minWidth: 40,
                                        minHeight: 40,
                                      ),
                                      onPressed:
                                          () => ref
                                              .read(
                                                posControllerProvider.notifier,
                                              )
                                              .decrementLine(item.lineKey),
                                      icon: Icon(
                                        item.quantity <= Decimal.one &&
                                                item.product.unitType != 'kg'
                                            ? Icons.delete_outline_rounded
                                            : Icons.remove_rounded,
                                        size: 18,
                                        color: AppColors.inkPrimary,
                                      ),
                                    ),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.sm,
                                      ),
                                      onTap:
                                          () => unawaited(
                                            _editCartItemQuantity(item),
                                          ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 6,
                                        ),
                                        child: Text(
                                          DecimalUtils.formatQty(item.quantity),
                                          style: AppTypography.tabular(
                                            const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13.5,
                                              decoration:
                                                  TextDecoration.underline,
                                              decorationStyle:
                                                  TextDecorationStyle.dotted,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      constraints: const BoxConstraints(
                                        minWidth: 40,
                                        minHeight: 40,
                                      ),
                                      onPressed:
                                          () => ref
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
                        );
                      },
                    ),
          ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: const BoxDecoration(
            color: AppColors.inkPrimary,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${posState.totalLineCount} ta mahsulot',
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      DecimalUtils.formatUzs(posState.totalAmount),
                      style: AppTypography.tabular(
                        const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (posState.items.isNotEmpty) ...[
                IconButton(
                  tooltip: 'Savatni tozalash',
                  onPressed: _confirmClearCart,
                  icon: const Icon(
                    Icons.delete_sweep_outlined,
                    color: Color(0xFF94A3B8),
                  ),
                ),
                const SizedBox(width: 4),
              ],
              TactilePress(
                enabled: posState.items.isNotEmpty,
                child: FilledButton.icon(
                  onPressed: posState.items.isEmpty ? null : _openCheckout,
                  icon: const Icon(Icons.payments_rounded),
                  label: const Text(AppStringsUz.checkoutButton),
                ),
              ),
            ],
          ),
        ),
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
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.item.product.name),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: AppTypography.tabular(
          const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        inputFormatters: [DecimalTextInputFormatter(decimalRange: 3)],
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: 'Miqdor (${widget.item.product.unitType})',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(Decimal.zero),
          style: TextButton.styleFrom(foregroundColor: AppColors.crimson),
          child: const Text(AppStringsUz.deleteEvent),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(AppStringsUz.cancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text(AppStringsUz.save),
        ),
      ],
    );
  }
}
