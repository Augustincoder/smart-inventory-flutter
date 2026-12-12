import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/constants/app_strings_uz.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/app_router.dart';
import 'features/auth/presentation/auth_controller.dart';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startSyncTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(ref.read(updateControllerProvider.notifier).checkOnStartupOnce());
      }
    });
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
      unawaited(ref.read(syncEngineProvider.notifier).syncNow());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startSyncTimer();
      unawaited(ref.read(syncEngineProvider.notifier).syncNow());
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
      }
    });

    ref.listen<UpdateState>(updateControllerProvider, (previous, next) {
      final shouldShow =
          next.hasUpdate &&
          !next.dismissedForSession &&
          !_updateDialogOpen &&
          previous?.availableUpdate?.latestVersionCode !=
              next.availableUpdate?.latestVersionCode;
      if (shouldShow) {
        final navContext = rootNavigatorKey.currentContext;
        if (navContext != null) {
          _updateDialogOpen = true;
          unawaited(
            showAppUpdateDialog(navContext).whenComplete(() {
              _updateDialogOpen = false;
            }),
          );
        }
      }
    });

    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: AppStringsUz.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      routerConfig: router,
    );
  }
}
