import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../data/local/app_database.dart';
import '../../../data/remote/auth_api.dart';
import 'auth_controller.dart';

class ServerUrlDialog extends ConsumerStatefulWidget {
  const ServerUrlDialog({super.key});

  @override
  ConsumerState<ServerUrlDialog> createState() => _ServerUrlDialogState();
}

class _ServerUrlDialogState extends ConsumerState<ServerUrlDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _urlController;
  bool _isChecking = false;
  String? _statusMessage;
  bool _statusSuccess = false;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(
      text: ref.read(apiBaseUrlProvider),
    );
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  /// Tests connectivity WITHOUT persisting the candidate URL (`SEC-01`).
  Future<void> _checkOnly() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isChecking = true;
      _statusMessage = null;
    });

    try {
      final candidate = ApiBaseUrlNotifier.normalizeUrl(_urlController.text);
      final ok = await ref.read(authApiProvider).checkHealthAtUrl(candidate);
      if (!mounted) return;
      setState(() {
        _statusSuccess = ok;
        _statusMessage =
            ok ? AppStringsUz.connectionSuccess : AppStringsUz.connectionFailed;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _statusSuccess = false;
        _statusMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _statusSuccess = false;
        _statusMessage = AppStringsUz.connectionFailed;
      });
    } finally {
      if (mounted) {
        setState(() => _isChecking = false);
      }
    }
  }

  Future<void> _applyUrlChange(String targetUrl) async {
    final normalizedTarget = ApiBaseUrlNotifier.normalizeUrl(targetUrl);
    final currentUrl = ApiBaseUrlNotifier.normalizeUrl(
      ref.read(apiBaseUrlProvider),
    );

    if (normalizedTarget == currentUrl) {
      if (mounted) Navigator.of(context).pop();
      return;
    }

    setState(() {
      _isChecking = true;
      _statusMessage = null;
    });

    try {
      final db = ref.read(appDatabaseProvider);
      final unsynced = await db.syncDao.getUnsyncedCount();
      if (unsynced > 0) {
        if (!mounted) return;
        setState(() {
          _statusSuccess = false;
          _statusMessage =
              '$unsynced ta sinxronlanmagan amal bor — serverni almashtirishdan oldin sinxronlang';
        });
        return;
      }

      // Close the active session cleanly before switching backend origin.
      final authStatus = ref.read(authControllerProvider).status;
      if (authStatus == AuthStatus.authenticated) {
        await ref.read(authControllerProvider.notifier).logout();
      }

      await ref.read(apiBaseUrlProvider.notifier).setUrl(normalizedTarget);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _statusSuccess = false;
        _statusMessage = AppStringsUz.connectionFailed;
      });
    } finally {
      if (mounted) {
        setState(() => _isChecking = false);
      }
    }
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    await _applyUrlChange(_urlController.text);
  }

  Future<void> _resetToDefault() async {
    setState(() {
      _urlController.text = ApiBaseUrlNotifier.normalizeUrl(
        AppConfig.defaultApiBaseUrl,
      );
      _statusMessage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(AppStringsUz.serverSettings),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _urlController,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: AppStringsUz.serverUrlLabel,
                  hintText: 'https://...',
                ),
                validator: (value) {
                  if (value == null || !ApiBaseUrlNotifier.isValidUrl(value)) {
                    return AppStringsUz.serverUrlInvalid;
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton(
                    onPressed: _isChecking ? null : _resetToDefault,
                    child: const Text(AppStringsUz.resetToDefault),
                  ),
                  OutlinedButton(
                    onPressed: _isChecking ? null : _checkOnly,
                    child: _isChecking
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text(AppStringsUz.checkConnection),
                  ),
                ],
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  _statusMessage!,
                  style: TextStyle(
                    color: _statusSuccess
                        ? AppColors.emeraldInk
                        : AppColors.crimson,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isChecking ? null : () => Navigator.of(context).pop(),
          child: const Text(AppStringsUz.cancel),
        ),
        FilledButton(
          onPressed: _isChecking ? null : _save,
          child: const Text(AppStringsUz.save),
        ),
      ],
    );
  }
}
