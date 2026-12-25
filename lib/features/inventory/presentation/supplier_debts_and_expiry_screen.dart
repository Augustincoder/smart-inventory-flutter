import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/financial_error_helper.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/money_input_formatter.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../core/widgets/money_field.dart';
import '../../../data/remote/finance_api.dart';

class SupplierDebtsAndExpiryScreen extends ConsumerStatefulWidget {
  const SupplierDebtsAndExpiryScreen({
    super.key,
    this.initialTab = 0,
    this.backRoute = '/owner/dashboard',
  });

  final int initialTab;
  final String backRoute;

  @override
  ConsumerState<SupplierDebtsAndExpiryScreen> createState() =>
      _SupplierDebtsAndExpiryScreenState();
}

class _SupplierDebtsAndExpiryScreenState
    extends ConsumerState<SupplierDebtsAndExpiryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          context.go(widget.backRoute);
        }
      },
      child: Material(
        color: AppColors.canvas,
        child: Column(
          children: [
            AppSubPageHeader(
              title: 'Muddat va qarz',
              onBack: () => context.go(widget.backRoute),
            ),
            Material(
              color: AppColors.surface,
              child: TabBar(
                controller: _tabController,
                tabs: const [
                  Tab(text: 'Yaroqlilik muddati'),
                  Tab(text: 'Yetkazib beruvchilar'),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: const [_ExpiringBatchesTab(), _SupplierDebtsTab()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExpiringBatchesTab extends ConsumerStatefulWidget {
  const _ExpiringBatchesTab();

  @override
  ConsumerState<_ExpiringBatchesTab> createState() =>
      _ExpiringBatchesTabState();
}

class _ExpiringBatchesTabState extends ConsumerState<_ExpiringBatchesTab> {
  int _days = 14;
  int _loadSeq = 0;
  bool _loading = true;
  String? _error;
  List<ExpiringBatchDto> _items = const [];

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    if (!mounted) return;
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await ref
          .read(financeApiProvider)
          .getExpiringBatches(days: _days);
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _error = e is ApiException ? e.message : AppStringsUz.unknownError;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final expiredCount = _items.where((e) => e.daysLeft <= 0).length;
    final soonCount = _items.length - expiredCount;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Row(
            children: [
              const Text(
                'Muddat:',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkSecondary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [7, 14, 30].map((d) {
                    return ChoiceChip(
                      selected: _days == d,
                      showCheckmark: false,
                      label: Text('$d kun'),
                      onSelected: (_) {
                        setState(() => _days = d);
                        _load();
                      },
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
        if (!_loading && _error == null && _items.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (expiredCount > 0)
                  StatusPill(
                    label: '$expiredCount ta muddati o\'tgan',
                    tone: StatusTone.danger,
                  ),
                if (soonCount > 0)
                  StatusPill(
                    label: '$soonCount ta muddati yaqin',
                    tone: StatusTone.warning,
                  ),
              ],
            ),
          ),
        Expanded(
          child: _loading
              ? ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                  itemCount: 4,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, _) =>
                      const AppSkeletonBox(height: 112, radius: AppRadius.lg),
                )
              : _error != null
              ? Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Center(
                    child: AppErrorState(message: _error!, onRetry: _load),
                  ),
                )
              : _items.isEmpty
              ? AppEmptyState(
                  icon: Icons.verified_outlined,
                  title: 'Muddati yaqinlashgan tovarlar yo\'q',
                  subtitle:
                      'Tanlangan $_days kun ichida muddati tugaydigan partiyalar topilmadi',
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                    itemCount: _items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final item = _items[index];
                      final expired = item.daysLeft <= 0;
                      final expiryStr =
                          '${item.expiryDate.year.toString().padLeft(4, '0')}-${item.expiryDate.month.toString().padLeft(2, '0')}-${item.expiryDate.day.toString().padLeft(2, '0')}';
                      final hasPositiveStock = item.currentStock > Decimal.zero;
                      final writeOffQty =
                          item.currentStock < item.batchQty
                              ? item.currentStock
                              : item.batchQty;
                      final reason =
                          expired
                              ? "Muddati o'tgan tovar ($expiryStr)"
                              : 'Muddati yaqin tovar ($expiryStr)';
                      final pillTone = expired
                          ? StatusTone.danger
                          : (item.daysLeft <= 3
                                ? StatusTone.warning
                                : StatusTone.success);

                      return AppSurfaceCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    item.productName,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                StatusPill(
                                  label: expired
                                      ? 'Muddati o\'tgan'
                                      : '${item.daysLeft} kun qoldi',
                                  tone: pillTone,
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Muddat: $expiryStr • Qoldiq: ${DecimalUtils.formatQty(item.currentStock, unitType: item.unitType)} • Partiya: ${DecimalUtils.formatQty(item.batchQty, unitType: item.unitType)}',
                              style: AppTypography.tabular(
                                const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.inkSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                    ),
                                    onPressed: () => context.go(
                                      '/owner/products/${item.productId}/edit',
                                    ),
                                    icon: const Icon(
                                      Icons.sell_outlined,
                                      size: 16,
                                    ),
                                    label: const Text(
                                      'Narx tushirish',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                                if (hasPositiveStock) ...[
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                        ),
                                      ),
                                      onPressed: () => context.go(
                                        '/sales/write-off'
                                        '?productId=${Uri.encodeComponent(item.productId)}'
                                        '&qty=${Uri.encodeComponent(DecimalUtils.toApiQtyString(writeOffQty))}'
                                        '&reason=${Uri.encodeComponent(reason)}',
                                      ),
                                      icon: const Icon(
                                        Icons.remove_shopping_cart_outlined,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        'Chiqarish',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

class _SupplierDebtsTab extends ConsumerStatefulWidget {
  const _SupplierDebtsTab();

  @override
  ConsumerState<_SupplierDebtsTab> createState() => _SupplierDebtsTabState();
}

class _SupplierDebtsTabState extends ConsumerState<_SupplierDebtsTab> {
  bool _loading = true;
  String? _error;
  SupplierDebtsDto? _data;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    if (!mounted) return;
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref.read(financeApiProvider).getSupplierDebts();
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _data = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _error = e is ApiException ? e.message : AppStringsUz.unknownError;
        _loading = false;
      });
    }
  }

  Future<void> _showPayDialog(SupplierDebtReceiptDto receipt) async {
    final paid = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PaySupplierDebtDialog(receipt: receipt),
    );
    if (!mounted) return;
    if (paid == true) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _data?.items ?? const <SupplierDebtReceiptDto>[];
    final totalDebt = _data?.totalSupplierDebt ?? Decimal.zero;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.brandSlate,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Yetkazib beruvchilarga jami qarz',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ),
                    if (!_loading && items.isNotEmpty)
                      Text(
                        '${items.length} ta ochiq qarz',
                        style: AppTypography.tabular(
                          const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  DecimalUtils.formatUzs(totalDebt),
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
        ),
        Expanded(
          child: _loading
              ? ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: 4,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, _) =>
                      const AppSkeletonBox(height: 88, radius: AppRadius.lg),
                )
              : _error != null
              ? Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Center(
                    child: AppErrorState(message: _error!, onRetry: _load),
                  ),
                )
              : items.isEmpty
              ? const AppEmptyState(
                  icon: Icons.payments_outlined,
                  title: 'Yetkazib beruvchilarga qarz yo\'q',
                  subtitle: 'Barcha kirimlar to\'liq to\'langan',
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final r = items[index];
                      return AppSurfaceCard(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    r.supplierNote?.isNotEmpty == true
                                        ? r.supplierNote!
                                        : 'Nomsiz kirim',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                StatusPill(
                                  label: DecimalUtils.formatUzs(
                                    r.remainingDebt,
                                  ),
                                  tone: StatusTone.warning,
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Jami: ${DecimalUtils.formatUzs(r.totalCost)} • To\'langan: ${DecimalUtils.formatUzs(r.paidAmount)}',
                                    style: AppTypography.tabular(
                                      const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.inkSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(48, 48),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                    ),
                                  ),
                                  onPressed: () => _showPayDialog(r),
                                  child: const Text('To\'lov'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

class _PaySupplierDebtDialog extends ConsumerStatefulWidget {
  const _PaySupplierDebtDialog({required this.receipt});

  final SupplierDebtReceiptDto receipt;

  @override
  ConsumerState<_PaySupplierDebtDialog> createState() =>
      _PaySupplierDebtDialogState();
}

class _PaySupplierDebtDialogState
    extends ConsumerState<_PaySupplierDebtDialog> {
  late final TextEditingController _ctrl;
  final _idempotencyKey = 'sup-pay-${const Uuid().v4()}';
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: MoneyInputFormatter.format(
        DecimalUtils.toInputMoneyString(widget.receipt.remainingDebt),
      ),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final amount = DecimalUtils.tryParse(_ctrl.text);
    if (amount == null || amount <= Decimal.zero) {
      setState(() => _error = 'To\'g\'ri summa kiriting');
      return;
    }
    if (amount > widget.receipt.remainingDebt) {
      setState(
        () => _error =
            'To\'lov qolgan qarzdan (${DecimalUtils.formatUzs(widget.receipt.remainingDebt)}) oshmasligi kerak',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(financeApiProvider)
          .paySupplierReceipt(
            receiptId: widget.receipt.receiptId,
            amount: amount,
            idempotencyKey: _idempotencyKey,
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = formatFinancialError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(
          widget.receipt.supplierNote?.isNotEmpty == true
              ? widget.receipt.supplierNote!
              : 'Yetkazib beruvchi to\'lovi',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Qolgan qarz: ${DecimalUtils.formatUzs(widget.receipt.remainingDebt)}',
              style: AppTypography.tabular(
                const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 10),
            MoneyField(
              controller: _ctrl,
              labelText: 'To\'lov summasi',
              suffixText: "so'm",
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  label: const Text('50%'),
                  onPressed: _saving
                      ? null
                      : () {
                          final half = DecimalUtils.divideAndRound(
                            widget.receipt.remainingDebt,
                            Decimal.fromInt(2),
                            2,
                          );
                          _ctrl.text = MoneyInputFormatter.format(
                            DecimalUtils.toInputMoneyString(half),
                          );
                          setState(() => _error = null);
                        },
                ),
                ActionChip(
                  label: const Text("To'liq"),
                  onPressed: _saving
                      ? null
                      : () {
                          _ctrl.text = MoneyInputFormatter.format(
                            DecimalUtils.toInputMoneyString(
                              widget.receipt.remainingDebt,
                            ),
                          );
                          setState(() => _error = null);
                        },
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              AppAlertBanner(message: _error!, tone: AppAlertTone.danger),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(false),
            child: const Text('Bekor qilish'),
          ),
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
                : const Text('To\'lash'),
          ),
        ],
      ),
    );
  }
}
