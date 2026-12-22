import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/remote/auth_api.dart';
import '../domain/user_model.dart';
import 'auth_controller.dart';
import 'widgets/edit_user_credentials_sheet.dart';

class UsersManagementScreen extends ConsumerStatefulWidget {
  const UsersManagementScreen({super.key});

  @override
  ConsumerState<UsersManagementScreen> createState() =>
      _UsersManagementScreenState();
}

class _UsersManagementScreenState extends ConsumerState<UsersManagementScreen> {
  List<UserModel> _users = const <UserModel>[];
  bool _loading = true;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _errorText = null;
    });
    try {
      final list = await ref.read(authApiProvider).listUsers();
      if (mounted) {
        setState(() {
          _users = list;
          _loading = false;
        });
      }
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

  Future<void> _toggleActive(UserModel user, bool active) async {
    if (!active) {
      // [KONTRAKT]: Backend should immediately revoke active access/refresh
      // tokens on user deactivation; offline clients also enforce isActive checks
      // on session restore (CAT-03 / AUTH-03).
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          title: const Text('Sotuvchini bloklash'),
          content: Text(
            '${user.fullName} (@${user.username}) tizimga kira olmaydi va amaldagi sessiyasi bekor qilinadi. '
            'Oflayn qurilmada bloklash keyingi ulanishda kuchga kiradi. Davom etasizmi?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text(AppStringsUz.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.crimson),
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text('Bloklash'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    try {
      await ref.read(authApiProvider).updateUser(user.id, isActive: active);
      if (!mounted) return;
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStringsUz.unknownError)),
        );
      }
    }
  }

  Future<void> _editUserCredentials(UserModel user, bool isSelf) async {
    final result = await showEditUserCredentialsSheet(
      context,
      targetUser: user,
      isSelf: isSelf,
      existingUsers: _users,
    );
    if (result == null || !mounted) return;
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isSelf
              ? 'Hisob ma\'lumotlari yangilandi!'
              : '${result.user.fullName} ma\'lumotlari yangilandi!',
        ),
      ),
    );
  }

  Future<void> _showCreateCashierDialog() async {
    final created = await showDialog<UserModel>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CreateCashierDialog(existingUsers: _users),
    );

    if (created == null || !mounted) return;
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Yangi sotuvchi qo\'shildi: @${created.username}')),
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = ref.watch(authControllerProvider).user?.id;
    final sortedUsers = [..._users]..sort((a, b) {
      final aSelf = a.id == currentUserId ? 0 : 1;
      final bSelf = b.id == currentUserId ? 0 : 1;
      if (aSelf != bSelf) return aSelf.compareTo(bSelf);
      return a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
    });

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/owner/settings');
      },
      child: Column(
        children: [
          AppSubPageHeader(
            title: AppStringsUz.staffManagementTitle,
            onBack: () => context.go('/owner/settings'),
            trailing: FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 38),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onPressed: _showCreateCashierDialog,
              icon: const Icon(Icons.person_add_outlined, size: 16),
              label: const Text(AppStringsUz.newCashierButton),
            ),
          ),
          Expanded(
            child: _loading
                ? ListView.separated(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    itemCount: 4,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, _) =>
                        const AppSkeletonBox(height: 76, radius: AppRadius.lg),
                  )
                : _errorText != null
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                      child: AppErrorState(
                        message: _errorText!,
                        onRetry: _load,
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      itemCount: sortedUsers.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final u = sortedUsers[index];
                        final isSelf = u.id == currentUserId;
                        final isOwner = u.role == UserRole.owner;
                        return AppSurfaceCard(
                          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                          onTap: () => unawaited(_editUserCredentials(u, isSelf)),
                          child: Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: isOwner
                                    ? AppColors.emeraldBg
                                    : AppColors.surfaceSubtle,
                                foregroundColor: isOwner
                                    ? AppColors.emeraldInk
                                    : AppColors.brandSlate,
                                child: Text(
                                  _initials(u.fullName),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      u.fullName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.inkPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          '@${u.username}',
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            color: AppColors.inkMuted,
                                          ),
                                        ),
                                        StatusPill(
                                          label: isOwner
                                              ? AppStringsUz.roleOwner
                                              : AppStringsUz.roleCashier,
                                          tone: isOwner
                                              ? StatusTone.success
                                              : StatusTone.neutral,
                                        ),
                                        if (isSelf)
                                          const StatusPill(
                                            label: 'Siz',
                                            tone: StatusTone.brand,
                                          ),
                                        if (!u.isActive)
                                          const StatusPill(
                                            label: 'Bloklangan',
                                            tone: StatusTone.danger,
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              if (!isSelf)
                                Transform.scale(
                                  scale: 0.85,
                                  child: Switch(
                                    activeThumbColor: AppColors.emerald,
                                    value: u.isActive,
                                    onChanged: (val) =>
                                        unawaited(_toggleActive(u, val)),
                                  ),
                                ),
                              if (!isSelf) const SizedBox(width: 4),
                              IconButton(
                                tooltip: 'Login va parol',
                                onPressed: () =>
                                    unawaited(_editUserCredentials(u, isSelf)),
                                icon: const Icon(
                                  Icons.edit_outlined,
                                  size: 20,
                                  color: AppColors.inkSecondary,
                                ),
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
  }
}

class _CreateCashierDialog extends ConsumerStatefulWidget {
  const _CreateCashierDialog({required this.existingUsers});

  final List<UserModel> existingUsers;

  @override
  ConsumerState<_CreateCashierDialog> createState() =>
      _CreateCashierDialogState();
}

class _CreateCashierDialogState extends ConsumerState<_CreateCashierDialog> {
  static final RegExp _usernamePattern = RegExp(r'^[a-z0-9._-]+$');

  final _formKey = GlobalKey<FormState>();
  final _usernameCtrl = TextEditingController();
  final _fullNameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _saving = false;
  String? _errorText;

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _fullNameCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _saving = true;
      _errorText = null;
    });

    try {
      final created = await ref
          .read(authApiProvider)
          .createUser(
            username: _usernameCtrl.text.trim().toLowerCase(),
            fullName: _fullNameCtrl.text.trim(),
            password: _passwordCtrl.text,
            role: UserRole.cashier,
          );
      if (mounted) Navigator.of(context).pop(created);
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
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: const Text(AppStringsUz.newCashierButton),
        content: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _usernameCtrl,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setState(() => _errorText = null),
                  decoration: const InputDecoration(
                    labelText: AppStringsUz.usernameLabel,
                    hintText: 'kassa1',
                  ),
                  validator: (v) {
                    final cleaned = v?.trim().toLowerCase() ?? '';
                    if (cleaned.length < 3 ||
                        cleaned.length > 64 ||
                        !_usernamePattern.hasMatch(cleaned)) {
                      return 'Kamida 3 ta belgi (faqat a-z, 0-9, . _ -)';
                    }
                    final exists = widget.existingUsers.any(
                      (u) => u.username.toLowerCase() == cleaned,
                    );
                    if (exists) {
                      return AppStringsUz.usernameAlreadyExists;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _fullNameCtrl,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setState(() => _errorText = null),
                  decoration: const InputDecoration(labelText: 'To\'liq ismi'),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'Ism kiriting' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _passwordCtrl,
                  obscureText: _obscurePassword,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setState(() => _errorText = null),
                  decoration: InputDecoration(
                    labelText: AppStringsUz.passwordLabel,
                    suffixIcon: IconButton(
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                  validator: (v) =>
                      v == null || v.trim().isEmpty || v.length < 6
                      ? 'Kamida 6 ta belgi (bo\'sh joy emas)'
                      : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _confirmCtrl,
                  obscureText: _obscureConfirm,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setState(() => _errorText = null),
                  decoration: InputDecoration(
                    labelText: 'Parolni tasdiqlang',
                    suffixIcon: IconButton(
                      onPressed: () =>
                          setState(() => _obscureConfirm = !_obscureConfirm),
                      icon: Icon(
                        _obscureConfirm
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                  validator: (v) =>
                      v != _passwordCtrl.text ? 'Parollar mos kelmadi' : null,
                ),
                if (_errorText != null) ...[
                  const SizedBox(height: 10),
                  AppAlertBanner(
                    message: _errorText!,
                    tone: AppAlertTone.danger,
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text(AppStringsUz.cancel),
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
                : const Text(AppStringsUz.save),
          ),
        ],
      ),
    );
  }
}
