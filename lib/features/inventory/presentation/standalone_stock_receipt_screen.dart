import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/draft_form_mixin.dart';
import '../../../core/utils/money_input_formatter.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../core/widgets/money_field.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/catalog_providers.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../../data/remote/catalog_api.dart';
import '../../../sync/sync_engine.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../products/domain/unit_presets.dart';
import '../../products/presentation/widgets/package_editor.dart';
import '../../scanner/presentation/android_camera_scanner.dart';
import '../domain/receipt_models.dart';
import 'inventory_controller.dart';
import 'invoice_review_screen.dart';
import 'receipt_line_sheet.dart';

final _negativeStockProductsProvider =
    Provider.autoDispose<AsyncValue<List<ProductWithEffectiveStock>>>((ref) {
      return ref.watch(activeProductsProvider).whenData(
            (list) => list
                .where((e) => e.effectiveStock < Decimal.zero)
                .toList(growable: false),
          );
    });

class StandaloneStockReceiptScreen extends ConsumerStatefulWidget {
  const StandaloneStockReceiptScreen({
    this.initialProductId,
    this.backRoute,
    super.key,
  });

  final String? initialProductId;
  final String? backRoute;

  @override
  ConsumerState<StandaloneStockReceiptScreen> createState() =>
      _StandaloneStockReceiptScreenState();
}

