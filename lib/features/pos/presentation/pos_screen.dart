import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../scanner/presentation/android_camera_scanner.dart';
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
  bool _scannerExpanded = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _onProductSelected(ProductWithEffectiveStock entry) async {
    if (entry.product.unitType == 'kg') {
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
      }
      return;
    }

    ref.read(posControllerProvider.notifier).addUnitProduct(entry);
  }

  Future<void> _onBarcodeScanned(String code) async {
    final entry =
        await ref.read(posControllerProvider.notifier).lookupByCode(code);
    if (!mounted) return;

    if (entry == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${AppStringsUz.scannerProductNotFound}: $code'),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    await _onProductSelected(entry);
  }

  Future<void> _openCheckout() async {
    final result = await showCheckoutSheet(context);
    if (result == null || !mounted) return;

    final warningSuffix =
        result.negativeStockProductNames.isEmpty
            ? ''
            : ' • Manfiy qoldiq: ${result.negativeStockProductNames.join(', ')}';

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${AppStringsUz.saleCompleted} '
          '${DecimalUtils.formatUzs(result.totalAmount)}$warningSuffix',
        ),
        duration: const Duration(seconds: 3),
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
        if (_scannerExpanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: SizedBox(
              height: 200,
              child: AndroidCameraScanner(
                mode: ScannerMode.continuous,
                onCodeDetected: (code) => unawaited(_onBarcodeScanned(code)),
                onClose: () => setState(() => _scannerExpanded = false),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged:
                      (val) =>
                          ref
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
                onPressed:
                    () => setState(() => _scannerExpanded = !_scannerExpanded),
                icon: Icon(
                  _scannerExpanded
                      ? Icons.videocam_off_outlined
                      : Icons.qr_code_scanner_rounded,
                ),
                label: Text(
                  _scannerExpanded
                      ? AppStringsUz.scannerClose
                      : AppStringsUz.scannerOpen,
                ),
              ),
              const SizedBox(width: 4),
              IconButton.outlined(
                tooltip: AppStringsUz.tabHistory,
                onPressed: () => context.go('/sales'),
                icon: const Icon(Icons.receipt_long_rounded),
              ),
            ],
          ),
        ),
        quickPicksAsync.when(
          data: (picks) {
            if (picks.isEmpty) return const SizedBox.shrink();
            return SizedBox(
              height: 46,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: picks.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final entry = picks[index];
                  return ActionChip(
                    avatar: const Icon(Icons.bolt_rounded, size: 16),
                    label: Text(entry.product.name),
                    onPressed: () => unawaited(_onProductSelected(entry)),
                  );
                },
              ),
            );
          },
          loading: () => const SizedBox.shrink(),
          error: (_, _) => const SizedBox.shrink(),
        ),
        if (posState.searchQuery.trim().isNotEmpty)
          Expanded(
            child: searchResultsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text('Xatolik: $err')),
              data: (results) {
                if (results.isEmpty) {
                  return const Center(
                    child: Text(AppStringsUz.scannerProductNotFound),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: results.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final entry = results[index];
                    return Card(
                      child: ListTile(
                        title: Text(
                          entry.product.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${DecimalUtils.formatUzs(entry.product.sellingPrice)} • '
                          'Qoldiq: ${DecimalUtils.formatQty(entry.effectiveStock, unitType: entry.product.unitType)}',
                        ),
                        trailing: const Icon(Icons.add_circle_outline_rounded),
                        onTap: () {
                          _searchController.clear();
                          ref
                              .read(posControllerProvider.notifier)
                              .setSearchQuery('');
                          unawaited(_onProductSelected(entry));
                        },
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
                    ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          AppStringsUz.emptyCartMessage,
                          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                            color: Colors.grey.shade600,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                    : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: posState.items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = posState.items[index];
                        final willGoNegative =
                            item.effectiveStock - item.quantity < Decimal.zero;
                        return Card(
                          child: ListTile(
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item.product.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (willGoNegative)
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    size: 18,
                                    color: Colors.amber.shade800,
                                  ),
                              ],
                            ),
                            subtitle: Text(
                              '${DecimalUtils.formatQty(item.quantity, unitType: item.product.unitType)} × '
                              '${DecimalUtils.formatUzs(item.unitPrice)} = '
                              '${DecimalUtils.formatUzs(item.lineTotal)}',
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  onPressed:
                                      () => ref
                                          .read(posControllerProvider.notifier)
                                          .decrementLine(item.lineKey),
                                  icon: const Icon(Icons.remove_circle_outline),
                                ),
                                IconButton(
                                  onPressed:
                                      () => ref
                                          .read(posControllerProvider.notifier)
                                          .incrementLine(item.lineKey),
                                  icon: const Icon(Icons.add_circle_outline),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
          ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Colors.grey.shade200)),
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
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Text(
                      DecimalUtils.formatUzs(posState.totalAmount),
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: posState.items.isEmpty ? null : _openCheckout,
                icon: const Icon(Icons.payments_rounded),
                label: const Text(AppStringsUz.checkoutButton),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
