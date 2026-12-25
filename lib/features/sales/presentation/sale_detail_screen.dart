import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/financial_error_helper.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/business_clock.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/quantity_policy.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/remote/sales_api.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../pos/domain/pos_models.dart';
import '../domain/refund_calculator.dart';
import 'sales_controller.dart';

class _ReturnTargetItem {
  const _ReturnTargetItem({
    required this.saleItemId,
    required this.productId,
    required this.name,
    required this.unitType,
    required this.quantity,
    required this.returnedQuantity,
    required this.unitPrice,
    required this.lineTotal,
    this.unitCostSnapshot,
  });

  final String saleItemId;
  final String productId;
  final String name;
  final String unitType;
  final Decimal quantity;
  final Decimal returnedQuantity;
  final Decimal unitPrice;
  final Decimal lineTotal;
  final Decimal? unitCostSnapshot;

  Decimal get remaining => DecimalUtils.roundQty(quantity - returnedQuantity);
}

class SaleDetailScreen extends ConsumerStatefulWidget {
  const SaleDetailScreen({required this.saleId, super.key});

  final String saleId;

  @override
  ConsumerState<SaleDetailScreen> createState() => _SaleDetailScreenState();
}

class _SaleDetailScreenState extends ConsumerState<SaleDetailScreen> {
  RemoteSaleDto? _remoteSale;
  bool _loadingRemote = false;
  String? _remoteError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_fetchRemoteSale());
    });
  }

  Future<void> _fetchRemoteSale() async {
    setState(() {
      _loadingRemote = true;
      _remoteError = null;
    });
    try {
      final dto = await ref.read(salesApiProvider).getSale(widget.saleId);
      if (mounted) {
        setState(() {
          _remoteSale = dto;
          _loadingRemote = false;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _remoteError = e.message;
          _loadingRemote = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _remoteError = AppStringsUz.networkError;
          _loadingRemote = false;
        });
      }
    }
  }

  String _paymentLabel(String raw) {
    for (final p in PaymentType.values) {
      if (p.value == raw) return p.labelUz;
    }
    return raw;
  }

  Future<void> _openReturnSheet({
    required List<_ReturnTargetItem> allItems,
    required bool isRemoteOnly,
    required Decimal saleTotalAmount,
    required String paymentType,
    Decimal? discountAmount,
  }) async {
    final hasReturnable = allItems.any((i) => i.remaining > Decimal.zero);
    if (!hasReturnable) return;

    final updatedRemote = await showModalBottomSheet<RemoteSaleDto?>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _ReturnSheet(
        saleId: widget.saleId,
        allItems: allItems,
        isRemoteOnly: isRemoteOnly,
        saleTotalAmount: saleTotalAmount,
        discountAmount: discountAmount,
        paymentType: paymentType,
      ),
    );

    if (!mounted) return;
    if (updatedRemote != null) {
      if (updatedRemote.id == widget.saleId && isRemoteOnly) {
        setState(() => _remoteSale = updatedRemote);
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text(AppStringsUz.returnSuccess)));
      if (!isRemoteOnly) {
        unawaited(_fetchRemoteSale());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final saleAsync = ref.watch(saleDetailProvider(widget.saleId));
    final itemsAsync = ref.watch(saleItemsProvider(widget.saleId));
    // Cost snapshots and margin are owner-only data; cashiers must never see
    // them, even inside a single receipt.
    final showProfit = ref.watch(
      authControllerProvider.select(
        (state) => state.user?.role == UserRole.owner,
      ),
    );

    return saleAsync.when(
      loading: () => Column(
        children: [
          AppSubPageHeader(
            title: 'Chek tafsiloti',
            onBack: () => context.go('/sales'),
          ),
          const Expanded(child: Center(child: CircularProgressIndicator())),
        ],
      ),
      error: (err, _) => Column(
        children: [
          AppSubPageHeader(
            title: 'Chek tafsiloti',
            onBack: () => context.go('/sales'),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Center(
                child: AppErrorState(
                  message: AppStringsUz.unknownError,
                  onRetry: () => setState(() {}),
                ),
              ),
            ),
          ),
        ],
      ),
      data: (localSale) {
        if (localSale == null) {
          if (_loadingRemote && _remoteSale == null) {
            return Column(
              children: [
                AppSubPageHeader(
                  title: 'Chek tafsiloti',
                  onBack: () => context.go('/sales'),
                ),
                const Expanded(
                  child: Center(child: CircularProgressIndicator()),
                ),
              ],
            );
          }
          final remote = _remoteSale;
          if (remote == null) {
            return Column(
              children: [
                AppSubPageHeader(
                  title: 'Chek tafsiloti',
                  onBack: () => context.go('/sales'),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: _remoteError != null
                        ? AppErrorState(
                            message: _remoteError!,
                            onRetry: _fetchRemoteSale,
                          )
                        : AppEmptyState(
                            icon: Icons.receipt_long_outlined,
                            title: 'Chek topilmadi',
                            actionLabel: 'Orqaga',
                            onAction: () => context.go('/sales'),
                          ),
                  ),
                ),
              ],
            );
          }

          final remoteItems = remote.items
              .map(
                (i) => _ReturnTargetItem(
                  saleItemId: i.id,
                  productId: i.productId,
                  name: i.productName ?? 'Tovar',
                  unitType: i.unitType ?? 'pcs',
                  quantity: i.quantity,
                  returnedQuantity: i.returnedQuantity,
                  unitPrice: i.unitPrice,
                  lineTotal: i.lineTotal,
                  unitCostSnapshot: i.unitCostSnapshot,
                ),
              )
              .toList(growable: false);

          return _buildDetailBody(
            totalAmount: remote.totalAmount,
            discountAmount: remote.discountAmount,
            totalCost: remote.totalCost,
            paymentType: remote.paymentType,
            soldAt: remote.soldAt,
            note: remote.note,
            cashierName: remote.cashierName,
            deviceId: remote.deviceId,
            syncStatus: 'synced',
            items: remoteItems,
            isRemoteOnly: true,
            showProfit: showProfit,
          );
        }

        // For synced local sales, prefer authoritative remote items when loaded
        // so server sale_item_id and cross-device returns stay accurate.
        final remote = _remoteSale;
        if (localSale.syncStatus == 'synced' && remote != null) {
          final remoteItems = remote.items
              .map(
                (i) => _ReturnTargetItem(
                  saleItemId: i.id,
                  productId: i.productId,
                  name: i.productName ?? 'Tovar',
                  unitType: i.unitType ?? 'pcs',
                  quantity: i.quantity,
                  returnedQuantity: i.returnedQuantity,
                  unitPrice: i.unitPrice,
                  lineTotal: i.lineTotal,
                  unitCostSnapshot: i.unitCostSnapshot,
                ),
              )
              .toList(growable: false);

          return _buildDetailBody(
            totalAmount: remote.totalAmount,
            discountAmount: remote.discountAmount,
            totalCost: remote.totalCost,
            paymentType: remote.paymentType,
            soldAt: remote.soldAt,
            note: remote.note,
            cashierName: remote.cashierName,
            deviceId: remote.deviceId,
            syncStatus: 'synced',
            items: remoteItems,
            isRemoteOnly: true,
            showProfit: showProfit,
          );
        }

        return itemsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => Center(child: Text('Xatolik: $err')),
          data: (localItems) {
            final remoteItemsMap = {
              for (final r in _remoteSale?.items ?? const <RemoteSaleItemDto>[])
                r.productId: r,
            };
            final targets = localItems
                .map(
                  (i) => _ReturnTargetItem(
                    saleItemId: i.id,
                    productId: i.productId,
                    name: i.productNameSnapshot,
                    unitType: i.unitTypeSnapshot,
                    quantity: i.quantity,
                    returnedQuantity: i.returnedQuantity,
                    unitPrice: i.unitPrice,
                    lineTotal: i.lineTotal,
                    unitCostSnapshot:
                        remoteItemsMap[i.productId]?.unitCostSnapshot,
                  ),
                )
                .toList(growable: false);

            return _buildDetailBody(
              totalAmount: localSale.totalAmount,
              discountAmount: localSale.discountAmount,
              totalCost: _remoteSale?.totalCost,
              paymentType: localSale.paymentType,
              soldAt: localSale.soldAt,
              note: localSale.note,
              cashierName: _remoteSale?.cashierName,
              deviceId: _remoteSale?.deviceId,
              syncStatus: localSale.syncStatus,
              items: targets,
              isRemoteOnly: false,
              showProfit: showProfit,
            );
          },
        );
      },
    );
  }

  Widget _buildDetailBody({
    required Decimal totalAmount,
    Decimal? discountAmount,
    Decimal? totalCost,
    required String paymentType,
    required DateTime soldAt,
    String? note,
    String? cashierName,
    String? deviceId,
    required String syncStatus,
    required List<_ReturnTargetItem> items,
    required bool isRemoteOnly,
    required bool showProfit,
  }) {
    final hasReturnable =
        syncStatus != 'failed' && items.any((i) => i.remaining > Decimal.zero);
    final hasAnyReturn = items.any((i) => i.returnedQuantity > Decimal.zero);
    final isFullyReturned =
        !items.any((i) => i.remaining > Decimal.zero) && items.isNotEmpty;
    final shortId = widget.saleId.length >= 6
        ? '#${widget.saleId.substring(0, 6).toUpperCase()}'
        : '#${widget.saleId}';
    final profit = totalCost != null
        ? DecimalUtils.roundMoney(totalAmount - totalCost)
        : null;
    final refundSummary = RefundCalculator.calculate(
      lines: items
          .map(
            (i) => RefundSaleLineInput(
              saleItemId: i.saleItemId,
              quantity: i.quantity,
              returnedQuantity: i.returnedQuantity,
              unitPrice: i.unitPrice,
              lineTotal: i.lineTotal,
            ),
          )
          .toList(growable: false),
      saleTotalAmount: totalAmount,
      discountAmount: discountAmount,
    );
    final effectiveDiscount = refundSummary.effectiveDiscount;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/sales');
      },
      child: Column(
        children: [
          AppSubPageHeader(
            title: 'Chek $shortId',
            subtitle: DateFormat('dd.MM.yyyy • HH:mm')
                .format(BusinessClock.toTashkentWallClock(soldAt)),
            onBack: () => context.go('/sales'),
            trailing: StatusPill(label: _paymentLabel(paymentType)),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.md),
              children: [
                AppSurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                DecimalUtils.formatUzs(totalAmount),
                                style: AppTypography.tabular(
                                  const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.inkPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (syncStatus == 'synced')
                            const Tooltip(
                              message: 'Saqlangan',
                              child: Icon(
                                Icons.cloud_done_outlined,
                                size: 18,
                                color: AppColors.emerald,
                              ),
                            )
                          else
                            StatusPill(
                              label: syncStatus == 'failed'
                                  ? AppStringsUz.statusFailed
                                  : AppStringsUz.statusPending,
                              tone: syncStatus == 'failed'
                                  ? StatusTone.danger
                                  : StatusTone.warning,
                            ),
                        ],
                      ),
                      if (effectiveDiscount > Decimal.zero) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSubtle,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  const Text(
                                    'Mahsulotlar',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.inkSecondary,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    DecimalUtils.formatUzs(
                                      refundSummary.grossSubtotal,
                                    ),
                                    style: AppTypography.tabular(
                                      const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.inkSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  const Text(
                                    'Chegirma',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.emeraldInk,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    '-${DecimalUtils.formatUzs(effectiveDiscount)}',
                                    style: AppTypography.tabular(
                                      const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.emeraldInk,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  const Text(
                                    'To\'landi',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.inkPrimary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    DecimalUtils.formatUzs(totalAmount),
                                    style: AppTypography.tabular(
                                      const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.inkPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (isFullyReturned || hasAnyReturn) ...[
                        const SizedBox(height: 8),
                        StatusPill(
                          label: isFullyReturned
                              ? 'To\'liq qaytarilgan'
                              : 'Qisman qaytarilgan',
                          tone: isFullyReturned
                              ? StatusTone.danger
                              : StatusTone.warning,
                        ),
                      ],
                      const SizedBox(height: 10),
                      Text(
                        cashierName != null
                            ? 'Sotuvchi: $cashierName'
                            : 'Sotuvchi ko\'rsatilmagan',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                          color: AppColors.inkSecondary,
                        ),
                      ),
                      if (note != null && note.trim().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.notes_rounded,
                              size: 15,
                              color: AppColors.inkMuted,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                note.trim(),
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.inkSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (showProfit && deviceId != null) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(
                              Icons.phone_android_rounded,
                              size: 15,
                              color: AppColors.inkMuted,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Qurilma: ${deviceId.length > 22 ? '${deviceId.substring(0, 12)}…${deviceId.substring(deviceId.length - 5)}' : deviceId}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.inkMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (showProfit && profit != null && !isFullyReturned) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            StatusPill(
                              icon: profit >= Decimal.zero
                                  ? Icons.trending_up_rounded
                                  : Icons.trending_down_rounded,
                              label: profit >= Decimal.zero
                                  ? 'Chek foydasi: +${DecimalUtils.formatUzs(profit)}'
                                  : 'Chek foydasi: ${DecimalUtils.formatUzs(profit)}',
                              tone: profit >= Decimal.zero
                                  ? StatusTone.success
                                  : StatusTone.danger,
                            ),
                            if (totalCost != null)
                              Text(
                                'Tannarx: ${DecimalUtils.formatUzs(totalCost)}',
                                style: AppTypography.tabular(
                                  const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.inkMuted,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Text(
                        'Tovarlar',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.inkSecondary,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${items.length} xil',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                ...items.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppSurfaceCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.inkPrimary,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${DecimalUtils.formatQty(item.quantity, unitType: item.unitType)} × '
                                  '${DecimalUtils.formatUzs(item.unitPrice)}',
                                  style: AppTypography.tabular(
                                    const TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.inkSecondary,
                                    ),
                                  ),
                                ),
                                if (showProfit &&
                                    item.unitCostSnapshot != null) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    'Tannarx: ${DecimalUtils.formatUzs(item.unitCostSnapshot!)}',
                                    style: AppTypography.tabular(
                                      const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.inkMuted,
                                      ),
                                    ),
                                  ),
                                ],
                                if (item.returnedQuantity > Decimal.zero) ...[
                                  const SizedBox(height: 4),
                                  StatusPill(
                                    label:
                                        'Qaytarilgan: ${DecimalUtils.formatQty(item.returnedQuantity, unitType: item.unitType)}',
                                    tone: StatusTone.danger,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Text(
                            DecimalUtils.formatUzs(item.lineTotal),
                            style: AppTypography.tabular(
                              const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AppColors.inkPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final text = DecimalUtils.formatCustomerReceiptText(
                          saleId: widget.saleId,
                          soldAt: soldAt,
                          paymentLabel: _paymentLabel(paymentType),
                          totalAmount: totalAmount,
                          discountAmount: effectiveDiscount,
                          // Internal staff note is intentionally excluded from
                          // customer-shared receipt text (FIN-07).
                          items: items
                              .map(
                                (i) => (
                                  name: i.name,
                                  quantity: i.quantity,
                                  unitType: i.unitType,
                                  unitPrice: i.unitPrice,
                                  lineTotal: i.lineTotal,
                                ),
                              )
                              .toList(growable: false),
                        );
                        await Clipboard.setData(ClipboardData(text: text));
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Chek nusxalandi — Telegramga yuborishingiz mumkin',
                              ),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Nusxalash'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: hasReturnable
                          ? OutlinedButton.styleFrom(
                              foregroundColor: AppColors.crimsonInk,
                              side: const BorderSide(
                                color: AppColors.crimsonBorder,
                              ),
                            )
                          : null,
                      onPressed: hasReturnable
                          ? () => unawaited(
                              _openReturnSheet(
                                allItems: items,
                                isRemoteOnly: isRemoteOnly,
                                saleTotalAmount: totalAmount,
                                discountAmount: discountAmount,
                                paymentType: paymentType,
                              ),
                            )
                          : null,
                      icon: const Icon(
                        Icons.assignment_return_outlined,
                        size: 18,
                      ),
                      label: const Text(AppStringsUz.returnAction),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReturnSheet extends ConsumerStatefulWidget {
  const _ReturnSheet({
    required this.saleId,
    required this.allItems,
    required this.isRemoteOnly,
    required this.saleTotalAmount,
    required this.paymentType,
    this.discountAmount,
  });

  final String saleId;
  final List<_ReturnTargetItem> allItems;
  final bool isRemoteOnly;
  final Decimal saleTotalAmount;
  final Decimal? discountAmount;
  final String paymentType;

  @override
  ConsumerState<_ReturnSheet> createState() => _ReturnSheetState();
}

class _ReturnSheetState extends ConsumerState<_ReturnSheet> {
  late final List<_ReturnTargetItem> _returnableItems;
  late final Map<String, TextEditingController> _qtyControllers;
  final _noteController = TextEditingController();
  static const _uuid = Uuid();
  String _returnIdempotencyKey = 'ret-${const Uuid().v4()}';
  bool _needsKeyRotation = false;
  String? _errorText;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _returnableItems = widget.allItems
        .where((i) => i.remaining > Decimal.zero)
        .toList(growable: false);
    _qtyControllers = {
      for (final item in _returnableItems)
        item.saleItemId: TextEditingController(),
    };
  }

  @override
  void dispose() {
    for (final ctrl in _qtyControllers.values) {
      ctrl.dispose();
    }
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final lines = <ReturnLineInput>[];
    for (final item in _returnableItems) {
      final raw = _qtyControllers[item.saleItemId]!.text.trim();
      if (raw.isEmpty) continue;
      final parsed = DecimalUtils.tryParse(raw);
      if (parsed == null || parsed <= Decimal.zero) {
        setState(() => _errorText = AppStringsUz.writeOffInvalidQty);
        return;
      }
      final qtyError = QuantityPolicy.validate(item.unitType, parsed);
      if (qtyError != null) {
        setState(() => _errorText = qtyError);
        return;
      }
      if (parsed > item.remaining) {
        setState(() => _errorText = AppStringsUz.returnQuantityExceeded);
        return;
      }
      lines.add(
        ReturnLineInput(
          saleItemId: item.saleItemId,
          productId: item.productId,
          quantity: parsed,
        ),
      );
    }

    if (lines.isEmpty) {
      setState(() => _errorText = AppStringsUz.returnSelectAtLeastOne);
      return;
    }

    if (_needsKeyRotation) {
      _returnIdempotencyKey = 'ret-${_uuid.v4()}';
      _needsKeyRotation = false;
    }
    setState(() {
      _submitting = true;
      _errorText = null;
    });

    try {
      if (widget.isRemoteOnly) {
        final updated = await ref
            .read(salesControllerProvider)
            .submitRemoteReturn(
              saleId: widget.saleId,
              lines: lines,
              note: _noteController.text,
              idempotencyKey: _returnIdempotencyKey,
            );
        if (mounted) {
          Navigator.of(context).pop(updated);
        }
      } else {
        await ref
            .read(salesControllerProvider)
            .submitReturn(
              saleId: widget.saleId,
              lines: lines,
              note: _noteController.text,
            );
        if (mounted) {
          Navigator.of(context).pop(
            RemoteSaleDto(
              id: widget.saleId,
              cashierId: '',
              deviceId: '',
              totalAmount: Decimal.zero,
              paymentType: 'cash',
              isReturned: false,
              soldAt: DateTime.now().toUtc(),
              syncedAt: DateTime.now().toUtc(),
              items: const [],
            ),
          );
        }
      }
    } on SalesOperationException catch (e) {
      if (mounted) {
        _needsKeyRotation = true;
        setState(() {
          _errorText = e.message;
          _submitting = false;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        _needsKeyRotation = true;
        setState(() {
          _errorText = formatFinancialError(e);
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

  void _fillAllMax() {
    for (final item in _returnableItems) {
      _qtyControllers[item.saleItemId]!.text = DecimalUtils.formatQty(
        item.remaining,
      );
    }
    setState(() => _errorText = null);
  }

  void _clearAll() {
    for (final ctrl in _qtyControllers.values) {
      ctrl.clear();
    }
    setState(() => _errorText = null);
  }

  bool get _hasAnyInput =>
      _qtyControllers.values.any((c) => c.text.trim().isNotEmpty);

  RefundCalculationResult _computeRefund() {
    final requested = <String, Decimal>{};
    for (final item in _returnableItems) {
      final raw = _qtyControllers[item.saleItemId]!.text.trim();
      if (raw.isEmpty) continue;
      final parsed = DecimalUtils.tryParse(raw);
      if (parsed == null || parsed <= Decimal.zero) continue;
      requested[item.saleItemId] = parsed;
    }
    return RefundCalculator.calculate(
      lines: widget.allItems
          .map(
            (i) => RefundSaleLineInput(
              saleItemId: i.saleItemId,
              quantity: i.quantity,
              returnedQuantity: i.returnedQuantity,
              unitPrice: i.unitPrice,
              lineTotal: i.lineTotal,
            ),
          )
          .toList(growable: false),
      saleTotalAmount: widget.saleTotalAmount,
      discountAmount: widget.discountAmount,
      requestedQuantities: requested,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final refund = _computeRefund();
    final refundTotal = refund.requestedRefundAmount;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
      child: SafeArea(
        top: false,
        child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      AppStringsUz.returnAction,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _hasAnyInput ? _clearAll : _fillAllMax,
                    child: Text(_hasAnyInput ? 'Tozalash' : 'Hammasi'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              ..._returnableItems.map((item) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              'Maks: ${DecimalUtils.formatQty(item.remaining, unitType: item.unitType)} • ${DecimalUtils.formatUzs(item.unitPrice)}',
                              style: AppTypography.tabular(
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: AppColors.inkMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ActionChip(
                        label: const Text('Maks'),
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          _qtyControllers[item.saleItemId]!.text =
                              DecimalUtils.formatQty(item.remaining);
                          setState(() => _errorText = null);
                        },
                      ),
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 78,
                        child: TextField(
                          controller: _qtyControllers[item.saleItemId],
                          textAlign: TextAlign.center,
                          keyboardType: TextInputType.numberWithOptions(
                            decimal: QuantityPolicy.allowsFraction(
                              item.unitType,
                            ),
                          ),
                          inputFormatters: [
                            QuantityPolicy.formatterForUnit(item.unitType),
                          ],
                          onChanged: (_) => setState(() => _errorText = null),
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: '0',
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
              TextField(
                controller: _noteController,
                maxLength: 255,
                decoration: const InputDecoration(
                  labelText: AppStringsUz.returnNoteHint,
                  counterText: '',
                ),
              ),
              if (refundTotal > Decimal.zero) ...[
                const SizedBox(height: AppSpacing.md),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.crimsonBg,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: AppColors.crimsonBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Qaytariladigan summa',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppColors.crimsonInk,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            DecimalUtils.formatUzs(refundTotal),
                            style: AppTypography.tabular(
                              const TextStyle(
                                color: AppColors.crimsonInk,
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (refund.effectiveDiscount > Decimal.zero) ...[
                        const SizedBox(height: 4),
                        const Text(
                          'Chegirma proporsional hisobga olindi',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.crimsonInk,
                          ),
                        ),
                      ],
                      if (widget.paymentType == 'debt') ...[
                        const SizedBox(height: 4),
                        const Text(
                          'Nasiya qarzidan kamaytiriladi',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.crimsonInk,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ] else if (widget.paymentType == 'mixed') ...[
                        const SizedBox(height: 4),
                        const Text(
                          "Aralash to'lov — kassa bo'yicha tekshiring",
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.crimsonInk,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (_errorText != null) ...[
                const SizedBox(height: AppSpacing.md),
                AppAlertBanner(message: _errorText!, tone: AppAlertTone.danger),
              ],
              const SizedBox(height: AppSpacing.lg),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.crimson,
                ),
                onPressed: _submitting ? null : _submit,
                child: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(AppStringsUz.returnAction),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
