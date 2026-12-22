import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/money_input_formatter.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../core/widgets/money_field.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/catalog_providers.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../../data/remote/catalog_api.dart';
import '../../../data/remote/inventory_api.dart';
import '../../../sync/sync_engine.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../products/domain/unit_presets.dart';
import '../../products/presentation/widgets/package_editor.dart';
import '../../scanner/presentation/android_camera_scanner.dart';
import '../domain/invoice_review_models.dart';
import '../domain/receipt_models.dart';
import 'inventory_controller.dart';
import 'receipt_line_sheet.dart';
import 'widgets/receipt_confirm_sheet.dart';

class InvoiceReviewResult {
  const InvoiceReviewResult._({
    required this.committed,
    this.lines = const <ReceiptLineDraft>[],
    this.supplierNote,
  });

  const InvoiceReviewResult.committed() : this._(committed: true);

  const InvoiceReviewResult.appendLines({
    required List<ReceiptLineDraft> lines,
    String? supplierNote,
  }) : this._(committed: false, lines: lines, supplierNote: supplierNote);

  final bool committed;
  final List<ReceiptLineDraft> lines;
  final String? supplierNote;
}

class InvoiceReviewScreen extends ConsumerStatefulWidget {
  const InvoiceReviewScreen({
    this.imageBytes,
    this.imagePath,
    required this.filename,
    required this.mimeType,
    this.hasExistingDraftLines = false,
    super.key,
  }) : assert(imageBytes != null || imagePath != null);

  final Uint8List? imageBytes;
  final String? imagePath;
  final String filename;
  final String mimeType;
  final bool hasExistingDraftLines;

  @override
  ConsumerState<InvoiceReviewScreen> createState() =>
      _InvoiceReviewScreenState();
}

class _InvoiceReviewScreenState extends ConsumerState<InvoiceReviewScreen> {
  static const _uuid = Uuid();
  static const _recentHashesMetaKey = 'ai_invoice_recent_hashes';
  final _supplierController = TextEditingController();
  final _picker = ImagePicker();

  Uint8List? _imageBytes;
  String? _imagePath;
  late String _filename;
  late String _mimeType;
  final String _draftEventId = const Uuid().v4();

  bool _loading = true;
  bool _submitting = false;
  bool _confirming = false;
  String? _errorText;
  ParsedInvoiceDto? _parsed;
  List<InvoiceReviewLine> _lines = <InvoiceReviewLine>[];

  @override
  void initState() {
    super.initState();
    _imageBytes = widget.imageBytes;
    _imagePath = widget.imagePath;
    _filename = widget.filename;
    _mimeType = widget.mimeType;
    unawaited(_analyzeInvoice());
  }

  @override
  void dispose() {
    _supplierController.dispose();
    super.dispose();
  }

