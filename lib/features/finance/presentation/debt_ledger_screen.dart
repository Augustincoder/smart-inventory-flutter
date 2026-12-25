import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/financial_error_helper.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/business_clock.dart';
import '../../../core/utils/business_date_formatter.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/money_input_formatter.dart';
import '../../../core/utils/phone_utils.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../core/widgets/money_field.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/daos/sales_dao.dart';
import '../../../data/remote/finance_api.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';

final pendingOfflineDebtSummaryProvider =
    StreamProvider.autoDispose<PendingDebtSummary>((ref) {
      return ref.watch(appDatabaseProvider).salesDao.watchPendingDebtSummary();
    });

class DebtLedgerScreen extends ConsumerStatefulWidget {
  const DebtLedgerScreen({super.key});

  @override
  ConsumerState<DebtLedgerScreen> createState() => _DebtLedgerScreenState();
}

class _DebtLedgerScreenState extends ConsumerState<DebtLedgerScreen> {
  final _searchController = TextEditingController();
  Timer? _searchDebounce;
  int _loadSeq = 0;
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
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String _) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) unawaited(_load());
    });
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref
          .read(financeApiProvider)
          .listDebtCustomers(
            search: _searchController.text.trim().isEmpty
                ? null
                : _searchController.text.trim(),
            onlyWithBalance: _onlyWithBalance,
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

  Future<void> _showCreateCustomerDialog() async {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _CreateDebtCustomerDialog(),
    );
    if (!mounted) return;
    if (created == true) {
      await _load();
    }
  }

  Future<void> _openCustomerDetail(DebtCustomerDto customer) async {
    var mutated = false;
    final pendingSummary = ref
        .read(pendingOfflineDebtSummaryProvider)
        .asData
        ?.value;
    final pendingAmount = pendingSummary?.amountByCustomerId[customer.id];
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      builder: (_) => _DebtCustomerDetailSheet(
        customer: customer,
        pendingOfflineAmount: pendingAmount,
        onMutated: () => mutated = true,
      ),
    );
    if (!mounted) return;
    if (changed == true || mutated) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final customers = _data?.customers ?? const <DebtCustomerDto>[];
    final totalReceivable = _data?.totalReceivable ?? Decimal.zero;
    final isOwner =
        ref.watch(authControllerProvider).user?.role == UserRole.owner;
    final pendingSummary = ref
        .watch(pendingOfflineDebtSummaryProvider)
        .asData
        ?.value;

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
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: _showCreateCustomerDialog,
                    icon: const Icon(Icons.person_add_alt_1, size: 16),
                    label: const Text('Yangi mijoz'),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF201F1C), AppColors.inkPrimary],
                ),
                borderRadius: BorderRadius.circular(24),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x22141413),
                    blurRadius: 18,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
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
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                DecimalUtils.formatUzs(totalReceivable),
                                style: AppTypography.tabular(
                                  const TextStyle(
                                    color: Colors.white,
                                    fontSize: 24,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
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
                              style: AppTypography.tabular(
                                const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const Text(
                              'Mijoz',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (!isOwner) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.emerald,
                            ),
                            onPressed: _showCreateCustomerDialog,
                            icon: const Icon(Icons.person_add_alt_1, size: 18),
                            label: const Text('Yangi mijoz'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(
                            Icons.refresh,
                            color: Colors.white70,
                          ),
                          tooltip: 'Yangilash',
                          onPressed: _load,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (pendingSummary != null && pendingSummary.count > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: AppAlertBanner(
                tone: AppAlertTone.info,
                icon: Icons.cloud_upload_outlined,
                message:
                    'Sinxronlanmagan ${pendingSummary.count} ta oflayn nasiya sotuvi '
                    '(${DecimalUtils.formatUzs(pendingSummary.totalAmount)}) — sinxronlangach balansga qo\'shiladi',
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  onSubmitted: (_) {
                    _searchDebounce?.cancel();
                    unawaited(_load());
                  },
                  decoration: InputDecoration(
                    hintText: 'Ism yoki telefon raqami',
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
                              _searchDebounce?.cancel();
                              _searchController.clear();
                              unawaited(_load());
                            },
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 8),
                FilterChip(
                  selected: _onlyWithBalance,
                  showCheckmark: false,
                  selectedColor: AppColors.brandSlate,
                  backgroundColor: AppColors.surface,
                  side: BorderSide(
                    color: _onlyWithBalance
                        ? AppColors.brandSlate
                        : AppColors.border,
                  ),
                  label: Text(
                    'Faqat qarzdorlar',
                    style: TextStyle(
                      color: _onlyWithBalance
                          ? Colors.white
                          : AppColors.inkSecondary,
                      fontWeight: FontWeight.w500,
                      fontSize: 13,
                    ),
                  ),
                  onSelected: (v) {
                    setState(() => _onlyWithBalance = v);
                    unawaited(_load());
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
                      child: AppErrorState(message: _error!, onRetry: _load),
                    ),
                  )
                : customers.isEmpty
                ? AppEmptyState(
                    icon: Icons.menu_book_outlined,
                    title: _onlyWithBalance
                        ? 'Qarzdor mijozlar topilmadi'
                        : 'Nasiya mijozlari topilmadi',
                    subtitle: _onlyWithBalance
                        ? 'Barcha mijozlarni ko\'rish uchun filtrni o\'chiring'
                        : 'Yangi mijoz qo\'shing yoki qidiruv so\'zini o\'zgartiring',
                    actionLabel: _onlyWithBalance
                        ? 'Barchasini ko\'rish'
                        : null,
                    onAction: _onlyWithBalance
                        ? () {
                            setState(() => _onlyWithBalance = false);
                            unawaited(_load());
                          }
                        : null,
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      itemCount: customers.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final c = customers[index];
                        final hasDebt = c.currentBalance > Decimal.zero;
                        final pendingAmt =
                            pendingSummary?.amountByCustomerId[c.id];
                        final formattedPhone = PhoneUtils.formatDisplay(c.phone);
                        final isOverLimit =
                            c.creditLimit != null &&
                            c.creditLimit! > Decimal.zero &&
                            c.currentBalance > c.creditLimit!;
                        final isOverdue =
                            hasDebt &&
                            c.dueDate != null &&
                            DateTime(
                              c.dueDate!.year,
                              c.dueDate!.month,
                              c.dueDate!.day,
                            ).isBefore(BusinessClock.todayTashkent());
                        return AppSurfaceCard(
                          padding: const EdgeInsets.all(16),
                          borderColor: isOverdue || isOverLimit
                              ? AppColors.crimsonBorder
                              : AppColors.border,
                          onTap: () => _openCustomerDetail(c),
                          child: Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: hasDebt
                                    ? AppColors.amberBg
                                    : AppColors.emeraldBg,
                                child: Text(
                                  c.fullName.isNotEmpty
                                      ? c.fullName[0].toUpperCase()
                                      : '?',
                                  style: TextStyle(
                                    color: hasDebt
                                        ? AppColors.amberInk
                                        : AppColors.emeraldInk,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      c.fullName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 15,
                                        color: AppColors.inkPrimary,
                                      ),
                                    ),
                                    if (formattedPhone.isNotEmpty)
                                      Text(
                                        formattedPhone,
                                        style: AppTypography.tabular(
                                          const TextStyle(
                                            fontSize: 12,
                                            color: AppColors.inkMuted,
                                          ),
                                        ),
                                      ),
                                    if (c.note != null && c.note!.isNotEmpty)
                                      Text(
                                        c.note!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: AppColors.inkSecondary,
                                        ),
                                      ),
                                    if (pendingAmt != null &&
                                            pendingAmt > Decimal.zero ||
                                        isOverdue ||
                                        isOverLimit) ...[
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        children: [
                                          if (pendingAmt != null &&
                                              pendingAmt > Decimal.zero)
                                            StatusPill(
                                              label:
                                                  'Oflayn +${DecimalUtils.formatUzs(pendingAmt, withSuffix: false)}',
                                              tone: StatusTone.brand,
                                            ),
                                          if (isOverdue)
                                            const StatusPill(
                                              label: 'Muddati o\'tgan',
                                              tone: StatusTone.danger,
                                            ),
                                          if (isOverLimit)
                                            const StatusPill(
                                              label: 'Limitdan oshgan',
                                              tone: StatusTone.danger,
                                            ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                DecimalUtils.formatUzs(c.currentBalance),
                                style: AppTypography.tabular(
                                  TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15,
                                    color: hasDebt
                                        ? AppColors.amberInk
                                        : AppColors.emerald,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: AppColors.inkMuted,
                              ),
                            ],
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
  const _DebtCustomerDetailSheet({
    required this.customer,
    this.pendingOfflineAmount,
    this.onMutated,
  });

  final DebtCustomerDto customer;
  final Decimal? pendingOfflineAmount;
  final VoidCallback? onMutated;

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
        _error = e is ApiException ? e.message : AppStringsUz.unknownError;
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
    final paid = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PayDebtDialog(customer: customer),
    );
    if (!mounted) return;
    if (paid == true) {
      _mutated = true;
      widget.onMutated?.call();
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final customer = _detail?.customer ?? widget.customer;
    final entries = _detail?.entries ?? const <DebtLedgerEntryDto>[];
    final pendingAmt = widget.pendingOfflineAmount;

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
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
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
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            'Joriy qarz: ${DecimalUtils.formatUzs(customer.currentBalance)}',
                            style: AppTypography.tabular(
                              TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: customer.currentBalance > Decimal.zero
                                    ? AppColors.amberInk
                                    : AppColors.emerald,
                              ),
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
              if (pendingAmt != null && pendingAmt > Decimal.zero)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: AppAlertBanner(
                    tone: AppAlertTone.info,
                    icon: Icons.cloud_upload_outlined,
                    message:
                        'Oflayn navbatda +${DecimalUtils.formatUzs(pendingAmt)} nasiya sotuvi bor (sinxronlangach balansga qo\'shiladi)',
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
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Center(
                          child: AppErrorState(
                            message: _error!,
                            onRetry: _load,
                          ),
                        ),
                      )
                    : entries.isEmpty
                    ? const AppEmptyState(
                        icon: Icons.history_rounded,
                        title: 'Harakatlar tarixi bo\'sh',
                      )
                    : ListView.separated(
                        controller: scrollController,
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final e = entries[index];
                          final isReduction = e.amountDelta < Decimal.zero;
                          final entryTitle = switch (e.entryType) {
                            'payment' =>
                              'To\'lov (${e.paymentMethod == 'card' ? 'Karta' : 'Naqd'})',
                            'charge' => 'Nasiya qo\'shildi',
                            'adjustment' =>
                              isReduction
                                  ? 'Qaytarish'
                                  : 'Boshlang\'ich qarz / Tuzatish',
                            _ =>
                              isReduction
                                  ? 'Kamaytirish'
                                  : 'Nasiya qo\'shildi',
                          };
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceSubtle,
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isReduction
                                      ? Icons.arrow_downward_rounded
                                      : Icons.arrow_upward_rounded,
                                  color: isReduction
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
                                        entryTitle,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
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
                                        BusinessDateFormatter.formatUzDateTime(
                                          e.occurredAt,
                                        ),
                                        style: AppTypography.tabular(
                                          const TextStyle(
                                            fontSize: 12,
                                            color: AppColors.inkMuted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      '${isReduction ? '-' : '+'}${DecimalUtils.formatUzs(e.amountDelta.abs())}',
                                      style: AppTypography.tabular(
                                        TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: isReduction
                                              ? AppColors.emerald
                                              : AppColors.amberInk,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      'Qoldiq: ${DecimalUtils.formatUzs(e.balanceAfter)}',
                                      style: AppTypography.tabular(
                                        const TextStyle(
                                          fontSize: 12,
                                          color: AppColors.inkMuted,
                                        ),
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

class _CreateDebtCustomerDialog extends ConsumerStatefulWidget {
  const _CreateDebtCustomerDialog();

  @override
  ConsumerState<_CreateDebtCustomerDialog> createState() =>
      _CreateDebtCustomerDialogState();
}

class _CreateDebtCustomerDialogState
    extends ConsumerState<_CreateDebtCustomerDialog> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _openingCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _noteCtrl.dispose();
    _openingCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Mijoz ismini kiriting');
      return;
    }
    final phoneErr = PhoneUtils.validateUzPhone(_phoneCtrl.text);
    if (phoneErr != null) {
      setState(() => _error = phoneErr);
      return;
    }
    final normalizedPhone = PhoneUtils.normalizeUzPhone(_phoneCtrl.text);
    final opening = DecimalUtils.tryParse(_openingCtrl.text);
    if (opening != null && opening < Decimal.zero) {
      setState(() => _error = 'Eski qarz manfiy bo\'lishi mumkin emas');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(financeApiProvider)
          .createDebtCustomer(
            fullName: name,
            phone: normalizedPhone,
            note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
            openingBalance: opening,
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
        title: const Text('Yangi nasiya mijoz'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Mijoz ismi',
                  hintText: 'Masalan: Alisher aka',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Telefon (ixtiyoriy)',
                  hintText: '+998 90 123 45 67',
                ),
              ),
              const SizedBox(height: 12),
              MoneyField(
                controller: _openingCtrl,
                labelText: 'Eski qarz qoldig\'i (so\'m)',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Izoh (ixtiyoriy)',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: AppColors.crimson)),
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
            child: Text(_saving ? 'Saqlanmoqda...' : 'Saqlash'),
          ),
        ],
      ),
    );
  }
}

class _PayDebtDialog extends ConsumerStatefulWidget {
  const _PayDebtDialog({required this.customer});

  final DebtCustomerDto customer;

  @override
  ConsumerState<_PayDebtDialog> createState() => _PayDebtDialogState();
}

class _PayDebtDialogState extends ConsumerState<_PayDebtDialog> {
  static const _uuid = Uuid();
  late final TextEditingController _amountCtrl;
  final _noteCtrl = TextEditingController();
  String _idempotencyKey = const Uuid().v4();
  bool _needsKeyRotation = false;
  late Decimal _currentBalance;
  String _method = 'cash';
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _currentBalance = widget.customer.currentBalance;
    _amountCtrl = TextEditingController(
      text: MoneyInputFormatter.format(
        DecimalUtils.toInputMoneyString(_currentBalance),
      ),
    );
    _amountCtrl.addListener(_onAmountChanged);
  }

  @override
  void dispose() {
    _amountCtrl.removeListener(_onAmountChanged);
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _onAmountChanged() {
    if (_needsKeyRotation) {
      _idempotencyKey = _uuid.v4();
      _needsKeyRotation = false;
    }
    if (mounted) {
      setState(() => _error = null);
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    final amount = DecimalUtils.tryParse(_amountCtrl.text);
    if (amount == null || amount <= Decimal.zero) {
      setState(() => _error = 'To\'g\'ri summa kiriting');
      return;
    }
    if (amount > _currentBalance) {
      setState(
        () => _error =
            'To\'lov joriy qarzdan (${DecimalUtils.formatUzs(_currentBalance)}) oshmasligi kerak',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final api = ref.read(financeApiProvider);
      // Verify fresh server balance before applying payment (DEBT-06).
      final fresh = await api.getDebtCustomerDetail(widget.customer.id);
      if (!mounted) return;
      if (fresh.customer.currentBalance != _currentBalance &&
          amount > fresh.customer.currentBalance) {
        setState(() {
          _currentBalance = fresh.customer.currentBalance;
          _saving = false;
          _error =
              'Mijoz qarzi yangilandi (${DecimalUtils.formatUzs(_currentBalance)}). Summani tekshiring.';
        });
        return;
      }
      _currentBalance = fresh.customer.currentBalance;

      await api.payDebt(
        customerId: widget.customer.id,
        idempotencyKey: _idempotencyKey,
        amount: amount,
        paymentMethod: _method,
        note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      _needsKeyRotation = true;
      setState(() {
        _saving = false;
        _error = formatFinancialError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final half = DecimalUtils.divideAndRound(
      _currentBalance,
      Decimal.fromInt(2),
      2,
    );
    final parsed = DecimalUtils.tryParse(_amountCtrl.text);
    final remainingAfter =
        parsed != null && parsed > Decimal.zero
            ? DecimalUtils.roundMoney(_currentBalance - parsed)
            : null;

    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text('${widget.customer.fullName} — To\'lov qabul qilish'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Joriy qarz: ${DecimalUtils.formatUzs(_currentBalance)}',
                style: AppTypography.tabular(
                  const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  ActionChip(
                    label: const Text('Yarmi'),
                    onPressed: () {
                      _amountCtrl.text = MoneyInputFormatter.format(
                        DecimalUtils.toInputMoneyString(half),
                      );
                    },
                  ),
                  ActionChip(
                    label: const Text('To\'liq'),
                    onPressed: () {
                      _amountCtrl.text = MoneyInputFormatter.format(
                        DecimalUtils.toInputMoneyString(_currentBalance),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              MoneyField(
                controller: _amountCtrl,
                labelText: 'To\'lov summasi (so\'m)',
              ),
              if (remainingAfter != null) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: remainingAfter < Decimal.zero
                        ? AppColors.crimsonBg
                        : remainingAfter == Decimal.zero
                        ? AppColors.emeraldBg
                        : AppColors.amberBg,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Text(
                    remainingAfter < Decimal.zero
                        ? 'Summa qarzdan ${DecimalUtils.formatUzs(remainingAfter.abs())} ortiq'
                        : remainingAfter == Decimal.zero
                        ? 'To\'lovdan keyingi qoldiq: 0 so\'m (to\'liq yopiladi)'
                        : 'To\'lovdan keyingi qoldiq: ${DecimalUtils.formatUzs(remainingAfter)}',
                    style: AppTypography.tabular(
                      TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: remainingAfter < Decimal.zero
                            ? AppColors.crimsonInk
                            : remainingAfter == Decimal.zero
                            ? AppColors.emeraldInk
                            : AppColors.amberInk,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'cash', label: Text('Naqd')),
                  ButtonSegment(value: 'card', label: Text('Karta')),
                ],
                selected: {_method},
                onSelectionChanged: (s) {
                  if (_needsKeyRotation) {
                    _idempotencyKey = _uuid.v4();
                    _needsKeyRotation = false;
                  }
                  setState(() => _method = s.first);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Izoh (ixtiyoriy)',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: AppColors.crimson)),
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
            onPressed: _saving ? null : _submit,
            child: Text(_saving ? 'Saqlanmoqda...' : 'Tasdiqlash'),
          ),
        ],
      ),
    );
  }
}
