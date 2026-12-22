import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/constants/app_strings_uz.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/app_router.dart';
import 'features/auth/presentation/auth_controller.dart';
import 'features/pos/presentation/pos_controller.dart';
import 'features/update/presentation/update_controller.dart';
import 'features/update/presentation/update_dialog.dart';
import 'sync/sync_engine.dart';

class SmartInventoryApp extends ConsumerStatefulWidget {
  const SmartInventoryApp({super.key});

  @override
  ConsumerState<SmartInventoryApp> createState() => _SmartInventoryAppState();
}

class _SmartInventoryAppState extends ConsumerState<SmartInventoryApp>
    with WidgetsBindingObserver {
  Timer? _syncTimer;
  bool _updateDialogOpen = false;
  int _lastPromptNonce = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startSyncTimer();
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _startSyncTimer() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      unawaited(
        ref.read(syncEngineProvider.notifier).syncNow(respectBackoff: true),
      );
    });
  }

  void _checkUpdateOnEntry() {
    if (ref.read(authControllerProvider).status != AuthStatus.authenticated) {
      return;
    }
    // Restores any background DownloadManager download first, then checks the
    // backend so the update dialog can reflect "downloaded" after a restart.
    unawaited(ref.read(updateControllerProvider.notifier).checkOnEntry());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startSyncTimer();
      unawaited(ref.read(syncEngineProvider.notifier).syncNow());
      // Ask again on every return to the app, even if "Keyinroq" was pressed.
      _checkUpdateOnEntry();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _syncTimer?.cancel();
      _syncTimer = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authControllerProvider, (previous, next) {
      if (previous?.status != AuthStatus.authenticated &&
          next.status == AuthStatus.authenticated) {
        unawaited(ref.read(syncEngineProvider.notifier).syncNow());
        _checkUpdateOnEntry();
      }
    });

    ref.listen<UpdateState>(updateControllerProvider, (previous, next) {
      if (!next.hasUpdate) return;
      if (next.promptNonce == _lastPromptNonce) return;
      if (_updateDialogOpen) return;

      final isForced = next.availableUpdate?.forceUpdate == true;
      if (!isForced) {
        if (next.dismissedForSession) return;
        // Never interrupt active checkout, non-empty cart, or live barcode scanning (UPD-01).
        final posState = ref.read(posControllerProvider);
        final scannerActive = ref.read(posScannerActiveProvider);
        if (posState.items.isNotEmpty ||
            posState.isCheckingOut ||
            scannerActive) {
          return;
        }
      }

      final navContext = rootNavigatorKey.currentContext;
      if (navContext == null) return;
      _lastPromptNonce = next.promptNonce;
      _updateDialogOpen = true;
      unawaited(
        showAppUpdateDialog(navContext).whenComplete(() {
          _updateDialogOpen = false;
        }),
      );
    });

    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: AppStringsUz.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      locale: const Locale('uz'),
      supportedLocales: const [
        Locale('uz'),
        Locale('ru'),
        Locale('en'),
      ],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: router,
    );
  }
}
