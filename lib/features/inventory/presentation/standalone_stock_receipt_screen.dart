import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/catalog_providers.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../scanner/presentation/android_camera_scanner.dart';
import '../domain/receipt_models.dart';
import 'inventory_controller.dart';
import 'receipt_line_sheet.dart';

class StandaloneStockReceiptScreen extends ConsumerStatefulWidget {
  const StandaloneStockReceiptScreen({super.key});

  @override
  ConsumerState<StandaloneStockReceiptScreen> createState() =>
      _StandaloneStockReceiptScreenState();
}

class _StandaloneStockReceiptScreenState
    extends ConsumerState<StandaloneStockReceiptScreen> {
  final _supplierController = TextEditingController();
  final _searchController = TextEditingController();
  final List<ReceiptLineDraft> _lines = <ReceiptLineDraft>[];
  String _query = '';
  bool _submitting = false;

  @override
  void dispose() {
    _supplierController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Decimal get _totalCost {
    var sum = Decimal.zero;
    for (final line in _lines) {
      sum += line.lineCost;
    }
    return DecimalUtils.roundMoney(sum);
  }

  Future<void> _addProduct(ProductWithEffectiveStock entry) async {
    final p = entry.product;
    final draft = await showReceiptLineSheet(
      context,
      productId: p.id,
      productName: p.name,
      unitType: p.unitType,
      packageName: p.packageName,
      packageQty: p.packageQty,
      defaultUnitCost: p.costPrice ?? Decimal.zero,
    );
    if (draft != null && mounted) {
      setState(() {
        _lines.add(draft);
        _query = '';
        _searchController.clear();
      });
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
    await _addProduct(found);
  }

  Future<void> _saveReceipt() async {
    if (_lines.isEmpty) return;
    setState(() => _submitting = true);
    try {
      await ref
          .read(inventoryControllerProvider)
          .submitOfflineReceipt(
            lines: _lines,
            supplierNote: _supplierController.text,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStringsUz.receiptSavedSuccess)),
      );
      context.go('/owner/inventory');
    } on InventoryOperationException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
        setState(() => _submitting = false);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStringsUz.unknownError)),
        );
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final searchResultsAsync =
        _query.trim().isEmpty
            ? null
            : ref.watch(productSearchProvider(_query));

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: () => context.go('/owner/inventory'),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  Text(
                    AppStringsUz.receiptTitle,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _supplierController,
                decoration: const InputDecoration(
                  labelText: AppStringsUz.supplierNoteHint,
                  hintText: 'Masalan: Asosiy ulgurji',
                ),
              ),
              const SizedBox(height: 8),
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
            ],
          ),
        ),
        if (searchResultsAsync != null)
          Expanded(
            child: searchResultsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text('Xatolik: $err')),
              data: (results) {
                return ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: results.length,
                  itemBuilder: (context, index) {
                    final entry = results[index];
                    return Card(
                      child: ListTile(
                        title: Text(entry.product.name),
                        subtitle: Text(
                          'Qoldiq: ${DecimalUtils.formatQty(entry.effectiveStock, unitType: entry.product.unitType)}',
                        ),
                        trailing: const Icon(Icons.add_rounded),
                        onTap: () => _addProduct(entry),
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
                _lines.isEmpty
                    ? const Center(
                      child: Text('Kirim qilish uchun mahsulot qo\'shing'),
                    )
                    : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: _lines.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final line = _lines[index];
                        return Card(
                          child: ListTile(
                            title: Text(
                              line.productName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              '+${DecimalUtils.formatQty(line.resolvedBaseQty, unitType: line.unitType)} • '
                              'Jami: ${DecimalUtils.formatUzs(line.lineCost)}',
                            ),
                            trailing: IconButton(
                              onPressed:
                                  () => setState(() => _lines.removeAt(index)),
                              icon: const Icon(Icons.delete_outline_rounded),
                            ),
                          ),
                        );
                      },
                    ),
          ),
        Container(
          padding: const EdgeInsets.all(16),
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
                    Text('${_lines.length} ta satr'),
                    Text(
                      DecimalUtils.formatUzs(_totalCost),
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton(
                onPressed:
                    _lines.isEmpty || _submitting ? null : _saveReceipt,
                child: const Text(AppStringsUz.save),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
