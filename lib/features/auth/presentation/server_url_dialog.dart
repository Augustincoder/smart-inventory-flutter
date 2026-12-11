import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../data/remote/auth_api.dart';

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

  Future<void> _saveAndCheck({bool closeOnSuccess = false}) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isChecking = true;
      _statusMessage = null;
    });

    try {
      await ref.read(apiBaseUrlProvider.notifier).setUrl(_urlController.text);
      if (closeOnSuccess) {
        if (mounted) Navigator.of(context).pop();
        return;
      }

      final ok = await ref.read(authApiProvider).checkHealth();
      if (!mounted) return;
      setState(() {
        _statusSuccess = ok;
        _statusMessage =
            ok
                ? AppStringsUz.connectionSuccess
                : AppStringsUz.connectionFailed;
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

  Future<void> _resetToDefault() async {
    await ref.read(apiBaseUrlProvider.notifier).resetToDefault();
    if (!mounted) return;
    _urlController.text = ref.read(apiBaseUrlProvider);
    setState(() {
      _statusMessage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(AppStringsUz.serverSettings),
      content: Form(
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
            Row(
              children: [
                TextButton(
                  onPressed: _isChecking ? null : _resetToDefault,
                  child: const Text(AppStringsUz.resetToDefault),
                ),
                const Spacer(),
                OutlinedButton(
                  onPressed: _isChecking ? null : () => _saveAndCheck(),
                  child:
                      _isChecking
                          ? const SizedBox(
                            width: 18,
                            height: 18,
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
                  color: _statusSuccess ? Colors.green.shade700 : Colors.red,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isChecking ? null : () => Navigator.of(context).pop(),
          child: const Text(AppStringsUz.cancel),
        ),
        FilledButton(
          onPressed:
              _isChecking ? null : () => _saveAndCheck(closeOnSuccess: true),
          child: const Text(AppStringsUz.save),
        ),
      ],
    );
  }
}
