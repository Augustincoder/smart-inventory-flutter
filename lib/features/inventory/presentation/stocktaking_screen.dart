import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/decimal_input_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/catalog_providers.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../scanner/presentation/android_camera_scanner.dart';
import 'inventory_controller.dart';

class StocktakingScreen extends ConsumerStatefulWidget {
  const StocktakingScreen({this.initialProductId, super.key});

  final String? initialProductId;

  @override
  ConsumerState<StocktakingScreen> createState() => _StocktakingScreenState();
}

class _StocktakingScreenState extends ConsumerState<StocktakingScreen> {
  final _searchController = TextEditingController();
  final _actualController = TextEditingController();
  final _noteController = TextEditingController(text: 'Reviziya');

  String _query = '';
  ProductWithEffectiveStock? _selected;
  String? _errorText;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialProductId != null) {
      unawaited(_loadInitialProduct(widget.initialProductId!));
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _actualController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialProduct(String id) async {
    final entry =
        await ref.read(appDatabaseProvider).productDao.watchProductById(id).first;
    if (entry != null && mounted) {
      setState(() => _selected = entry);
    }
  }

  Future<void> _scanProduct() async {
    final code = await showSingleBarcodeScannerSheet(context);
    if (code == null || !mounted) return;
    final found = await ref.read(appDatabaseProvider).productDao.findByCode(code);
    if (!mounted) return;
    if (found == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${AppStringsUz.scannerProductNotFound}: $code')),
      );
      return;
    }
    setState(() {
      _selected = found;
      _query = '';
      _searchController.clear();
      _errorText = null;
    });
  }

  Future<void> _submit() async {
    final selected = _selected;
    if (selected == null) return;

    final actual = DecimalUtils.tryParse(_actualController.text);
    if (actual == null || actual < Decimal.zero) {
      setState(
        () => _errorText = 'Haqiqiy qoldiq 0 yoki undan katta bo\'lishi kerak',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    try {
      await ref
          .read(inventoryControllerProvider)
          .submitStocktakingAdjustment(
            productId: selected.product.id,
            actualQty: actual,
            note: _noteController.text,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStringsUz.adjustmentSuccess)),
      );
      context.go('/owner/inventory');
    } on InventoryOperationException catch (e) {
      if (mounted) {
        setState(() {
          _errorText = e.message;
          _submitting = false;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _errorText = e.message;
          _submitting = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorText = AppStringsUz.unknownError;
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final searchResultsAsync =
        _query.trim().isEmpty
            ? null
            : ref.watch(productSearchProvider(_query));
    final parsedActual = DecimalUtils.tryParse(_actualController.text);
    final diff =
        _selected != null && parsedActual != null
            ? DecimalUtils.roundQty(parsedActual - _selected!.effectiveStock)
            : null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => context.go('/owner/inventory'),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            Text(
              AppStringsUz.stocktakingTitle,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchController,
                onChanged: (val) => setState(() => _query = val),
                decoration: const InputDecoration(
                  hintText: AppStringsUz.searchProductHint,
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              onPressed: _scanProduct,
              icon: const Icon(Icons.qr_code_scanner_rounded),
              label: const Text(AppStringsUz.scannerOpen),
            ),
          ],
        ),
        if (searchResultsAsync != null) ...[
          const SizedBox(height: 8),
          searchResultsAsync.when(
            loading: () => const SizedBox.shrink(),
            error: (_, _) => const SizedBox.shrink(),
            data: (results) {
              return Column(
                children: results
                    .take(6)
                    .map(
                      (entry) => Card(
                        child: ListTile(
                          title: Text(entry.product.name),
                          subtitle: Text(
                            '${AppStringsUz.systemStockLabel}: ${DecimalUtils.formatQty(entry.effectiveStock, unitType: entry.product.unitType)}',
                          ),
                          onTap: () {
                            setState(() {
                              _selected = entry;
                              _query = '';
                              _searchController.clear();
                              _errorText = null;
                            });
                          },
                        ),
                      ),
                    )
                    .toList(growable: false),
              );
            },
          ),
        ],
        if (_selected != null) ...[
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _selected!.product.name,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${AppStringsUz.systemStockLabel}: '
                    '${DecimalUtils.formatQty(_selected!.effectiveStock, unitType: _selected!.product.unitType)}',
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _actualController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      DecimalTextInputFormatter(decimalRange: 3),
                    ],
                    onChanged: (_) => setState(() => _errorText = null),
                    decoration: InputDecoration(
                      labelText:
                          '${AppStringsUz.actualStockLabel} (${_selected!.product.unitType})',
                    ),
                  ),
                  if (diff != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color:
                            diff == Decimal.zero
                                ? Colors.grey.shade100
                                : (diff > Decimal.zero
                                    ? Colors.green.shade50
                                    : Colors.red.shade50),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${AppStringsUz.diffLabel}: ${diff > Decimal.zero ? '+' : ''}${DecimalUtils.formatQty(diff, unitType: _selected!.product.unitType)}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color:
                              diff == Decimal.zero
                                  ? Colors.grey.shade800
                                  : (diff > Decimal.zero
                                      ? Colors.green.shade900
                                      : Colors.red.shade900),
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _noteController,
                    decoration: const InputDecoration(labelText: 'Izoh'),
                  ),
                  if (_errorText != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _errorText!,
                      style: const TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _submitting ? null : _submit,
                    child: const Text(AppStringsUz.confirmAdjustmentButton),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
