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
    try {
      await ref.read(authApiProvider).updateUser(user.id, isActive: active);
      if (!mounted) return;
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStringsUz.unknownError)),
        );
      }
    }
  }

  Future<void> _showCreateCashierDialog() async {
    final result = await showDialog<({String username, String fullName, String password})>(
      context: context,
      builder: (_) => const _CreateCashierDialog(),
    );

    if (result == null || !mounted) return;
    try {
      await ref
          .read(authApiProvider)
          .createUser(
            username: result.username,
            fullName: result.fullName,
            password: result.password,
            role: UserRole.cashier,
          );
      if (!mounted) return;
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStringsUz.unknownError)),
        );
      }
    }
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
            onPressed: _showCreateCashierDialog,
            icon: const Icon(Icons.person_add_outlined, size: 18),
            label: const Text(AppStringsUz.newCashierButton),
          ),
        ),
        Expanded(
          child:
              _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _errorText != null
                  ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: AppErrorState(message: _errorText!, onRetry: _load),
                  )
                  : ListView.separated(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    itemCount: _users.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final u = _users[index];
                      final isSelf = u.id == currentUserId;
                      final isOwner = u.role == UserRole.owner;
                      return AppSurfaceCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              backgroundColor:
                                  isOwner
                                      ? AppColors.emeraldBg
                                      : AppColors.surfaceSubtle,
                              foregroundColor:
                                  isOwner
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
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.inkPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Row(
                                    children: [
                                      Text(
                                        '@${u.username}',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: AppColors.inkMuted,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      StatusPill(
                                        label:
                                            isOwner
                                                ? AppStringsUz.roleOwner
                                                : AppStringsUz.roleCashier,
                                        tone:
                                            isOwner
                                                ? StatusTone.success
                                                : StatusTone.neutral,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              activeThumbColor: AppColors.emerald,
                              value: u.isActive,
                              onChanged:
                                  isSelf
                                      ? null
                                      : (val) => unawaited(
                                        _toggleActive(u, val),
                                      ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
        ),
      ],
    ),
    );
  }
}

class _CreateCashierDialog extends StatefulWidget {
  const _CreateCashierDialog();

  @override
  State<_CreateCashierDialog> createState() => _CreateCashierDialogState();
}

class _CreateCashierDialogState extends State<_CreateCashierDialog> {
  static final RegExp _usernamePattern = RegExp(r'^[a-z0-9._-]+$');

  final _formKey = GlobalKey<FormState>();
  final _usernameCtrl = TextEditingController();
  final _fullNameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _fullNameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(AppStringsUz.newCashierButton),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _usernameCtrl,
              decoration: const InputDecoration(
                labelText: AppStringsUz.usernameLabel,
                hintText: 'kassa1',
              ),
              validator: (v) {
                final cleaned = v?.trim().toLowerCase() ?? '';
                if (cleaned.length < 3 || !_usernamePattern.hasMatch(cleaned)) {
                  return 'Kamida 3 ta belgi (faqat a-z, 0-9, . _ -)';
                }
                return null;
              },
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _fullNameCtrl,
              decoration: const InputDecoration(labelText: 'To\'liq ismi'),
              validator:
                  (v) => v == null || v.trim().isEmpty ? 'Ism kiriting' : null,
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _passwordCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: AppStringsUz.passwordLabel,
              ),
              validator:
                  (v) =>
                      v == null || v.length < 6 ? 'Kamida 6 ta belgi' : null,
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
          onPressed: () {
            if (_formKey.currentState?.validate() ?? false) {
              Navigator.of(context).pop((
                username: _usernameCtrl.text.trim().toLowerCase(),
                fullName: _fullNameCtrl.text.trim(),
                password: _passwordCtrl.text,
              ));
            }
          },
          child: const Text(AppStringsUz.save),
        ),
      ],
    );
  }
}
