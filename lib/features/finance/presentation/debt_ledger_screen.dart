import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/decimal_input_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/remote/finance_api.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';

class DebtLedgerScreen extends ConsumerStatefulWidget {
  const DebtLedgerScreen({super.key});

  @override
  ConsumerState<DebtLedgerScreen> createState() => _DebtLedgerScreenState();
}

class _DebtLedgerScreenState extends ConsumerState<DebtLedgerScreen> {
  final _searchController = TextEditingController();
  bool _onlyWithBalance = true;
  bool _loading = true;
  String? _error;
  DebtCustomersListDto? _data;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref.read(financeApiProvider).listDebtCustomers(
            search: _searchController.text.trim().isEmpty
                ? null
                : _searchController.text.trim(),
            onlyWithBalance: _onlyWithBalance,
          );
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

  Future<void> _showCreateCustomerDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final openingCtrl = TextEditingController();

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        bool saving = false;
        String? localErr;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Yangi nasiya mijoz'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'Mijoz ismi *',
                        hintText: 'Masalan: Alisher aka',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Telefon (ixtiyoriy)',
                        hintText: '+998 90 123 45 67',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: openingCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [DecimalTextInputFormatter(decimalRange: 2)],
                      decoration: const InputDecoration(
                        labelText: 'Eski qarz qoldig\'i (ixtiyoriy)',
                        suffixText: "so'm",
                      ),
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
                          final name = nameCtrl.text.trim();
                          if (name.isEmpty) {
                            setDialogState(
                              () => localErr = 'Mijoz ismini kiriting',
                            );
                            return;
                          }
                          final opening =
                              DecimalUtils.tryParse(openingCtrl.text);
                          setDialogState(() {
                            saving = true;
                            localErr = null;
                          });
                          try {
                            await ref
                                .read(financeApiProvider)
                                .createDebtCustomer(
                                  fullName: name,
                                  phone: phoneCtrl.text.trim().isEmpty
                                      ? null
                                      : phoneCtrl.text.trim(),
                                  note: noteCtrl.text.trim().isEmpty
                                      ? null
                                      : noteCtrl.text.trim(),
                                  openingBalance: opening,
                                );
                            if (ctx.mounted) Navigator.of(ctx).pop(true);
                          } catch (e) {
                            setDialogState(() {
                              saving = false;
                              localErr = e.toString();
                            });
                          }
                        },
                  child: Text(saving ? 'Saqlanmoqda...' : 'Saqlash'),
                ),
              ],
            );
          },
        );
      },
    );

    nameCtrl.dispose();
    phoneCtrl.dispose();
    noteCtrl.dispose();
    openingCtrl.dispose();

    if (created == true) {
      await _load();
    }
  }

  Future<void> _openCustomerDetail(DebtCustomerDto customer) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _DebtCustomerDetailSheet(customer: customer),
    );
    if (changed == true) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final customers = _data?.customers ?? const <DebtCustomerDto>[];
    final totalReceivable = _data?.totalReceivable ?? Decimal.zero;
    final isOwner =
        ref.watch(authControllerProvider).user?.role == UserRole.owner;

    final body = Material(
      color: AppColors.canvas,
      child: Column(
      children: [
        if (isOwner)
          AppSubPageHeader(
            title: 'Nasiya daftari',
            onBack: () => context.go('/owner/dashboard'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Yangilash',
                  onPressed: _load,
                ),
                FilledButton.icon(
                  onPressed: _showCreateCustomerDialog,
                  icon: const Icon(Icons.person_add_alt_1, size: 18),
                  label: const Text('Yangi mijoz'),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.brandSlate,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Jami nasiya qoldig\'i',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        DecimalUtils.formatUzs(totalReceivable),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isOwner) ...[
                  IconButton(
                    icon: const Icon(Icons.refresh, color: Colors.white70),
                    tooltip: 'Yangilash',
                    onPressed: _load,
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.emerald,
                    ),
                    onPressed: _showCreateCustomerDialog,
                    icon: const Icon(Icons.person_add_alt_1, size: 17),
                    label: const Text('Mijoz'),
                  ),
                  const SizedBox(width: 8),
                ],
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Column(
                    children: [
                          Text(
                            '${customers.length}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Text(
                            'Mijoz',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      onSubmitted: (_) => _load(),
                      decoration: InputDecoration(
                        hintText: 'Ism yoki telefon bo\'yicha qidirish',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        isDense: true,
                        filled: true,
                        fillColor: AppColors.surface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () {
                                  _searchController.clear();
                                  _load();
                                },
                              )
                            : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    selected: _onlyWithBalance,
                    label: const Text('Faqat qarzdorlar'),
                    onSelected: (v) {
                      setState(() => _onlyWithBalance = v);
                      _load();
                    },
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
                                Text(
                                  'Xatolik: $_error',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: AppColors.crimson,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                FilledButton(
                                  onPressed: _load,
                                  child: const Text('Qayta urinish'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : customers.isEmpty
                          ? const Center(
                              child: Text(
                                'Nasiya mijozlari topilmadi',
                                style: TextStyle(color: AppColors.inkMuted),
                              ),
                            )
                          : RefreshIndicator(
                              onRefresh: _load,
                              child: ListView.separated(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  8,
                                  16,
                                  24,
                                ),
                                itemCount: customers.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (context, index) {
                                  final c = customers[index];
                                  final hasDebt = c.currentBalance > Decimal.zero;
                                  return Material(
                                    color: AppColors.surface,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.md,
                                    ),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.md,
                                      ),
                                      onTap: () => _openCustomerDetail(c),
                                      child: Container(
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            AppRadius.md,
                                          ),
                                          border: Border.all(
                                            color: AppColors.border,
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            CircleAvatar(
                                              backgroundColor: hasDebt
                                                  ? AppColors.amberBg
                                                  : AppColors.emeraldBg,
                                              child: Text(
                                                c.fullName.isNotEmpty
                                                    ? c.fullName[0]
                                                        .toUpperCase()
                                                    : '?',
                                                style: TextStyle(
                                                  color: hasDebt
                                                      ? AppColors.amberInk
                                                      : AppColors.emeraldInk,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    c.fullName,
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      fontSize: 15,
                                                      color:
                                                          AppColors.inkPrimary,
                                                    ),
                                                  ),
                                                  if (c.phone != null &&
                                                      c.phone!.isNotEmpty)
                                                    Text(
                                                      c.phone!,
                                                      style: const TextStyle(
                                                        fontSize: 12,
                                                        color:
                                                            AppColors.inkMuted,
                                                      ),
                                                    ),
                                                  if (c.note != null &&
                                                      c.note!.isNotEmpty)
                                                    Text(
                                                      c.note!,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 12,
                                                        color: AppColors
                                                            .inkSecondary,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                            Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.end,
                                              children: [
                                                Text(
                                                  DecimalUtils.formatUzs(
                                                    c.currentBalance,
                                                  ),
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 15,
                                                    color: hasDebt
                                                        ? AppColors.amberInk
                                                        : AppColors.emerald,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                const Text(
                                                  'Batafsil >',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: AppColors.inkMuted,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
            ),
          ],
        ),
    );

    if (!isOwner) {
      return body;
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          context.go('/owner/dashboard');
        }
      },
      child: body,
    );
  }
}

class _DebtCustomerDetailSheet extends ConsumerStatefulWidget {
  const _DebtCustomerDetailSheet({required this.customer});

  final DebtCustomerDto customer;

  @override
  ConsumerState<_DebtCustomerDetailSheet> createState() =>
      _DebtCustomerDetailSheetState();
}

class _DebtCustomerDetailSheetState
    extends ConsumerState<_DebtCustomerDetailSheet> {
  bool _loading = true;
  bool _mutated = false;
  String? _error;
  DebtCustomerDetailDto? _detail;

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
      final detail = await ref
          .read(financeApiProvider)
          .getDebtCustomerDetail(widget.customer.id);
      if (!mounted) return;
      setState(() {
        _detail = detail;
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

  Future<void> _copyReminder(DebtCustomerDto customer) async {
    final text =
        'Assalomu alaykum, ${customer.fullName}! Do\'konimizdan joriy nasiya qoldig\'ingiz: '
        '${DecimalUtils.formatUzs(customer.currentBalance)}. Rahmat!';
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Telegram eslatma matni nusxalandi'),
        backgroundColor: AppColors.emerald,
      ),
    );
  }

  Future<void> _showPayDialog(DebtCustomerDto customer) async {
    final amountCtrl = TextEditingController(
      text: DecimalUtils.toApiMoneyString(customer.currentBalance),
    );
    final noteCtrl = TextEditingController();
    String method = 'cash';
    final idempotencyKey = const Uuid().v4();

    final paid = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        bool saving = false;
        String? localErr;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final half = DecimalUtils.divideAndRound(
              customer.currentBalance,
              Decimal.fromInt(2),
              2,
            );
            return AlertDialog(
              title: Text('${customer.fullName} — To\'lov qabul qilish'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Joriy qarz: ${DecimalUtils.formatUzs(customer.currentBalance)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: [
                        ActionChip(
                          label: const Text('Yarmi'),
                          onPressed: () {
                            amountCtrl.text = DecimalUtils.toApiMoneyString(
                              half,
                            );
                          },
                        ),
                        ActionChip(
                          label: const Text('To\'liq'),
                          onPressed: () {
                            amountCtrl.text = DecimalUtils.toApiMoneyString(
                              customer.currentBalance,
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: amountCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [DecimalTextInputFormatter(decimalRange: 2)],
                      decoration: const InputDecoration(
                        labelText: 'To\'lov summasi',
                        suffixText: "so'm",
                      ),
                    ),
                    const SizedBox(height: 10),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'cash', label: Text('Naqd')),
                        ButtonSegment(value: 'card', label: Text('Karta')),
                      ],
                      selected: {method},
                      onSelectionChanged: (s) {
                        setDialogState(() => method = s.first);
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
                            await ref.read(financeApiProvider).payDebt(
                                  customerId: customer.id,
                                  idempotencyKey: idempotencyKey,
                                  amount: amount,
                                  paymentMethod: method,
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
                  child: Text(saving ? 'Saqlanmoqda...' : 'Tasdiqlash'),
                ),
              ],
            );
          },
        );
      },
    );

    amountCtrl.dispose();
    noteCtrl.dispose();

    if (paid == true) {
      _mutated = true;
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final customer = _detail?.customer ?? widget.customer;
    final entries = _detail?.entries ?? const <DebtLedgerEntryDto>[];

    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (context, scrollController) {
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            customer.fullName,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Joriy qarz: ${DecimalUtils.formatUzs(customer.currentBalance)}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: customer.currentBalance > Decimal.zero
                                  ? AppColors.amberInk
                                  : AppColors.emerald,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(_mutated),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: customer.currentBalance > Decimal.zero
                            ? () => _showPayDialog(customer)
                            : null,
                        icon: const Icon(Icons.payments_outlined, size: 18),
                        label: const Text('To\'lov qabul qilish'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => _copyReminder(customer),
                      icon: const Icon(Icons.copy_outlined, size: 18),
                      label: const Text('Eslatma'),
                    ),
                  ],
                ),
              ),
              const Divider(height: 20),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                        ? Center(child: Text('Xatolik: $_error'))
                        : entries.isEmpty
                            ? const Center(
                                child: Text(
                                  'Harakatlar tarixi bo\'sh',
                                  style: TextStyle(color: AppColors.inkMuted),
                                ),
                              )
                            : ListView.separated(
                                controller: scrollController,
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  0,
                                  16,
                                  24,
                                ),
                                itemCount: entries.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (context, index) {
                                  final e = entries[index];
                                  final isPayment = e.entryType == 'payment';
                                  return Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: AppColors.surfaceSubtle,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.sm,
                                      ),
                                      border: Border.all(
                                        color: AppColors.border,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          isPayment
                                              ? Icons.arrow_downward_rounded
                                              : Icons.arrow_upward_rounded,
                                          color: isPayment
                                              ? AppColors.emerald
                                              : AppColors.amberInk,
                                          size: 20,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                isPayment
                                                    ? 'To\'lov (${e.paymentMethod == 'card' ? 'Karta' : 'Naqd'})'
                                                    : 'Nasiya qo\'shildi',
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 13,
                                                ),
                                              ),
                                              if (e.note != null &&
                                                  e.note!.isNotEmpty)
                                                Text(
                                                  e.note!,
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    color:
                                                        AppColors.inkSecondary,
                                                  ),
                                                ),
                                              Text(
                                                '${e.occurredAt.toLocal().year}-${e.occurredAt.toLocal().month.toString().padLeft(2, '0')}-${e.occurredAt.toLocal().day.toString().padLeft(2, '0')} '
                                                '${e.occurredAt.toLocal().hour.toString().padLeft(2, '0')}:${e.occurredAt.toLocal().minute.toString().padLeft(2, '0')}',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color: AppColors.inkMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.end,
                                          children: [
                                            Text(
                                              '${isPayment ? '-' : '+'}${DecimalUtils.formatUzs(e.amountDelta.abs())}',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                color: isPayment
                                                    ? AppColors.emerald
                                                    : AppColors.amberInk,
                                              ),
                                            ),
                                            Text(
                                              'Qoldiq: ${DecimalUtils.formatUzs(e.balanceAfter)}',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: AppColors.inkMuted,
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
            ],
          );
        },
      ),
    );
  }
}
