import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_input_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/remote/finance_api.dart';

class CashAndExpensesScreen extends ConsumerStatefulWidget {
  const CashAndExpensesScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<CashAndExpensesScreen> createState() =>
      _CashAndExpensesScreenState();
}

class _CashAndExpensesScreenState extends ConsumerState<CashAndExpensesScreen>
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
              title: 'Kassa va Xarajatlar',
              onBack: () => context.go('/owner/dashboard'),
            ),
            Material(
              color: AppColors.surface,
              child: TabBar(
                controller: _tabController,
                tabs: const [
                  Tab(text: 'Kassa yopish'),
                  Tab(text: 'Xarajatlar'),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: const [
                  _CashClosureTab(),
                  _ExpensesTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CashClosureTab extends ConsumerStatefulWidget {
  const _CashClosureTab();

  @override
  ConsumerState<_CashClosureTab> createState() => _CashClosureTabState();
}

class _CashClosureTabState extends ConsumerState<_CashClosureTab> {
  final _openingCtrl = TextEditingController(text: '0');
  final _actualCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  bool _loading = true;
  bool _submitting = false;
  String? _error;
  CashClosurePreviewDto? _preview;
  List<CashClosureDto> _history = const [];

  @override
  void initState() {
    super.initState();
    _openingCtrl.addListener(_onFieldChanged);
    _actualCtrl.addListener(_onFieldChanged);
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _openingCtrl.dispose();
    _actualCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(financeApiProvider);
      final results = await Future.wait([
        api.getCashClosurePreview(),
        api.listCashClosures(),
      ]);
      if (!mounted) return;
      final preview = results[0] as CashClosurePreviewDto;
      final history = results[1] as List<CashClosureDto>;
      if (_openingCtrl.text.trim() == '0' &&
          preview.suggestedOpeningCash > Decimal.zero) {
        _openingCtrl.text = DecimalUtils.toInputMoneyString(
          preview.suggestedOpeningCash,
        );
      }
      setState(() {
        _preview = preview;
        _history = history;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _submitClosure() async {
    final opening = DecimalUtils.tryParse(_openingCtrl.text) ?? Decimal.zero;
    final actual = DecimalUtils.tryParse(_actualCtrl.text);
    if (actual == null || actual < Decimal.zero) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Haqiqiy naqd summani kiriting'),
          backgroundColor: AppColors.crimson,
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      await ref.read(financeApiProvider).createCashClosure(
            openingCash: opening,
            actualCash: actual,
            note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
          );
      if (!mounted) return;
      _actualCtrl.clear();
      _noteCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Kassa muvaffaqiyatli yopildi'),
          backgroundColor: AppColors.emerald,
        ),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Xatolik: $e'),
          backgroundColor: AppColors.crimson,
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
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
      );
    }

    final preview = _preview!;
    final opening = DecimalUtils.tryParse(_openingCtrl.text) ?? Decimal.zero;
    final expectedTotal = opening + preview.expectedCashWithoutOpening;
    final actual = DecimalUtils.tryParse(_actualCtrl.text);
    final discrepancy = actual == null ? null : actual - expectedTotal;
    final targetDateStr =
        '${preview.targetDate.year.toString().padLeft(4, '0')}-${preview.targetDate.month.toString().padLeft(2, '0')}-${preview.targetDate.day.toString().padLeft(2, '0')}';

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (preview.alreadyClosed)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.amberBg,
                borderRadius: BorderRadius.circular(AppRadius.sm),
                border: Border.all(color: AppColors.amberBorder),
              ),
              child: const Text(
                'Bugungi sana uchun kassa allaqachon yopilgan.',
                style: TextStyle(
                  color: AppColors.amberInk,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bugungi kassa hisoboti ($targetDateStr)',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.inkPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                _MetricRow(
                  label: 'Naqd savdo',
                  value: DecimalUtils.formatUzs(preview.cashSales),
                ),
                _MetricRow(
                  label: 'Karta savdo',
                  value: DecimalUtils.formatUzs(preview.cardSales),
                ),
                _MetricRow(
                  label: 'Nasiyaga berilgan',
                  value: DecimalUtils.formatUzs(preview.debtSales),
                ),
                _MetricRow(
                  label: 'Nasiyadan naqd tushum',
                  value: DecimalUtils.formatUzs(preview.debtCashCollected),
                  valueColor: AppColors.emerald,
                ),
                _MetricRow(
                  label: 'Naqd xarajatlar',
                  value: '-${DecimalUtils.formatUzs(preview.cashExpenses)}',
                  valueColor: AppColors.crimson,
                ),
                const Divider(height: 20),
                _MetricRow(
                  label: 'Kutilayotgan naqd (boshlang\'ich + aylanma)',
                  value: DecimalUtils.formatUzs(expectedTotal),
                  bold: true,
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _openingCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [DecimalTextInputFormatter(decimalRange: 2)],
                  decoration: const InputDecoration(
                    labelText: 'Kassa boshidagi naqd (opening)',
                    suffixText: "so'm",
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _actualCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [DecimalTextInputFormatter(decimalRange: 2)],
                  decoration: const InputDecoration(
                    labelText: 'Sanalgan haqiqiy naqd *',
                    suffixText: "so'm",
                  ),
                ),
                if (discrepancy != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: discrepancy == Decimal.zero
                          ? AppColors.emeraldBg
                          : discrepancy < Decimal.zero
                              ? AppColors.crimsonBg
                              : AppColors.amberBg,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Text(
                      discrepancy == Decimal.zero
                          ? 'Kassa to\'g\'ri chiqdi (farq: 0 so\'m)'
                          : discrepancy < Decimal.zero
                              ? 'Kamomad: ${DecimalUtils.formatUzs(discrepancy)}'
                              : 'Ortiqcha: +${DecimalUtils.formatUzs(discrepancy)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: discrepancy == Decimal.zero
                            ? AppColors.emeraldInk
                            : discrepancy < Decimal.zero
                                ? AppColors.crimsonInk
                                : AppColors.amberInk,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Izoh (ixtiyoriy)',
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _submitting ? null : _submitClosure,
                    icon: const Icon(Icons.lock_outline),
                    label: Text(
                      _submitting ? 'Yopilmoqda...' : 'Kassani yopish',
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'Oxirgi kassa yopishlar',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppColors.inkPrimary,
            ),
          ),
          const SizedBox(height: 8),
          if (_history.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'Hali kassa yopilmagan',
                  style: TextStyle(color: AppColors.inkMuted),
                ),
              ),
            )
          else
            ..._history.map((c) {
              final disc = c.difference;
              final dateStr =
                  '${c.closureDate.year.toString().padLeft(4, '0')}-${c.closureDate.month.toString().padLeft(2, '0')}-${c.closureDate.day.toString().padLeft(2, '0')}';
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            dateStr,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            'Kutilgan: ${DecimalUtils.formatUzs(c.expectedCash)} | Haqiqiy: ${DecimalUtils.formatUzs(c.actualCash)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      disc == Decimal.zero
                          ? '0'
                          : (disc > Decimal.zero
                              ? '+${DecimalUtils.formatUzs(disc)}'
                              : DecimalUtils.formatUzs(disc)),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: disc == Decimal.zero
                            ? AppColors.emerald
                            : disc < Decimal.zero
                                ? AppColors.crimson
                                : AppColors.amberInk,
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _ExpensesTab extends ConsumerStatefulWidget {
  const _ExpensesTab();

  @override
  ConsumerState<_ExpensesTab> createState() => _ExpensesTabState();
}

class _ExpensesTabState extends ConsumerState<_ExpensesTab> {
  static const Map<String, String> _categoryLabels = {
    'rent': 'Ijara',
    'utilities': 'Kommunal (svet/gaz/suv)',
    'salary': 'Oylik maosh',
    'transport': 'Yo\'l / Dostavka',
    'supplies': 'Paket / Xo\'jalik',
    'other': 'Boshqa',
  };

  bool _loading = true;
  String? _error;
  ExpensesListDto? _data;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref.read(financeApiProvider).listExpenses();
      if (!mounted) return;
      setState(() {
        _data = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _showAddExpenseDialog() async {
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String category = 'supplies';
    String paymentType = 'cash';

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        bool saving = false;
        String? localErr;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Yangi xarajat qo\'shish'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: category,
                      decoration: const InputDecoration(
                        labelText: 'Kategoriya',
                      ),
                      items: _categoryLabels.entries
                          .map(
                            (e) => DropdownMenuItem(
                              value: e.key,
                              child: Text(e.value),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setDialogState(() => category = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: amountCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [DecimalTextInputFormatter(decimalRange: 2)],
                      decoration: const InputDecoration(
                        labelText: 'Summa *',
                        suffixText: "so'm",
                      ),
                    ),
                    const SizedBox(height: 10),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'cash', label: Text('Naqd')),
                        ButtonSegment(value: 'card', label: Text('Karta')),
                      ],
                      selected: {paymentType},
                      onSelectionChanged: (s) {
                        setDialogState(() => paymentType = s.first);
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Izoh (ixtiyoriy)',
                      ),
                    ),
                    if (localErr != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        localErr!,
                        style: const TextStyle(color: AppColors.crimson),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.of(ctx).pop(false),
                  child: const Text('Bekor qilish'),
                ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          final amount = DecimalUtils.tryParse(amountCtrl.text);
                          if (amount == null || amount <= Decimal.zero) {
                            setDialogState(
                              () => localErr = 'To\'g\'ri summa kiriting',
                            );
                            return;
                          }
                          setDialogState(() {
                            saving = true;
                            localErr = null;
                          });
                          try {
                            await ref.read(financeApiProvider).createExpense(
                                  category: category,
                                  amount: amount,
                                  paymentType: paymentType,
                                  note: noteCtrl.text.trim().isEmpty
                                      ? null
                                      : noteCtrl.text.trim(),
                                );
                            if (ctx.mounted) Navigator.of(ctx).pop(true);
                          } catch (e) {
                            setDialogState(() {
                              saving = false;
                              localErr = e.toString();
                            });
                          }
                        },
                  child: Text(saving ? 'Saqlanmoqda...' : 'Qo\'shish'),
                ),
              ],
            );
          },
        );
      },
    );

    amountCtrl.dispose();
    noteCtrl.dispose();

    if (created == true) {
      await _load();
    }
  }

  Future<void> _deleteExpense(StoreExpenseDto item) async {
    try {
      await ref.read(financeApiProvider).deleteExpense(item.id);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('O\'chirishda xatolik: $e'),
          backgroundColor: AppColors.crimson,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _data?.items ?? const <StoreExpenseDto>[];
    final total = _data?.totalAmount ?? Decimal.zero;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Container(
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
                      const Text(
                        'Jami xarajatlar',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.inkMuted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        DecimalUtils.formatUzs(total),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppColors.crimson,
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: _showAddExpenseDialog,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Xarajat'),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Text('Xatolik: $_error'))
                  : items.isEmpty
                      ? const Center(
                          child: Text(
                            'Hali xarajatlar kiritilmagan',
                            style: TextStyle(color: AppColors.inkMuted),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                            itemCount: items.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final e = items[index];
                              return Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: AppColors.surface,
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.sm,
                                  ),
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _categoryLabels[e.category] ??
                                                e.category,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          if (e.note != null &&
                                              e.note!.isNotEmpty)
                                            Text(
                                              e.note!,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: AppColors.inkSecondary,
                                              ),
                                            ),
                                          Text(
                                            '${e.incurredAt.toLocal().year.toString().padLeft(4, '0')}-${e.incurredAt.toLocal().month.toString().padLeft(2, '0')}-${e.incurredAt.toLocal().day.toString().padLeft(2, '0')} • ${e.paymentType == 'card' ? 'Karta' : 'Naqd'}',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: AppColors.inkMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      DecimalUtils.formatUzs(e.amount),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.crimson,
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 20,
                                        color: AppColors.inkMuted,
                                      ),
                                      onPressed: () => _deleteExpense(e),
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

class _MetricRow extends StatelessWidget {
  const _MetricRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.bold = false,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: bold ? 14 : 13,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                color: bold ? AppColors.inkPrimary : AppColors.inkSecondary,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: bold ? 15 : 13,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w700,
              color: valueColor ?? AppColors.inkPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
