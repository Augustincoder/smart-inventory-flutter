import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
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
    }
  }

  Future<void> _toggleActive(UserModel user, bool active) async {
    try {
      await ref.read(authApiProvider).updateUser(user.id, isActive: active);
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    }
  }

  Future<void> _showCreateCashierDialog() async {
    final formKey = GlobalKey<FormState>();
    final usernameCtrl = TextEditingController();
    final fullNameCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();

    final created = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text(AppStringsUz.newCashierButton),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: usernameCtrl,
                decoration: const InputDecoration(
                  labelText: AppStringsUz.usernameLabel,
                  hintText: 'kassa1',
                ),
                validator: (v) {
                  if (v == null || v.trim().length < 3) {
                    return 'Kamida 3 ta belgi (a-z, 0-9, . _ -)';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: fullNameCtrl,
                decoration: const InputDecoration(labelText: 'To\'liq ismi'),
                validator:
                    (v) =>
                        v == null || v.trim().isEmpty ? 'Ism kiriting' : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: passwordCtrl,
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
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text(AppStringsUz.cancel),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.of(dialogCtx).pop(true);
              }
            },
            child: const Text(AppStringsUz.save),
          ),
        ],
      ),
    );

    final username = usernameCtrl.text;
    final fullName = fullNameCtrl.text;
    final password = passwordCtrl.text;
    usernameCtrl.dispose();
    fullNameCtrl.dispose();
    passwordCtrl.dispose();

    if (created != true || !mounted) return;
    try {
      await ref
          .read(authApiProvider)
          .createUser(
            username: username,
            fullName: fullName,
            password: password,
            role: UserRole.cashier,
          );
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = ref.watch(authControllerProvider).user?.id;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Row(
            children: [
              IconButton(
                onPressed: () => context.go('/owner/settings'),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              Expanded(
                child: Text(
                  AppStringsUz.staffManagementTitle,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: _showCreateCashierDialog,
                icon: const Icon(Icons.person_add_outlined),
                label: const Text(AppStringsUz.newCashierButton),
              ),
            ],
          ),
        ),
        Expanded(
          child:
              _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _errorText != null
                  ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_errorText!),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _load,
                          child: const Text(AppStringsUz.retryEvent),
                        ),
                      ],
                    ),
                  )
                  : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: _users.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final u = _users[index];
                      final isSelf = u.id == currentUserId;
                      return Card(
                        child: ListTile(
                          title: Text(
                            u.fullName,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '@${u.username} • ${u.role == UserRole.owner ? AppStringsUz.roleOwner : AppStringsUz.roleCashier}',
                          ),
                          trailing: Switch(
                            value: u.isActive,
                            onChanged:
                                isSelf
                                    ? null
                                    : (val) => unawaited(_toggleActive(u, val)),
                          ),
                        ),
                      );
                    },
                  ),
        ),
      ],
    );
  }
}
