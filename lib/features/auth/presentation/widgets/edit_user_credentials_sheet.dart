import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_strings_uz.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/app_ui_components.dart';
import '../../../../data/remote/auth_api.dart';
import '../../../../sync/sync_engine.dart';
import '../../domain/user_model.dart';
import '../auth_controller.dart';

Future<UserUpdateResult?> showEditUserCredentialsSheet(
  BuildContext context, {
  required UserModel targetUser,
  required bool isSelf,
  List<UserModel> existingUsers = const <UserModel>[],
}) {
  return showModalBottomSheet<UserUpdateResult>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _EditUserCredentialsSheet(
      targetUser: targetUser,
      isSelf: isSelf,
      existingUsers: existingUsers,
    ),
  );
}

class _EditUserCredentialsSheet extends ConsumerStatefulWidget {
  const _EditUserCredentialsSheet({
    required this.targetUser,
    required this.isSelf,
    required this.existingUsers,
  });

  final UserModel targetUser;
  final bool isSelf;
  final List<UserModel> existingUsers;

  @override
  ConsumerState<_EditUserCredentialsSheet> createState() =>
      _EditUserCredentialsSheetState();
}

class _EditUserCredentialsSheetState
    extends ConsumerState<_EditUserCredentialsSheet> {
  static final RegExp _usernamePattern = RegExp(r'^[a-z0-9._-]+$');

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _fullNameCtrl;
  late final TextEditingController _usernameCtrl;
  final _newPasswordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();
  final _currentPasswordCtrl = TextEditingController();

  bool _changePassword = false;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _obscureCurrent = true;
  bool _submitting = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _fullNameCtrl = TextEditingController(text: widget.targetUser.fullName);
    _usernameCtrl = TextEditingController(text: widget.targetUser.username);
  }

  @override
  void dispose() {
    _fullNameCtrl.dispose();
    _usernameCtrl.dispose();
    _newPasswordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    _currentPasswordCtrl.dispose();
    super.dispose();
  }

  String get _normalizedUsername => _usernameCtrl.text.trim().toLowerCase();
  String get _trimmedFullName => _fullNameCtrl.text.trim();

  bool get _usernameChanged =>
      _normalizedUsername != widget.targetUser.username;
  bool get _fullNameChanged => _trimmedFullName != widget.targetUser.fullName;
  bool get _requiresCurrentPassword =>
      widget.isSelf && (_usernameChanged || _changePassword);
  bool get _hasChanges =>
      _fullNameChanged || _usernameChanged || _changePassword;

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }

  Future<void> _submit() async {
    if (_submitting || !_hasChanges) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    try {
      final res = await ref
          .read(authApiProvider)
          .updateUser(
            widget.targetUser.id,
            username: _usernameChanged ? _normalizedUsername : null,
            fullName: _fullNameChanged ? _trimmedFullName : null,
            password: _changePassword ? _newPasswordCtrl.text : null,
            currentPassword: _requiresCurrentPassword
                ? _currentPasswordCtrl.text
                : null,
          );

      if (widget.isSelf) {
        await ref
            .read(authControllerProvider.notifier)
            .syncUpdatedSelfUser(
              res.user,
              refreshedSession: res.refreshedSession,
            );
      }

      unawaited(HapticFeedback.mediumImpact());
      if (mounted) {
        Navigator.of(context).pop(res);
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _errorText = e.message;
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

  @override
  Widget build(BuildContext context) {
    final isOnline = ref.watch(syncEngineProvider.select((s) => s.isOnline));
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isOwnerTarget = widget.targetUser.role == UserRole.owner;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: isOwnerTarget
                          ? AppColors.emeraldBg
                          : AppColors.surfaceSubtle,
                      foregroundColor: isOwnerTarget
                          ? AppColors.emeraldInk
                          : AppColors.brandSlate,
                      child: Text(
                        _initials(widget.targetUser.fullName),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.isSelf
                                ? AppStringsUz.myAccountTitle
                                : 'Sotuvchini tahrirlash',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '@${widget.targetUser.username}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.inkMuted,
                                ),
                              ),
                              StatusPill(
                                label: isOwnerTarget
                                    ? AppStringsUz.roleOwner
                                    : AppStringsUz.roleCashier,
                                tone: isOwnerTarget
                                    ? StatusTone.success
                                    : StatusTone.neutral,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (!isOnline) ...[
                  const SizedBox(height: AppSpacing.md),
                  const AppAlertBanner(
                    message:
                        'Login yoki parolni o\'zgartirish uchun internet aloqasi kerak',
                    tone: AppAlertTone.warning,
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _fullNameCtrl,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setState(() => _errorText = null),
                  decoration: const InputDecoration(
                    labelText: 'To\'liq ismi',
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'Ism kiriting' : null,
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _usernameCtrl,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setState(() => _errorText = null),
                  decoration: const InputDecoration(
                    labelText: AppStringsUz.usernameLabel,
                    hintText: 'masalan: kassa1',
                    prefixIcon: Icon(Icons.alternate_email_rounded),
                  ),
                  validator: (v) {
                    final cleaned = v?.trim().toLowerCase() ?? '';
                    if (cleaned.length < 3 ||
                        cleaned.length > 64 ||
                        !_usernamePattern.hasMatch(cleaned)) {
                      return '3–64 belgi (faqat a-z, 0-9, . _ -)';
                    }
                    final dup = widget.existingUsers.any(
                      (u) =>
                          u.id != widget.targetUser.id &&
                          u.username.toLowerCase() == cleaned,
                    );
                    if (dup) {
                      return AppStringsUz.usernameAlreadyExists;
                    }
                    return null;
                  },
                ),
                if (_usernameChanged && _normalizedUsername.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Yangi login: @$_normalizedUsername',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.emeraldInk,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _changePassword,
                  onChanged: _submitting
                      ? null
                      : (val) {
                          unawaited(HapticFeedback.selectionClick());
                          setState(() {
                            _changePassword = val;
                            _errorText = null;
                            if (!val) {
                              _newPasswordCtrl.clear();
                              _confirmPasswordCtrl.clear();
                            }
                          });
                        },
                  title: const Text(
                    'Yangi parol o\'rnatish',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
                if (_changePassword) ...[
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _newPasswordCtrl,
                    obscureText: _obscureNew,
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => setState(() => _errorText = null),
                    decoration: InputDecoration(
                      labelText: 'Yangi parol',
                      prefixIcon: const Icon(Icons.lock_outline_rounded),
                      suffixIcon: IconButton(
                        onPressed: () =>
                            setState(() => _obscureNew = !_obscureNew),
                        icon: Icon(
                          _obscureNew
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    validator: (v) {
                      if (!_changePassword) return null;
                      if (v == null || v.trim().isEmpty || v.length < 6) {
                        return 'Kamida 6 ta belgi (bo\'sh joy emas)';
                      }
                      if (v.length > 128) {
                        return 'Parol 128 belgidan oshmasin';
                      }
                      if (_requiresCurrentPassword &&
                          _currentPasswordCtrl.text.isNotEmpty &&
                          v == _currentPasswordCtrl.text) {
                        return AppStringsUz.passwordUnchanged;
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    controller: _confirmPasswordCtrl,
                    obscureText: _obscureConfirm,
                    textInputAction: _requiresCurrentPassword
                        ? TextInputAction.next
                        : TextInputAction.done,
                    onChanged: (_) => setState(() => _errorText = null),
                    decoration: InputDecoration(
                      labelText: 'Yangi parolni tasdiqlang',
                      prefixIcon: const Icon(Icons.lock_reset_rounded),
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
                    validator: (v) {
                      if (!_changePassword) return null;
                      if (v != _newPasswordCtrl.text) {
                        return 'Parollar mos kelmadi';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 10),
                  AppAlertBanner(
                    message: widget.isSelf
                        ? 'Parol yangilanganda boshqa qurilmalardagi sessiyalar yakunlanadi, ushbu telefon esa faol qoladi.'
                        : 'Parol yangilanganda sotuvchining barcha eski sessiyalari yakunlanadi va u yangi parol bilan kirishi kerak.',
                    tone: AppAlertTone.info,
                  ),
                ],
                if (_requiresCurrentPassword) ...[
                  const SizedBox(height: AppSpacing.md),
                  const AppAlertBanner(
                    message: 'Xavfsizlik uchun joriy parolingizni kiriting.',
                    tone: AppAlertTone.warning,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _currentPasswordCtrl,
                    obscureText: _obscureCurrent,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => setState(() => _errorText = null),
                    decoration: InputDecoration(
                      labelText: 'Joriy parol *',
                      prefixIcon: const Icon(Icons.verified_user_outlined),
                      suffixIcon: IconButton(
                        onPressed: () =>
                            setState(() => _obscureCurrent = !_obscureCurrent),
                        icon: Icon(
                          _obscureCurrent
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    validator: (v) {
                      if (!_requiresCurrentPassword) return null;
                      if (v == null || v.isEmpty) {
                        return AppStringsUz.currentPasswordRequired;
                      }
                      return null;
                    },
                  ),
                ],
                if (_errorText != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  AppAlertBanner(
                    message: _errorText!,
                    tone: AppAlertTone.danger,
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                TactilePress(
                  enabled: _hasChanges && isOnline && !_submitting,
                  child: FilledButton(
                    onPressed: _hasChanges && isOnline && !_submitting
                        ? _submit
                        : null,
                    child: _submitting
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
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
