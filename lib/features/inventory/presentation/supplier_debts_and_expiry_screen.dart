import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/money_input_formatter.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../core/widgets/money_field.dart';
import '../../../data/remote/finance_api.dart';

class SupplierDebtsAndExpiryScreen extends ConsumerStatefulWidget {
  const SupplierDebtsAndExpiryScreen({super.key, this.initialTab = 0});

  final int initialTab;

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
          context.go('/owner/dashboard');
        }
      },
      child: Material(
        color: AppColors.canvas,
        child: Column(
          children: [
            AppSubPageHeader(
              title: 'Srok va Postavshik qarzlari',
              onBack: () => context.go('/owner/dashboard'),
            ),
            Material(
              color: AppColors.surface,
              child: TabBar(
                controller: _tabController,
                tabs: const [
                  Tab(text: 'Muddati yaqin (Srok)'),
                  Tab(text: 'Postavshik qarzlari'),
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
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Row(
            children: [
              const Text(
                'Oyna:',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkSecondary,
                ),
              ),
              const SizedBox(width: 8),
              Wrap(
                spacing: 8,
                children: [7, 14, 30].map((d) {
                  return ChoiceChip(
                    selected: _days == d,
                    label: Text('$d kun'),
                    onSelected: (_) {
                      setState(() => _days = d);
                      _load();
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Xatolik: $_error'),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _load,
                          child: const Text('Qayta urinish'),
                        ),
                      ],
                    ),
                  ),
                )
              : _items.isEmpty
              ? const Center(
                  child: Text(
                    'Muddati yaqinlashgan tovarlar yo\'q',
                    style: TextStyle(color: AppColors.inkMuted),
                  ),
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
                      final badgeColor = expired
                          ? AppColors.crimson
                          : item.daysLeft <= 3
                          ? AppColors.amberInk
                          : AppColors.emeraldInk;
                      final badgeBg = expired
                          ? AppColors.crimsonBg
                          : item.daysLeft <= 3
                          ? AppColors.amberBg
                          : AppColors.emeraldBg;

                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item.productName,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: badgeBg,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.sm,
                                    ),
                                  ),
                                  child: Text(
                                    expired
                                        ? 'Muddati o\'tgan'
                                        : '${item.daysLeft} kun qoldi',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: badgeColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Srok: $expiryStr • Qoldiq: ${DecimalUtils.formatQty(item.currentStock, unitType: item.unitType)} • Partiya: ${DecimalUtils.formatQty(item.batchQty, unitType: item.unitType)}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.inkSecondary,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => context.go(
                                      '/owner/products/${item.productId}/edit',
                                    ),
                                    icon: const Icon(
                                      Icons.sell_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Narx tushirish'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () =>
                                        context.go('/sales/write-off'),
                                    icon: const Icon(
                                      Icons.remove_shopping_cart_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Spisaniya'),
                                  ),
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

class _SupplierDebtsTab extends ConsumerStatefulWidget {
  const _SupplierDebtsTab();

  @override
  ConsumerState<_SupplierDebtsTab> createState() => _SupplierDebtsTabState();
}

class _SupplierDebtsTabState extends ConsumerState<_SupplierDebtsTab> {
  bool _loading = true;
  String? _error;
  SupplierDebtsDto? _data;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref.read(financeApiProvider).getSupplierDebts();
      if (!mounted) return;
      setState(() {
        _data = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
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
                const Text(
                  'Postavshiklarga jami qarz',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(height: 2),
                Text(
                  DecimalUtils.formatUzs(totalDebt),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: AppErrorState(message: _error!, onRetry: _load),
                )
              : items.isEmpty
              ? const Center(
                  child: Text(
                    'Postavshiklarga qarz yo\'q',
                    style: TextStyle(color: AppColors.inkMuted),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final r = items[index];
                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    r.supplierNote?.isNotEmpty == true
                                        ? r.supplierNote!
                                        : 'Nomsiz kirim',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                    ),
                                  ),
                                  Text(
                                    'Jami: ${DecimalUtils.formatUzs(r.totalCost)} • To\'langan: ${DecimalUtils.formatUzs(r.paidAmount)}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.inkSecondary,
                                    ),
                                  ),
                                  Text(
                                    'Qoldiq: ${DecimalUtils.formatUzs(r.remainingDebt)}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.amberInk,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            FilledButton(
                              onPressed: () => _showPayDialog(r),
                              child: const Text('To\'lov'),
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
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is ApiException ? e.message : AppStringsUz.unknownError;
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
              : 'Postavshik to\'lovi',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Qolgan qarz: ${DecimalUtils.formatUzs(widget.receipt.remainingDebt)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            MoneyField(
              controller: _ctrl,
              labelText: 'To\'lov summasi',
              suffixText: "so'm",
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: AppColors.crimson)),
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
            child: Text(_saving ? 'Saqlanmoqda...' : 'To\'lash'),
          ),
        ],
      ),
    );
  }
}