  Future<void> _analyzeInvoice() async {
    setState(() {
      _loading = true;
      _errorText = null;
    });

    try {
      final resp = await ref
          .read(inventoryApiProvider)
          .parseInvoiceImage(
            bytes: _imageBytes,
            imagePath: _imagePath,
            filename: _filename,
            mimeType: _mimeType,
          );
      if (!mounted) return;
      _supplierController.text = resp.supplierNote ?? '';
      setState(() {
        _parsed = resp;
        _lines = resp.items
            .map((dto) => InvoiceReviewLine.fromDto(dto, lineKey: _uuid.v4()))
            .toList(growable: true);
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _errorText = e.message;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorText = AppStringsUz.unknownError;
          _loading = false;
        });
      }
    }
  }

  Future<void> _pickAnotherImage() async {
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

    setState(() {
      _imageBytes = null;
      _imagePath = file.path;
      _filename = file.name.isEmpty ? 'invoice.jpg' : file.name;
      _mimeType = _guessMimeType(_filename);
    });
    await _analyzeInvoice();
  }

  Widget _buildImageWidget({int? cacheWidth, BoxFit fit = BoxFit.contain}) {
    if (_imagePath != null && _imagePath!.isNotEmpty) {
      return Image.file(
        File(_imagePath!),
        cacheWidth: cacheWidth,
        fit: fit,
      );
    }
    return Image.memory(
      _imageBytes!,
      cacheWidth: cacheWidth,
      fit: fit,
    );
  }

  String _guessMimeType(String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.heic')) return 'image/heic';
    if (lower.endsWith('.heif')) return 'image/heif';
    return 'image/jpeg';
  }

  void _openImagePreview() {
    unawaited(
      showDialog<void>(
        context: context,
        builder: (dialogCtx) => Dialog.fullscreen(
          backgroundColor: Colors.black,
          child: Stack(
            children: [
              Center(
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 5.0,
                  child: _buildImageWidget(fit: BoxFit.contain),
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: SafeArea(
                  child: IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => Navigator.of(dialogCtx).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editLine(int index) async {
    final line = _lines[index];
    if (!line.isMatched) {
      await _linkExistingProduct(index);
      return;
    }

    final draft = await showReceiptLineSheet(
      context,
      productId: line.matchedProductId!,
      productName: line.matchedProductName ?? line.rawName,
      unitType: line.unitType,
      packageName: line.packageName,
      packageQty: line.packageQty,
      defaultUnitCost: line.matchedCostPrice ?? line.resolvedUnitCost,
      initialQty: line.inputQty,
      initialCost: line.inputCost,
      initialMode: line.inputMode,
      initialPackageQtyOverride: line.packageQtyOverride,
      sellingPrice: line.sellingPrice,
      initialExpiryDate: line.expiryDate,
      initialNewSellingPrice: line.newSellingPrice,
      submitLabel: AppStringsUz.save,
    );
    if (draft != null && mounted) {
      setState(() {
        _lines[index] = line.copyWith(
          inputMode: draft.inputMode,
          inputQty: draft.inputQty,
          inputCost: draft.inputCost,
          packageQtyOverride: draft.packageQtyOverride,
          clearPackageQtyOverride: draft.packageQtyOverride == null,
          expiryDate: draft.expiryDate,
          clearExpiryDate: draft.expiryDate == null,
          newSellingPrice: draft.newSellingPrice,
          clearNewSellingPrice: draft.newSellingPrice == null,
          hasInvalidQuantity: false,
          hasInvalidCost: false,
          included: true,
          clearWarning: true,
        );
      });
    }
  }

  Future<void> _linkExistingProduct(int index) async {
    final picked = await _showProductPickerSheet();
    if (picked == null || !mounted) return;
    final p = picked.product;
    final current = _lines[index];
    final hasPack = p.packageQty > Decimal.one;
    final nextMode =
        current.inputMode == ReceiptInputMode.package && hasPack
        ? ReceiptInputMode.package
        : ReceiptInputMode.unit;
    setState(() {
      _lines[index] = current.copyWith(
        matchedProductId: p.id,
        matchedProductName: p.name,
        unitType: p.unitType,
        packageName: p.packageName,
        packageQty: p.packageQty,
        clearPackageQtyOverride: true,
        clearNewSellingPrice: true,
        sellingPrice: p.sellingPrice,
        matchedCostPrice: p.costPrice,
        inputMode: nextMode,
        confidence: 'high',
        clearWarning: true,
      );
    });
  }

  Future<void> _createAndLinkProduct(int index) async {
    final line = _lines[index];
    final created = await showModalBottomSheet<LocalProduct>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _QuickCreateProductSheet(initialLine: line),
    );
    if (created != null && mounted) {
      final hasPack = created.packageQty > Decimal.one;
      setState(() {
        _lines[index] = line.copyWith(
          matchedProductId: created.id,
          matchedProductName: created.name,
          unitType: created.unitType,
          packageName: created.packageName,
          packageQty: created.packageQty,
          clearPackageQtyOverride: true,
          clearNewSellingPrice: true,
          sellingPrice: created.sellingPrice,
          matchedCostPrice: created.costPrice,
          inputMode:
              line.inputMode == ReceiptInputMode.package && hasPack
              ? ReceiptInputMode.package
              : ReceiptInputMode.unit,
          confidence: 'high',
          clearWarning: true,
        );
      });
    }
  }

  Future<void> _addManualLine() async {
    final picked = await _showProductPickerSheet();
    if (picked == null || !mounted) return;
    final p = picked.product;
    final draft = await showReceiptLineSheet(
      context,
      productId: p.id,
      productName: p.name,
      unitType: p.unitType,
      packageName: p.packageName,
      packageQty: p.packageQty,
      defaultUnitCost: p.costPrice ?? Decimal.zero,
      sellingPrice: p.sellingPrice,
      submitLabel: "Qo'shish",
    );
    if (draft != null && mounted) {
      setState(() {
        _lines.add(
          InvoiceReviewLine(
            lineKey: _uuid.v4(),
            rawName: p.name,
            matchedProductId: p.id,
            matchedProductName: p.name,
            unitType: p.unitType,
            packageName: p.packageName,
            packageQty: p.packageQty,
            sellingPrice: p.sellingPrice,
            matchedCostPrice: p.costPrice,
            inputMode: draft.inputMode,
            inputQty: draft.inputQty,
            inputCost: draft.inputCost,
            packageQtyOverride: draft.packageQtyOverride,
            expiryDate: draft.expiryDate,
            newSellingPrice: draft.newSellingPrice,
            confidence: 'high',
          ),
        );
      });
    }
  }

  Future<ProductWithEffectiveStock?> _showProductPickerSheet() {
    return showModalBottomSheet<ProductWithEffectiveStock>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _ProductPickerSheet(),
    );
  }

  List<InvoiceReviewLine> get _includedLines =>
      _lines.where((l) => l.included).toList(growable: false);

  int get _unmatchedIncludedCount =>
      _includedLines.where((l) => !l.isMatched).length;

  int get _invalidIncludedCount =>
      _includedLines.where((l) => l.hasValidationError).length;

  Decimal get _includedTotalCost {
    var sum = Decimal.zero;
    for (final line in _includedLines) {
      sum += line.lineCost;
    }
    return DecimalUtils.roundMoney(sum);
  }

  String _invoiceSignature(String supplier, Decimal total) {
    final datePart = (_parsed?.invoiceDate ?? '').trim();
    final normSupplier = supplier.trim().toLowerCase();
    return '$normSupplier|$datePart|${DecimalUtils.toApiMoneyString(total)}';
  }

  Future<String?> _checkDuplicateWarning(String signature) async {
    if (signature.startsWith('||')) return null;
    try {
      final raw = await ref
          .read(appDatabaseProvider)
          .syncDao
          .getMeta(_recentHashesMetaKey);
      if (raw == null || raw.isEmpty) return null;
      final list = (jsonDecode(raw) as List<dynamic>).map((e) => e.toString());
      if (list.contains(signature)) {
        return 'Shunga o\'xshash yuk xati (yetkazib beruvchi + sana + jami summa) avval kiritilgan bo\'lishi mumkin.';
      }
    } catch (_) {}
    return null;
  }

  Future<void> _recordInvoiceSignature(String signature) async {
    try {
      final syncDao = ref.read(appDatabaseProvider).syncDao;
      final raw = await syncDao.getMeta(_recentHashesMetaKey);
      final existing = raw == null || raw.isEmpty
          ? <String>[]
          : (jsonDecode(raw) as List<dynamic>)
              .map((e) => e.toString())
              .toList(growable: true);
      existing.remove(signature);
      existing.insert(0, signature);
      if (existing.length > 30) {
        existing.removeRange(30, existing.length);
      }
      await syncDao.setMeta(_recentHashesMetaKey, jsonEncode(existing));
    } catch (_) {}
  }

  void _appendToReceipt() {
    if (_submitting || _confirming) return;
    if (_invalidIncludedCount > 0 || _unmatchedIncludedCount > 0) return;
    setState(() => _submitting = true);
    final drafts = _includedLines
        .map((l) => l.toReceiptLineDraft())
        .toList(growable: false);
    Navigator.of(context).pop(
      InvoiceReviewResult.appendLines(
        lines: drafts,
        supplierNote: _supplierController.text.trim(),
      ),
    );
  }

  Future<void> _confirmAndSubmit() async {
    if (_submitting || _confirming) return;
    final included = _includedLines;
    if (included.isEmpty ||
        _unmatchedIncludedCount > 0 ||
        _invalidIncludedCount > 0) {
      return;
    }

    final drafts = included
        .map((l) => l.toReceiptLineDraft())
        .toList(growable: false);
    final isOwner =
        ref.read(authControllerProvider).user?.role == UserRole.owner;
    final signature = _invoiceSignature(
      _supplierController.text,
      _includedTotalCost,
    );
    final duplicateWarning = await _checkDuplicateWarning(signature);
    if (!mounted) return;

    _confirming = true;
    final ReceiptConfirmResult? confirm;
    try {
      confirm = await showReceiptConfirmSheet(
        context,
        lines: drafts,
        initialSupplierNote: _supplierController.text,
        isOwner: isOwner,
        duplicateWarning: duplicateWarning,
        title: 'AI kirimni tasdiqlash',
        confirmLabel: AppStringsUz.aiInvoiceConfirmSubmit,
      );
    } finally {
      _confirming = false;
    }
    if (confirm == null || !mounted) return;

    setState(() => _submitting = true);
    try {
      final result = await ref
          .read(inventoryControllerProvider)
          .submitOfflineReceipt(
            lines: drafts,
            supplierNote: confirm.supplierNote,
            paymentStatus: confirm.paymentStatus,
            paidAmount: confirm.paidAmount,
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
      await _recordInvoiceSignature(signature);
      if (!mounted) return;
      final msg = result.status == ReceiptSubmitStatus.synced
          ? 'Kirim saqlandi va ombor qoldiqlari yangilandi!'
          : AppStringsUz.receiptSavedSuccess;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      Navigator.of(context).pop(const InvoiceReviewResult.committed());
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
    final included = _includedLines;
    final unmatchedCount = _unmatchedIncludedCount;
    final invalidCount = _invalidIncludedCount;
    final canConfirm =
        !_loading &&
        !_submitting &&
        included.isNotEmpty &&
        unmatchedCount == 0 &&
        invalidCount == 0;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            AppSubPageHeader(
              title: AppStringsUz.aiInvoiceReviewTitle,
              onBack: () => Navigator.of(context).pop(),
              trailing: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                onTap: _openImagePreview,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.image_outlined,
                        size: 16,
                        color: AppColors.brandSlate,
                      ),
                      SizedBox(width: 4),
                      Text(
                        'Rasm',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.inkPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_loading)
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  children: [
                    AppSurfaceCard(
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            child: SizedBox(
                              width: 56,
                              height: 72,
                              child: _buildImageWidget(
                                cacheWidth: 160,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  AppStringsUz.aiInvoiceAnalyzing,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.inkPrimary,
                                  ),
                                ),
                                SizedBox(height: 8),
                                LinearProgressIndicator(
                                  minHeight: 3,
                                  color: AppColors.emerald,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    const AppSkeletonBox(height: 84, radius: AppRadius.lg),
                    const SizedBox(height: 8),
                    const AppSkeletonBox(height: 84, radius: AppRadius.lg),
                    const SizedBox(height: 8),
                    const AppSkeletonBox(height: 84, radius: AppRadius.lg),
                  ],
                ),
              )
            else if (_errorText != null)
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  children: [
                    AppErrorState(
                      message: _errorText!,
                      onRetry: _analyzeInvoice,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    OutlinedButton.icon(
                      onPressed: _pickAnotherImage,
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Boshqa rasm tanlash'),
                    ),
                  ],
                ),
              )
            else ...[
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  children: [
                    AppSurfaceCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _supplierController,
                            decoration: const InputDecoration(
                              labelText: AppStringsUz.supplierNoteHint,
                              hintText: 'Masalan: Asosiy ulgurji',
                            ),
                          ),
                          if (_parsed?.extractedGrandTotal != null) ...[
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Yuk xatidagi jami:',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.inkSecondary,
                                  ),
                                ),
                                Text(
                                  DecimalUtils.formatUzs(
                                    _parsed!.extractedGrandTotal!,
                                  ),
                                  style: AppTypography.tabular(
                                    const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.inkPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (_parsed != null &&
                              _parsed!.warnings.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            ..._parsed!.warnings.map(
                              (w) => Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: AppAlertBanner(
                                  message: w,
                                  tone: AppAlertTone.warning,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '${included.length} ta tanlandi',
                                  style: AppTypography.tabular(
                                    const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.inkSecondary,
                                    ),
                                  ),
                                ),
                                if (unmatchedCount > 0)
                                  StatusPill(
                                    label: '$unmatchedCount ta bog\'lanmagan',
                                    tone: StatusTone.warning,
                                  ),
                              ],
                            ),
                          ),
                          TextButton.icon(
                            onPressed: _pickAnotherImage,
                            icon: const Icon(Icons.refresh_rounded, size: 16),
                            label: const Text('Qayta rasm'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (_lines.isEmpty)
                      AppEmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: 'Yuk xatida satr topilmadi',
                        subtitle: 'Tovarlarni qo\'lda qo\'shishingiz mumkin',
                        actionLabel: AppStringsUz.aiInvoiceAddManual,
                        onAction: _addManualLine,
                      )
                    else
                      ...List.generate(_lines.length, (index) {
                        final line = _lines[index];
                        final showRawSubtitle =
                            line.isMatched &&
                            line.rawName.toLowerCase() !=
                                (line.matchedProductName ?? '').toLowerCase();
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: AppSurfaceCard(
                            padding: const EdgeInsets.fromLTRB(6, 10, 10, 10),
                            borderColor: !line.included
                                ? (line.hasValidationError
                                      ? AppColors.crimsonBorder
                                      : AppColors.border)
                                : line.hasValidationError
                                ? AppColors.crimsonBorder
                                : !line.isMatched
                                ? AppColors.amberBorder
                                : (line.costAboveSelling ||
                                      line.warning != null)
                                ? AppColors.amberBorder
                                : AppColors.border,
                            onTap: () => unawaited(_editLine(index)),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Checkbox(
                                      activeColor: AppColors.emerald,
                                      value: line.included,
                                      onChanged: (val) {
                                        if ((val ?? false) &&
                                            line.hasValidationError) {
                                          unawaited(_editLine(index));
                                          return;
                                        }
                                        setState(() {
                                          _lines[index] = line.copyWith(
                                            included: val ?? true,
                                          );
                                        });
                                      },
                                    ),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  line.matchedProductName ??
                                                      line.rawName,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                    color: line.included
                                                        ? AppColors.inkPrimary
                                                        : AppColors.inkMuted,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              StatusPill(
                                                label: !line.isMatched
                                                    ? 'Bog\'lanmagan'
                                                    : line.confidence == 'high'
                                                    ? 'Mos'
                                                    : 'Tekshiring',
                                                tone:
                                                    !line.isMatched ||
                                                        line.confidence !=
                                                            'high'
                                                    ? StatusTone.warning
                                                    : StatusTone.success,
                                              ),
                                            ],
                                          ),
                                          if (showRawSubtitle) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              'Yuk xatida: ${line.rawName}',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: AppColors.inkMuted,
                                              ),
                                            ),
                                          ],
                                          const SizedBox(height: 4),
                                          Text(
                                            '+${DecimalUtils.formatQty(line.resolvedBaseQty, unitType: line.unitType)} • '
                                            '${DecimalUtils.formatUzs(line.resolvedUnitCost)}/${UnitSpec.forType(line.unitType).shortLabel} • '
                                            'Jami: ${DecimalUtils.formatUzs(line.lineCost)}',
                                            style: AppTypography.tabular(
                                              const TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.emeraldInk,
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
                                          if (line.warning != null) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              line.warning!,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.amberInk,
                                              ),
                                            ),
                                          ],
                                          if (line.costAboveSelling) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              'Kelish narxi sotuv narxidan (${DecimalUtils.formatUzs(line.sellingPrice!)}) yuqori',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.crimsonInk,
                                              ),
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
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              '${removed.matchedProductName ?? removed.rawName} olib tashlandi',
                                            ),
                                            action: SnackBarAction(
                                              label: 'Qaytarish',
                                              onPressed: () {
                                                if (mounted) {
                                                  setState(
                                                    () => _lines.insert(
                                                      index.clamp(
                                                        0,
                                                        _lines.length,
                                                      ),
                                                      removed,
                                                    ),
                                                  );
                                                }
                                              },
                                            ),
                                          ),
                                        );
                                      },
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        color: AppColors.crimson,
                                        size: 20,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Padding(
                                  padding: const EdgeInsets.only(left: 12),
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      if (!line.isMatched) ...[
                                        FilledButton.tonalIcon(
                                          onPressed: () => unawaited(
                                            _linkExistingProduct(index),
                                          ),
                                          icon: const Icon(
                                            Icons.link_rounded,
                                            size: 16,
                                          ),
                                          label: const Text(
                                            AppStringsUz.aiInvoiceLinkProduct,
                                          ),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: () => unawaited(
                                            _createAndLinkProduct(index),
                                          ),
                                          icon: const Icon(
                                            Icons.add_rounded,
                                            size: 16,
                                          ),
                                          label: const Text(
                                            AppStringsUz.aiInvoiceCreateProduct,
                                          ),
                                        ),
                                      ] else ...[
                                        TextButton.icon(
                                          onPressed: () => unawaited(
                                            _linkExistingProduct(index),
                                          ),
                                          icon: const Icon(
                                            Icons.swap_horiz_rounded,
                                            size: 16,
                                          ),
                                          label: const Text('Almashtirish'),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      onPressed: _addManualLine,
                      icon: const Icon(Icons.add_rounded),
                      label: const Text(AppStringsUz.aiInvoiceAddManual),
                    ),
                  ],
                ),
              ),
              Container(
                decoration: const BoxDecoration(color: AppColors.inkPrimary),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (unmatchedCount > 0 || invalidCount > 0)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              invalidCount > 0
                                  ? '$invalidCount ta satrda miqdor/narx noto\'g\'ri — tahrirlang'
                                  : '$unmatchedCount ta tanlangan tovarni bog\'lang yoki belgisini oling',
                              style: const TextStyle(
                                color: Color(0xFFFBBF24),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        if (widget.hasExistingDraftLines)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 6),
                            child: Text(
                              'Mavjud kirim qoralamasi saqlanib qoladi — satrlar unga qo\'shiladi.',
                              style: TextStyle(
                                color: Color(0xFF93C5FD),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${included.length} ta satr',
                                style: const TextStyle(
                                  color: Color(0xFF94A3B8),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(
                              DecimalUtils.formatUzs(_includedTotalCost),
                              style: AppTypography.tabular(
                                const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_parsed?.extractedGrandTotal != null &&
                            _parsed!.extractedGrandTotal !=
                                _includedTotalCost) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Yuk xati summasidan farq: ${DecimalUtils.formatUzs((_includedTotalCost - _parsed!.extractedGrandTotal!).abs())}',
                            style: AppTypography.tabular(
                              const TextStyle(
                                color: Color(0xFFFBBF24),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        if (widget.hasExistingDraftLines)
                          TactilePress(
                            enabled: canConfirm,
                            child: FilledButton.icon(
                              onPressed: canConfirm ? _appendToReceipt : null,
                              icon: const Icon(Icons.playlist_add_rounded),
                              label: const Text(
                                AppStringsUz.aiInvoiceAddToReceipt,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                        else
                          Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    side: const BorderSide(
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                  onPressed:
                                      canConfirm ? _appendToReceipt : null,
                                  child: const Text(
                                    AppStringsUz.aiInvoiceAddToReceipt,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 3,
                                child: TactilePress(
                                  enabled: canConfirm,
                                  child: FilledButton(
                                    onPressed:
                                        canConfirm ? _confirmAndSubmit : null,
                                    child: _submitting
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : const Text(
                                            AppStringsUz.aiInvoiceConfirmSubmit,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                  ),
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
          ],
        ),
      ),
    );
  }
}

class _ProductPickerSheet extends ConsumerStatefulWidget {
  const _ProductPickerSheet();

  @override
  ConsumerState<_ProductPickerSheet> createState() =>
      _ProductPickerSheetState();
}

class _ProductPickerSheetState extends ConsumerState<_ProductPickerSheet> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _scanCode() async {
    final code = await showSingleBarcodeScannerSheet(context);
    if (code == null || !mounted) return;
    final found = await ref
        .read(appDatabaseProvider)
        .productDao
        .findByCode(code);
    if (!mounted) return;
    if (found != null) {
      Navigator.of(context).pop(found);
      return;
    }
    setState(() {
      _query = code;
      _searchController.text = code;
    });
  }

  @override
  Widget build(BuildContext context) {
    final productsAsync = _query.trim().isEmpty
        ? ref.watch(_allProductsStreamProvider)
        : ref.watch(productSearchProvider(_query));

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.72,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                AppStringsUz.aiInvoiceLinkProduct,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      autofocus: true,
                      onChanged: (val) => setState(() => _query = val),
                      decoration: InputDecoration(
                        hintText: AppStringsUz.searchProductHint,
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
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
                    onPressed: _scanCode,
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: productsAsync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(child: Text('Xatolik: $e')),
                  data: (items) {
                    if (items.isEmpty) {
                      return const AppEmptyState(
                        icon: Icons.search_off_rounded,
                        title: AppStringsUz.scannerProductNotFound,
                      );
                    }
                    return ListView.separated(
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, idx) {
                        final entry = items[idx];
                        return AppSurfaceCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          onTap: () => Navigator.of(context).pop(entry),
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
                                      ),
                                    ),
                                    Text(
                                      DecimalUtils.formatUzs(
                                        entry.product.sellingPrice,
                                      ),
                                      style: AppTypography.tabular(
                                        const TextStyle(
                                          fontSize: 12.5,
                                          color: AppColors.emeraldInk,
                                          fontWeight: FontWeight.w600,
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
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final _allProductsStreamProvider = activeProductsProvider;

class _QuickCreateProductSheet extends ConsumerStatefulWidget {
  const _QuickCreateProductSheet({required this.initialLine});

  final InvoiceReviewLine initialLine;

  @override
  ConsumerState<_QuickCreateProductSheet> createState() =>
      _QuickCreateProductSheetState();
}

class _QuickCreateProductSheetState
    extends ConsumerState<_QuickCreateProductSheet> {
  late final TextEditingController _nameController;
  final _barcodeController = TextEditingController();
  final _packNameController = TextEditingController();
  final _packQtyController = TextEditingController();
  late final TextEditingController _costController;
  late final TextEditingController _sellingController;
  late String _unitType;
  bool _hasPackage = false;
  bool _submitting = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final line = widget.initialLine;
    _nameController = TextEditingController(text: line.rawName);
    _unitType =
        (line.unitType == 'kg' || line.unitType == 'l') ? line.unitType : 'pcs';

    final packQty = line.packageQtyOverride ?? line.packageQty;
    if (line.inputMode == ReceiptInputMode.package) {
      _hasPackage = true;
      _packNameController.text = line.packageName ?? '';
      if (packQty > Decimal.one) {
        _packQtyController.text = DecimalUtils.formatQty(packQty);
      }
    }

    final baseCost = line.resolvedUnitCost;
    _costController = TextEditingController(
      text: baseCost > Decimal.zero
          ? MoneyInputFormatter.format(
              DecimalUtils.toInputMoneyString(baseCost),
            )
          : '',
    );
    final suggestedSelling = baseCost > Decimal.zero
        ? _suggestSelling(baseCost)
        : Decimal.zero;
    _sellingController = TextEditingController(
      text: suggestedSelling > Decimal.zero
          ? MoneyInputFormatter.format(
              DecimalUtils.toInputMoneyString(suggestedSelling),
            )
          : '',
    );
  }

  Decimal _suggestSelling(Decimal cost) {
    final raw = DecimalUtils.divideAndRound(
      cost * Decimal.fromInt(120),
      Decimal.fromInt(100),
      2,
    );
    final hundred = Decimal.fromInt(100);
    final rounded =
        DecimalUtils.roundHalfUp(
          DecimalUtils.divideAndRound(raw, hundred, 4),
          0,
        ) *
        hundred;
    return DecimalUtils.roundMoney(rounded);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _barcodeController.dispose();
    _packNameController.dispose();
    _packQtyController.dispose();
    _costController.dispose();
    _sellingController.dispose();
    super.dispose();
  }

  void _onUnitChanged(String next) {
    if (next == _unitType) return;
    setState(() {
      _unitType = next;
      _errorText = null;
      if (_hasPackage &&
          (_packNameController.text.trim().isEmpty ||
              UnitSpec.isPresetPackName(_packNameController.text))) {
        _packNameController.clear();
        _packQtyController.clear();
      }
    });
  }

  Future<void> _save() async {
    if (_submitting) return;
    final name = _nameController.text.trim();
    final rawCostText = _costController.text.trim();
    final cost = rawCostText.isEmpty
        ? Decimal.zero
        : DecimalUtils.tryParse(rawCostText);
    final selling = DecimalUtils.tryParse(_sellingController.text);
    final spec = UnitSpec.forType(_unitType);
    final pack = ResolvedPackage.resolve(
      spec: spec,
      hasPackage: _hasPackage,
      rawName: _packNameController.text,
      rawQty: _packQtyController.text,
    );

    if (name.isEmpty) {
      setState(() => _errorText = 'Mahsulot nomini kiriting');
      return;
    }
    if (pack == null) {
      setState(
        () => _errorText =
            'Qadoq ichidagi miqdor 1 dan katta bo\'lishi kerak (yoki qadoqni o\'chiring)',
      );
      return;
    }
    if (cost == null || cost < Decimal.zero) {
      setState(() => _errorText = 'Tannarxni to\'g\'ri kiriting');
      return;
    }
    if (selling == null || selling <= Decimal.zero) {
      setState(() => _errorText = 'Sotuv narxi 0 dan katta bo\'lishi shart');
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    try {
      final createdJson = await ref
          .read(catalogApiProvider)
          .createProduct(
            ProductUpsertRequest(
              barcode: _barcodeController.text,
              name: name,
              unitType: _unitType,
              packageName: pack.name,
              packageQty: pack.qty,
              costPrice: cost,
              sellingPrice: selling,
              minStock: Decimal.zero,
              isQuickPick: false,
            ),
          );
      await ref.read(syncEngineProvider.notifier).syncNow();
      final createdId = createdJson['id'] as String;
      final local = await ref
          .read(appDatabaseProvider)
          .productDao
          .watchProductById(createdId)
          .first;
      if (!mounted) return;
      if (local != null) {
        Navigator.of(context).pop(local.product);
      } else {
        setState(() {
          _errorText = 'Tovar yaratildi, lekin lokal bazaga kelmadi';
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
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final spec = UnitSpec.forType(_unitType);
    final isOwner =
        ref.watch(authControllerProvider).user?.role == UserRole.owner;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                AppStringsUz.newProductButton,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _nameController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Mahsulot nomi *'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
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
                      final code = await showSingleBarcodeScannerSheet(context);
                      if (code != null && mounted) {
                        setState(() => _barcodeController.text = code);
                      }
                    },
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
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
              const SizedBox(height: AppSpacing.md),
              LayoutBuilder(
                builder: (context, constraints) {
                  final costField = MoneyField(
                    controller: _costController,
                    labelText: '1 ${spec.shortLabel} tannarxi',
                  );
                  final sellingField = MoneyField(
                    controller: _sellingController,
                    labelText: '1 ${spec.shortLabel} sotuv narxi *',
                  );
                  if (!isOwner) return sellingField;
                  if (constraints.maxWidth < 420) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        costField,
                        const SizedBox(height: 10),
                        sellingField,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: costField),
                      const SizedBox(width: 8),
                      Expanded(child: sellingField),
                    ],
                  );
                },
              ),
              if (_errorText != null) ...[
                const SizedBox(height: AppSpacing.md),
                AppAlertBanner(message: _errorText!, tone: AppAlertTone.danger),
              ],
              const SizedBox(height: AppSpacing.lg),
              FilledButton(
                onPressed: _submitting ? null : _save,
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
            ],
          ),
        ),
      ),
    );
  }
}
