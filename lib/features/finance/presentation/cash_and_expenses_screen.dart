import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/financial_error_helper.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/business_clock.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../core/widgets/money_field.dart';
import '../../../data/local/app_database.dart';
import '../../../data/remote/finance_api.dart';
import '../../../sync/sync_engine.dart';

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
                children: const [_CashClosureTab(), _ExpensesTab()],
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
  static const _uuid = Uuid();
  final _openingCtrl = TextEditingController(text: '0');
  final _actualCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String _closureIdempotencyKey = 'cls-${const Uuid().v4()}';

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
        _error = e is ApiException ? e.message : AppStringsUz.unknownError;
        _loading = false;
      });
    }
  }

  Future<void> _submitClosure() async {
    final currentPreview = _preview;
    if (_submitting || currentPreview == null || currentPreview.alreadyClosed) {
      return;
    }

    final opening = DecimalUtils.tryParse(_openingCtrl.text) ?? Decimal.zero;
    if (opening < Decimal.zero) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Kassa boshidagi summa manfiy bo\'lishi mumkin emas'),
          backgroundColor: AppColors.crimson,
        ),
      );
      return;
    }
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
      // 1. Ensure all offline sales/receipts/write-offs are synced first (CASH-01).
      final db = ref.read(appDatabaseProvider);
      var unsynced = await db.syncDao.getUnsyncedCount();
      if (unsynced > 0) {
        try {
          await ref.read(syncEngineProvider.notifier).requestSync();
        } catch (_) {}
        unsynced = await db.syncDao.getUnsyncedCount();
      }
      if (!mounted) return;
      if (unsynced > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Sinxronlanmagan $unsynced ta hodisa mavjud. Avval sinxronizatsiyani yakunlang.',
            ),
            backgroundColor: AppColors.crimson,
          ),
        );
        return;
      }

      // 2. Re-fetch fresh preview before committing closure (CASH-01).
      final api = ref.read(financeApiProvider);
      final fresh = await api.getCashClosurePreview(
        targetDate: currentPreview.targetDate,
      );
      if (!mounted) return;
      if (fresh.alreadyClosed) {
        setState(() => _preview = fresh);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ushbu sana uchun kassa allaqachon yopilgan.'),
            backgroundColor: AppColors.amberInk,
          ),
        );
        return;
      }
      if (fresh.expectedCashWithoutOpening !=
          currentPreview.expectedCashWithoutOpening) {
        setState(() => _preview = fresh);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Kassa raqamlari yangilandi — kutilayotgan summani qayta tekshirib tasdiqlang.',
            ),
            backgroundColor: AppColors.amberInk,
          ),
        );
        return;
      }

      // 3. Require explanation note when cash differs from expected (CASH-01).
      final discrepancy =
          actual - (opening + fresh.expectedCashWithoutOpening);
      final noteText = _noteCtrl.text.trim();
      if (discrepancy != Decimal.zero && noteText.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Kamomad yoki ortiqcha summa uchun izoh kiritish majburiy',
            ),
            backgroundColor: AppColors.crimson,
          ),
        );
        return;
      }

      await api.createCashClosure(
        closureDate: fresh.targetDate,
        openingCash: opening,
        actualCash: actual,
        note: noteText.isEmpty ? null : noteText,
        idempotencyKey: _closureIdempotencyKey,
      );
      if (!mounted) return;
      _closureIdempotencyKey = 'cls-${_uuid.v4()}';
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
      final uncertain = isUncertainNetworkOutcome(e);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(formatFinancialError(e)),
          backgroundColor: AppColors.crimson,
        ),
      );
      if (uncertain) {
        await _load();
      }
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
                MoneyField(
                  controller: _openingCtrl,
                  labelText: 'Kassa boshidagi naqd (opening)',
                  suffixText: "so'm",
                ),
                const SizedBox(height: 10),
                MoneyField(
                  controller: _actualCtrl,
                  labelText: 'Sanalgan haqiqiy naqd *',
                  suffixText: "so'm",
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
                  decoration: InputDecoration(
                    labelText: discrepancy != null && discrepancy != Decimal.zero
                        ? 'Farq sababi (majburiy) *'
                        : 'Izoh (ixtiyoriy)',
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _submitting || preview.alreadyClosed
                        ? null
                        : _submitClosure,
                    icon: const Icon(Icons.lock_outline),
                    label: Text(
                      preview.alreadyClosed
                          ? 'Kassa yopilgan'
                          : (_submitting ? 'Yopilmoqda...' : 'Kassani yopish'),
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

enum _ExpensePeriod {
  today('Bugun'),
  days7('7 kun'),
  days30('30 kun'),
  all('Barchasi');

  const _ExpensePeriod(this.label);
  final String label;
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

  _ExpensePeriod _period = _ExpensePeriod.days30;
  String? _selectedCategory;
  int _loadSeq = 0;
  bool _loading = true;
  String? _error;
  ExpensesListDto? _data;
  final Set<String> _deletingIds = <String>{};

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  (DateTime?, DateTime?) _dateRangeForPeriod() {
    final today = BusinessClock.todayTashkent();
    return switch (_period) {
      _ExpensePeriod.today => (today, today),
      _ExpensePeriod.days7 => (
        today.subtract(const Duration(days: 6)),
        today,
      ),
      _ExpensePeriod.days30 => (
        today.subtract(const Duration(days: 29)),
        today,
      ),
      _ExpensePeriod.all => (null, null),
    };
  }

  Future<void> _load() async {
    if (!mounted) return;
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    final (dateFrom, dateTo) = _dateRangeForPeriod();
    try {
      final res = await ref
          .read(financeApiProvider)
          .listExpenses(
            dateFrom: dateFrom,
            dateTo: dateTo,
            category: _selectedCategory,
          );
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

  Future<void> _showAddExpenseDialog() async {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _AddExpenseDialog(categoryLabels: _categoryLabels),
    );
    if (!mounted) return;
    if (created == true) {
      await _load();
    }
  }

  Future<void> _cancelExpense(StoreExpenseDto item) async {
    if (_deletingIds.contains(item.id)) return;
    // [KONTRAKT]: Backend currently exposes DELETE /expenses/{id}; UX enforces
    // a mandatory cancellation reason until a dedicated soft-void endpoint exists (CASH-03).
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _CancelExpenseReasonDialog(
        categoryLabel: _categoryLabels[item.category] ?? item.category,
        amount: item.amount,
      ),
    );
    if (reason == null || reason.trim().isEmpty || !mounted) return;

    setState(() => _deletingIds.add(item.id));
    try {
      await ref.read(financeApiProvider).deleteExpense(item.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Xarajat bekor qilindi ($reason)'),
        ),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Bekor qilishda xatolik: ${formatFinancialError(e)}'),
          backgroundColor: AppColors.crimson,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _deletingIds.remove(item.id));
      }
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
                      Text(
                        'Xarajatlar (${_period.label})',
                        style: const TextStyle(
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
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final p in _ExpensePeriod.values)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    selected: _period == p,
                    label: Text(p.label),
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      setState(() => _period = p);
                      _load();
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: FilterChip(
                  selected: _selectedCategory == null,
                  label: const Text('Barcha turlar'),
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) {
                    setState(() => _selectedCategory = null);
                    _load();
                  },
                ),
              ),
              for (final entry in _categoryLabels.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    selected: _selectedCategory == entry.key,
                    label: Text(entry.value),
                    visualDensity: VisualDensity.compact,
                    onSelected: (sel) {
                      setState(() => _selectedCategory = sel ? entry.key : null);
                      _load();
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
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
                    'Tanlangan davrda xarajatlar topilmadi',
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
                      final e = items[index];
                      return Container(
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
                                    _categoryLabels[e.category] ?? e.category,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (e.note != null && e.note!.isNotEmpty)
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
                                      fontSize: 12,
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
                              tooltip: 'Xarajatni bekor qilish',
                              icon: const Icon(
                                Icons.delete_outline,
                                size: 20,
                                color: AppColors.inkMuted,
                              ),
                              onPressed: _deletingIds.contains(e.id)
                                  ? null
                                  : () => _cancelExpense(e),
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

class _CancelExpenseReasonDialog extends StatefulWidget {
  const _CancelExpenseReasonDialog({
    required this.categoryLabel,
    required this.amount,
  });

  final String categoryLabel;
  final Decimal amount;

  @override
  State<_CancelExpenseReasonDialog> createState() =>
      _CancelExpenseReasonDialogState();
}

class _CancelExpenseReasonDialogState
    extends State<_CancelExpenseReasonDialog> {
  final _reasonCtrl = TextEditingController();
  static const _quickReasons = [
    "Noto'g'ri summa",
    'Dublikat yozuv',
    'Bekor qilindi',
  ];

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid = _reasonCtrl.text.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('Xarajatni bekor qilish'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.categoryLabel} (${DecimalUtils.formatUzs(widget.amount)}) hisobotlardan olib tashlanadi.',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _quickReasons
                  .map(
                    (r) => ActionChip(
                      label: Text(r),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        _reasonCtrl.text = r;
                        setState(() {});
                      },
                    ),
                  )
                  .toList(growable: false),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _reasonCtrl,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Bekor qilish sababi *',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(AppStringsUz.cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.crimson),
          onPressed: valid
              ? () => Navigator.of(context).pop(_reasonCtrl.text.trim())
              : null,
          child: const Text('Bekor qilish'),
        ),
      ],
    );
  }
}

class _AddExpenseDialog extends ConsumerStatefulWidget {
  const _AddExpenseDialog({required this.categoryLabels});

  final Map<String, String> categoryLabels;

  @override
  ConsumerState<_AddExpenseDialog> createState() => _AddExpenseDialogState();
}

class _AddExpenseDialogState extends ConsumerState<_AddExpenseDialog> {
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _idempotencyKey = 'exp-${const Uuid().v4()}';
  String _category = 'supplies';
  String _paymentType = 'cash';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final amount = DecimalUtils.tryParse(_amountCtrl.text);
    if (amount == null || amount <= Decimal.zero) {
      setState(() => _error = 'To\'g\'ri summa kiriting');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(financeApiProvider)
          .createExpense(
            category: _category,
            amount: amount,
            paymentType: _paymentType,
            note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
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
        title: const Text('Yangi xarajat qo\'shish'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _category,
                decoration: const InputDecoration(labelText: 'Kategoriya'),
                items: widget.categoryLabels.entries
                    .map(
                      (e) => DropdownMenuItem(
                        value: e.key,
                        child: Text(e.value),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _category = v);
                },
              ),
              const SizedBox(height: 10),
              MoneyField(
                controller: _amountCtrl,
                labelText: 'Summa *',
                suffixText: "so'm",
              ),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'cash', label: Text('Naqd')),
                  ButtonSegment(value: 'card', label: Text('Karta')),
                ],
                selected: {_paymentType},
                onSelectionChanged: (s) {
                  setState(() => _paymentType = s.first);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Izoh (ixtiyoriy)',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: const TextStyle(color: AppColors.crimson),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(false),
            child: const Text('Bekor qilish'),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saqlanmoqda...' : 'Qo\'shish'),
          ),
        ],
      ),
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