class _StandaloneStockReceiptScreenState
    extends ConsumerState<StandaloneStockReceiptScreen>
    with DraftFormMixin<StandaloneStockReceiptScreen> {
  static const _uuid = Uuid();
  final _supplierController = TextEditingController();
  final _searchController = TextEditingController();
  final _paidAmountController = TextEditingController();
  final _picker = ImagePicker();
  final List<ReceiptLineDraft> _lines = <ReceiptLineDraft>[];
  String _draftEventId = const Uuid().v4();
  String _query = '';
  String _paymentStatus = 'paid';
  bool _submitting = false;

  String get _backRoute =>
      widget.backRoute ??
      (ref.read(authControllerProvider).user?.role == UserRole.owner
          ? '/owner/inventory'
          : '/stock');

  @override
  String get draftKey => 'stock_receipt:new';

  @override
  bool get draftEnabled => widget.initialProductId == null;

  @override
  Map<String, dynamic> collectDraft() => {
    'eventId': _draftEventId,
    'supplierNote': _supplierController.text,
    'paymentStatus': _paymentStatus,
    'paidAmount': _paidAmountController.text,
    'lines': _lines.map((l) => l.toDraftJson()).toList(growable: false),
  };

  @override
  void applyDraft(Map<String, dynamic> data) {
    final savedEventId = data['eventId'] as String?;
    if (savedEventId != null && savedEventId.trim().isNotEmpty) {
      _draftEventId = savedEventId.trim();
    }
    _supplierController.text = (data['supplierNote'] as String?) ?? '';
    _paymentStatus = (data['paymentStatus'] as String?) ?? 'paid';
    final paid = data['paidAmount'] as String?;
    if (paid != null && paid.isNotEmpty) {
      _paidAmountController.text = MoneyInputFormatter.format(paid);
    }
    final rawLines = data['lines'];
    if (rawLines is List) {
      _lines
        ..clear()
        ..addAll(
          rawLines.whereType<Map>().map(
            (e) => ReceiptLineDraft.fromDraftJson(e.cast<String, dynamic>()),
          ),
        );
    }
  }

  @override
  void initState() {
    super.initState();
    if (draftEnabled) {
      unawaited(restoreDraft());
    }
    unawaited(_recoverLostInvoiceImage());
    if (widget.initialProductId != null &&
        widget.initialProductId!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openInitialProduct(widget.initialProductId!));
      });
    }
  }

  Future<void> _recoverLostInvoiceImage() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final response = await _picker.retrieveLostData();
      if (response.isEmpty || response.file == null || !mounted) return;
      final file = response.file!;
      final filename = file.name.isEmpty ? 'invoice.jpg' : file.name;
      await _openInvoiceReview(
        imagePath: file.path,
        filename: filename,
      );
    } catch (_) {
      // Ignore if platform channel is unavailable (e.g., tests or unsupported OEM).
    }
  }

  Future<void> _openInitialProduct(String productId) async {
    final entry = await ref
        .read(appDatabaseProvider)
        .productDao
        .watchProductById(productId)
        .first;
    if (entry != null && mounted) {
      await _addProduct(entry);
    }
  }

  @override
  void dispose() {
    disposeDraft();
    _supplierController.dispose();
    _searchController.dispose();
    _paidAmountController.dispose();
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
    final isOwner =
        ref.read(authControllerProvider).user?.role == UserRole.owner;
    final draft = await showReceiptLineSheet(
      context,
      productId: p.id,
      productName: p.name,
      unitType: p.unitType,
      packageName: p.packageName,
      packageQty: p.packageQty,
      defaultUnitCost: isOwner ? (p.costPrice ?? Decimal.zero) : Decimal.zero,
      sellingPrice: p.sellingPrice,
      currentStock: entry.effectiveStock,
      submitLabel: "Qo'shish",
    );
    if (draft != null && mounted) {
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _lines.add(draft);
        _query = '';
        _searchController.clear();
      });
      scheduleDraftSave();
    }
  }

  Future<void> _editLine(int index) async {
    final existing = _lines[index];
    final productEntry = await ref
        .read(appDatabaseProvider)
        .productDao
        .watchProductById(existing.productId)
        .first;
    if (!mounted) return;
    final isOwner =
        ref.read(authControllerProvider).user?.role == UserRole.owner;
    final draft = await showReceiptLineSheet(
      context,
      productId: existing.productId,
      productName: existing.productName,
      unitType: existing.unitType,
      packageName: existing.packageName,
      packageQty: existing.packageQty,
      defaultUnitCost: isOwner
          ? (productEntry?.product.costPrice ?? existing.resolvedUnitCost)
          : existing.resolvedUnitCost,
      initialQty: existing.inputQty,
      initialCost: existing.inputCost,
      initialMode: existing.inputMode,
      initialPackageQtyOverride: existing.packageQtyOverride,
      sellingPrice: productEntry?.product.sellingPrice,
      currentStock: productEntry?.effectiveStock,
      initialExpiryDate: existing.expiryDate,
      initialNewSellingPrice: existing.newSellingPrice,
      submitLabel: AppStringsUz.save,
    );
    if (draft != null && mounted) {
      setState(() => _lines[index] = draft);
      scheduleDraftSave();
    }
  }

  Future<void> _handleBack() async {
    if (_lines.isEmpty) {
      context.go(_backRoute);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Kirimni bekor qilish'),
        content: const Text(
          'Saqlanmagan kirim satrlari bor. Chiqib ketasizmi?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text(AppStringsUz.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.crimson),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Chiqish'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      context.go(_backRoute);
    }
  }

  Future<void> _scanProduct() async {
    final code = await showSingleBarcodeScannerSheet(context);
    if (code == null || !mounted) return;
    final found = await ref
        .read(appDatabaseProvider)
        .productDao
        .findByCode(code);
    if (!mounted) return;
    if (found == null) {
      final isOwner =
          ref.read(authControllerProvider).user?.role == UserRole.owner;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${AppStringsUz.scannerProductNotFound}: $code'),
          action: isOwner
              ? SnackBarAction(
                  label: "Qo'shish",
                  onPressed: () => unawaited(
                    _showQuickCreateProductSheet(initialBarcode: code),
                  ),
                )
              : null,
        ),
      );
      return;
    }
    await _addProduct(found);
  }

  Future<void> _showQuickCreateProductSheet({
    String? initialName,
    String? initialBarcode,
  }) async {
    final created = await showModalBottomSheet<ProductWithEffectiveStock>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _QuickCreateProductSheet(
        initialName: initialName,
        initialBarcode: initialBarcode,
      ),
    );
    if (created != null && mounted) {
      await _addProduct(created);
    }
  }

  String _guessMimeType(String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.heic')) return 'image/heic';
    if (lower.endsWith('.heif')) return 'image/heif';
    return 'image/jpeg';
  }

  Future<void> _scanInvoiceWithAi() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                AppStringsUz.aiInvoicePickTitle,
                style: Theme.of(
                  sheetCtx,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.camera_alt_rounded),
                title: const Text(AppStringsUz.aiInvoiceCameraOption),
                onTap: () => Navigator.of(sheetCtx).pop(ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text(AppStringsUz.aiInvoiceGalleryOption),
                onTap: () => Navigator.of(sheetCtx).pop(ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !mounted) return;

    final file = await _picker.pickImage(
      source: source,
      maxWidth: 1800,
      maxHeight: 1800,
      imageQuality: 85,
    );
    if (file == null || !mounted) return;

    final filename = file.name.isEmpty ? 'invoice.jpg' : file.name;
    await _openInvoiceReview(
      imagePath: file.path,
      filename: filename,
    );
  }

  Future<void> _openInvoiceReview({
    required String imagePath,
    required String filename,
  }) async {
    final result = await Navigator.of(context).push<InvoiceReviewResult>(
      MaterialPageRoute<InvoiceReviewResult>(
        builder: (_) => InvoiceReviewScreen(
          imagePath: imagePath,
          filename: filename,
          mimeType: _guessMimeType(filename),
          hasExistingDraftLines: _lines.isNotEmpty,
        ),
      ),
    );

    if (result == null || !mounted) return;
    if (result.committed) {
      if (_lines.isEmpty) {
        await clearDraft();
        if (mounted) context.go(_backRoute);
      }
      return;
    }

    if (result.lines.isNotEmpty) {
      setState(() {
        _lines.addAll(result.lines);
        if (_supplierController.text.trim().isEmpty &&
            result.supplierNote != null &&
            result.supplierNote!.isNotEmpty) {
          _supplierController.text = result.supplierNote!;
        }
      });
      scheduleDraftSave();
    }
  }

  Future<void> _saveReceipt() async {
    if (_submitting || _lines.isEmpty) return;
    setState(() => _submitting = true);
    try {
      final result = await ref
          .read(inventoryControllerProvider)
          .submitOfflineReceipt(
            lines: _lines,
            supplierNote: _supplierController.text,
            paymentStatus: _paymentStatus,
            paidAmount: _paymentStatus == 'partial'
                ? DecimalUtils.tryParse(_paidAmountController.text)
                : null,
            eventId: _draftEventId,
          );
      if (!mounted) return;
      if (result.status == ReceiptSubmitStatus.syncError) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.crimson,
            content: Text(
              result.errorMessage ?? 'Serverga sinxronlashda xatolik yuz berdi',
            ),
          ),
        );
        setState(() => _submitting = false);
        return;
      }
      final msg = result.status == ReceiptSubmitStatus.synced
          ? 'Kirim saqlandi va ombor qoldiqlari yangilandi'
          : AppStringsUz.receiptSavedSuccess;
      _draftEventId = _uuid.v4();
      await clearDraft();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      context.go(_backRoute);
    } on InventoryOperationException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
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
    final searchResultsAsync = _query.trim().isEmpty
        ? null
        : ref.watch(productSearchProvider(_query));
    final negProductsAsync = ref.watch(_negativeStockProductsProvider);

    final isOwner =
        ref.watch(authControllerProvider).user?.role == UserRole.owner;
    final totalCost = _totalCost;
    final partialPaid = _paymentStatus == 'partial'
        ? (DecimalUtils.tryParse(_paidAmountController.text) ?? Decimal.zero)
        : Decimal.zero;
    final remainingDebt = totalCost > partialPaid
        ? DecimalUtils.roundMoney(totalCost - partialPaid)
        : Decimal.zero;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_handleBack());
      },
      child: Column(
        children: [
          AppSubPageHeader(
            title: AppStringsUz.receiptTitle,
            onBack: _handleBack,
            trailing: (!isOwner || _lines.isEmpty)
                ? null
                : FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    onPressed: _scanInvoiceWithAi,
                    icon: const Icon(Icons.document_scanner_rounded, size: 16),
                    label: const Text(AppStringsUz.aiInvoiceScanButton),
                  ),
          ),
          Container(
            color: AppColors.surface,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (draftWasRestored) ...[
                  const AppAlertBanner(
                    message: AppStringsUz.draftRestored,
                    tone: AppAlertTone.info,
                    icon: Icons.restore_rounded,
                  ),
                  const SizedBox(height: 8),
                ],
                TextField(
                  controller: _supplierController,
                  onChanged: (_) => scheduleDraftSave(),
                  decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.local_shipping_outlined, size: 18),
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
                        decoration: InputDecoration(
                          hintText: AppStringsUz.searchProductHint,
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Tozalash',
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _query = '');
                                  },
                                  icon: const Icon(Icons.clear_rounded),
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: AppStringsUz.scannerOpen,
                      onPressed: _scanProduct,
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                    ),
                  ],
                ),
                negProductsAsync.when(
                  data: (negList) {
                    if (negList.isEmpty || _query.trim().isNotEmpty) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            "Manfiy qoldiqlar — tez qo'shish:",
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.crimsonInk,
                            ),
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            height: 42,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: negList.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (context, idx) {
                                final entry = negList[idx];
                                return ActionChip(
                                  backgroundColor: AppColors.crimsonBg,
                                  side: const BorderSide(
                                    color: AppColors.crimsonBorder,
                                  ),
                                  avatar: const Icon(
                                    Icons.warning_amber_rounded,
                                    size: 16,
                                    color: AppColors.crimson,
                                  ),
                                  label: Text(
                                    '${entry.product.name} (${DecimalUtils.formatQty(entry.effectiveStock, unitType: entry.product.unitType)})',
                                    style: AppTypography.tabular(
                                      const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.crimsonInk,
                                      ),
                                    ),
                                  ),
                                  onPressed: () =>
                                      unawaited(_addProduct(entry)),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                  loading: () => const SizedBox.shrink(),
                  error: (_, _) => const SizedBox.shrink(),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (searchResultsAsync != null)
            Expanded(
              child: searchResultsAsync.when(
                loading: () => ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: 4,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, _) =>
                      const AppSkeletonBox(height: 68, radius: AppRadius.lg),
                ),
                error: (err, _) => Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Center(
                    child: AppErrorState(
                      message: AppStringsUz.unknownError,
                      onRetry: () => setState(() {}),
                    ),
                  ),
                ),
                data: (results) {
                  if (results.isEmpty) {
                    return AppEmptyState(
                      icon: Icons.inventory_2_outlined,
                      title: AppStringsUz.scannerProductNotFound,
                      subtitle: '"${_query.trim()}" topilmadi',
                      actionLabel: isOwner ? '+ Yangi tovar yaratish' : null,
                      onAction: isOwner
                          ? () => unawaited(
                              _showQuickCreateProductSheet(
                                initialName: _query.trim(),
                              ),
                            )
                          : null,
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: results.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final entry = results[index];
                      return AppSurfaceCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        onTap: () => _addProduct(entry),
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
                                    ),
                                  ),
                                  Text(
                                    'Qoldiq: ${DecimalUtils.formatQty(entry.effectiveStock, unitType: entry.product.unitType)}',
                                    style: AppTypography.tabular(
                                      const TextStyle(
                                        fontSize: 12.5,
                                        color: AppColors.inkSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.add_circle_rounded,
                              color: AppColors.emerald,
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
              child: _lines.isEmpty
                  ? AppEmptyState(
                      icon: Icons.add_box_outlined,
                      title: 'Kirim ro\'yxati bo\'sh',
                      subtitle: isOwner
                          ? 'Yuk xatini AI orqali rasmga oling, shtrix-kod skanerlang yoki yuqoridan qidiring'
                          : 'Shtrix-kod skanerlang yoki yuqoridan qidiring',
                      actionLabel: isOwner
                          ? AppStringsUz.aiInvoiceScanButton
                          : null,
                      onAction: isOwner ? _scanInvoiceWithAi : null,
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      itemCount: _lines.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final line = _lines[index];
                        final unitLabel = UnitSpec.forType(
                          line.unitType,
                        ).shortLabel;
                        final packLabel =
                            (line.packageName != null &&
                                line.packageName!.trim().isNotEmpty)
                            ? line.packageName!.trim()
                            : 'qadoq';
                        final qtyDetail =
                            line.inputMode == ReceiptInputMode.package
                            ? '${DecimalUtils.formatQty(line.inputQty)} $packLabel × ${DecimalUtils.formatQty(line.effectivePackageQty)} = +${DecimalUtils.formatQty(line.resolvedBaseQty, unitType: line.unitType)}'
                            : '+${DecimalUtils.formatQty(line.resolvedBaseQty, unitType: line.unitType)}';
                        return AppSurfaceCard(
                          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                          onTap: () => _editLine(index),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      line.productName,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '$qtyDetail • ${DecimalUtils.formatUzs(line.resolvedUnitCost)}/$unitLabel',
                                      style: AppTypography.tabular(
                                        const TextStyle(
                                          fontSize: 12,
                                          color: AppColors.inkSecondary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'Jami: ${DecimalUtils.formatUzs(line.lineCost)}',
                                      style: AppTypography.tabular(
                                        const TextStyle(
                                          fontSize: 13,
                                          color: AppColors.emeraldInk,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    if (line.expiryDate != null ||
                                        line.newSellingPrice != null) ...[
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          if (line.expiryDate != null)
                                            StatusPill(
                                              icon: Icons.event_outlined,
                                              label:
                                                  'Muddat: ${line.expiryDate!.year}-${line.expiryDate!.month.toString().padLeft(2, '0')}-${line.expiryDate!.day.toString().padLeft(2, '0')}',
                                              tone: StatusTone.neutral,
                                            ),
                                          if (line.newSellingPrice != null)
                                            StatusPill(
                                              icon: Icons.sell_outlined,
                                              label:
                                                  'Yangi narx: ${DecimalUtils.formatUzs(line.newSellingPrice!)}',
                                              tone: StatusTone.success,
                                            ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: AppStringsUz.deleteEvent,
                                onPressed: () {
                                  final removed = line;
                                  setState(() => _lines.removeAt(index));
                                  scheduleDraftSave();
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        '${removed.productName} olib tashlandi',
                                      ),
                                      action: SnackBarAction(
                                        label: 'Qaytarish',
                                        onPressed: () {
                                          if (mounted) {
                                            setState(
                                              () => _lines.insert(
                                                index.clamp(0, _lines.length),
                                                removed,
                                              ),
                                            );
                                            scheduleDraftSave();
                                          }
                                        },
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: AppColors.crimson,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          Container(
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (isOwner && _lines.isNotEmpty) ...[
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                            value: 'paid',
                            label: Text('To\'landi'),
                          ),
                          ButtonSegment(
                            value: 'unpaid',
                            label: Text('Qarzga'),
                          ),
                          ButtonSegment(
                            value: 'partial',
                            label: Text('Qisman'),
                          ),
                        ],
                        selected: {_paymentStatus},
                        onSelectionChanged: (s) {
                          setState(() => _paymentStatus = s.first);
                          scheduleDraftSave();
                        },
                      ),
                      if (_paymentStatus == 'partial') ...[
                        const SizedBox(height: 8),
                        MoneyField(
                          controller: _paidAmountController,
                          labelText: 'To\'langan summa (so\'m)',
                          isDense: true,
                          onChanged: (_) {
                            setState(() {});
                            scheduleDraftSave();
                          },
                        ),
                        if (totalCost > Decimal.zero) ...[
                          const SizedBox(height: 4),
                          Text(
                            (partialPaid <= Decimal.zero ||
                                    partialPaid >= totalCost)
                                ? "To'langan summa 0 dan katta va jami summadan kam bo'lishi kerak"
                                : 'Yetkazib beruvchiga qarz: ${DecimalUtils.formatUzs(remainingDebt)}',
                            style: AppTypography.tabular(
                              TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: (partialPaid <= Decimal.zero ||
                                        partialPaid >= totalCost)
                                    ? AppColors.crimsonInk
                                    : AppColors.amberInk,
                              ),
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: 12),
                    ] else if (!isOwner) ...[
                      const AppAlertBanner(
                        message:
                            'Sotuvchi kirimi "to\'lanmagan / egasi tekshirishi kutilmoqda" holatida saqlanadi',
                        tone: AppAlertTone.info,
                        icon: Icons.info_outline_rounded,
                      ),
                      const SizedBox(height: 12),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${_lines.length} ta satr',
                                style: AppTypography.tabular(
                                  const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.inkMuted,
                                  ),
                                ),
                              ),
                              Text(
                                DecimalUtils.formatUzs(totalCost),
                                style: AppTypography.tabular(
                                  Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ),
                        TactilePress(
                          enabled:
                              _lines.isNotEmpty &&
                              !_submitting &&
                              (!isOwner ||
                                  _paymentStatus != 'partial' ||
                                  (partialPaid > Decimal.zero &&
                                      partialPaid < totalCost)),
                          child: FilledButton(
                            onPressed:
                                _lines.isEmpty ||
                                    _submitting ||
                                    (isOwner &&
                                        _paymentStatus == 'partial' &&
                                        (partialPaid <= Decimal.zero ||
                                            partialPaid >= totalCost))
                                ? null
                                : _saveReceipt,
                            child: _submitting
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text(AppStringsUz.save),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickCreateProductSheet extends ConsumerStatefulWidget {
  const _QuickCreateProductSheet({this.initialName, this.initialBarcode});

  final String? initialName;
  final String? initialBarcode;

  @override
  ConsumerState<_QuickCreateProductSheet> createState() =>
      _QuickCreateProductSheetState();
}

class _QuickCreateProductSheetState
    extends ConsumerState<_QuickCreateProductSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _barcodeController;
  final _packNameController = TextEditingController();
  final _packQtyController = TextEditingController();
  final _sellingPriceController = TextEditingController();
  String _unitType = 'pcs';
  bool _hasPackage = false;
  bool _saving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName ?? '');
    _barcodeController = TextEditingController(
      text: widget.initialBarcode ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _barcodeController.dispose();
    _packNameController.dispose();
    _packQtyController.dispose();
    _sellingPriceController.dispose();
    super.dispose();
  }

  void _onUnitChanged(String next) {
    if (next == _unitType) return;
    setState(() {
      _unitType = next;
      _errorText = null;
      // Presets belong to one unit (`qop 50 kg`), so a unit switch must not
      // leave a `blok` package on a kilogram product.
      if (_hasPackage &&
          (_packNameController.text.trim().isEmpty ||
              UnitSpec.isPresetPackName(_packNameController.text))) {
        _packNameController.clear();
        _packQtyController.clear();
      }
    });
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final sellingPrice = DecimalUtils.tryParse(_sellingPriceController.text);
    final spec = UnitSpec.forType(_unitType);
    final pack = ResolvedPackage.resolve(
      spec: spec,
      hasPackage: _hasPackage,
      rawName: _packNameController.text,
      rawQty: _packQtyController.text,
    );
    if (pack == null) {
      setState(
        () => _errorText =
            'Qadoq ichidagi miqdor 1 dan katta bo\'lishi kerak (yoki qadoqni o\'chiring)',
      );
      return;
    }
    if (sellingPrice == null || sellingPrice <= Decimal.zero) {
      setState(
        () => _errorText = 'Sotuv narxi 0 dan katta bo\'lishi shart',
      );
      return;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });

    try {
      final created = await ref
          .read(catalogApiProvider)
          .createProduct(
            ProductUpsertRequest(
              barcode: _barcodeController.text,
              shortCode: '',
              name: _nameController.text,
              unitType: _unitType,
              packageName: pack.name,
              packageQty: pack.qty,
              costPrice: Decimal.zero,
              sellingPrice: sellingPrice,
              minStock: Decimal.zero,
              isQuickPick: false,
            ),
          );
      await ref.read(syncEngineProvider.notifier).syncNow();
      final id = created['id'] as String?;
      if (id == null) {
        if (mounted) Navigator.of(context).pop();
        return;
      }
      final entry = await ref
          .read(appDatabaseProvider)
          .productDao
          .watchProductById(id)
          .first;
      if (mounted) {
        Navigator.of(context).pop(entry);
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _errorText = e.message;
          _saving = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorText = AppStringsUz.unknownError;
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final spec = UnitSpec.forType(_unitType);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Tezkor yangi tovar',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _nameController,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Mahsulot nomi *',
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Mahsulot nomini kiriting'
                      : null,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _barcodeController,
                        decoration: const InputDecoration(
                          labelText: 'Shtrix-kod (ixtiyoriy)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: AppStringsUz.scannerOpen,
                      onPressed: () async {
                        final code = await showSingleBarcodeScannerSheet(
                          context,
                        );
                        if (code != null && mounted) {
                          setState(() => _barcodeController.text = code);
                        }
                      },
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment<String>(value: 'pcs', label: Text('Dona')),
                    ButtonSegment<String>(value: 'kg', label: Text('Kg')),
                    ButtonSegment<String>(value: 'l', label: Text('Litr')),
                  ],
                  selected: <String>{_unitType},
                  onSelectionChanged: (sel) => _onUnitChanged(sel.first),
                ),
                const SizedBox(height: 4),
                PackageEditor(
                  unitType: _unitType,
                  hasPackage: _hasPackage,
                  onHasPackageChanged: (val) {
                    setState(() {
                      _hasPackage = val;
                      _errorText = null;
                    });
                  },
                  nameController: _packNameController,
                  qtyController: _packQtyController,
                  onChanged: () {
                    if (mounted) setState(() => _errorText = null);
                  },
                ),
                const SizedBox(height: 6),
                MoneyField(
                  controller: _sellingPriceController,
                  labelText: '1 ${spec.shortLabel} sotuv narxi',
                  validator: (v) {
                    final parsed = DecimalUtils.tryParse(v);
                    if (parsed == null || parsed <= Decimal.zero) {
                      return 'Narx 0 dan katta bo\'lishi kerak';
                    }
                    return null;
                  },
                ),
                if (_errorText != null) ...[
                  const SizedBox(height: 10),
                  AppAlertBanner(
                    message: _errorText!,
                    tone: AppAlertTone.danger,
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                FilledButton(
                  onPressed: _saving ? null : _submit,
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Yaratish va kirim qilish'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
