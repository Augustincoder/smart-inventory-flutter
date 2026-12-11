import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/security/token_storage.dart';
import '../../../data/local/app_database.dart';
import '../../../data/remote/auth_api.dart';
import '../domain/user_model.dart';

enum AuthStatus { loading, unauthenticated, authenticated }

class AuthState {
  const AuthState({
    required this.status,
    this.user,
    this.isSubmitting = false,
    this.sessionExpired = false,
    this.errorMessage,
  });

  const AuthState.loading() : this(status: AuthStatus.loading);

  const AuthState.unauthenticated({
    bool sessionExpired = false,
    String? errorMessage,
  }) : this(
         status: AuthStatus.unauthenticated,
         sessionExpired: sessionExpired,
         errorMessage: errorMessage,
       );

  const AuthState.authenticated(UserModel user)
    : this(status: AuthStatus.authenticated, user: user);

  final AuthStatus status;
  final UserModel? user;
  final bool isSubmitting;
  final bool sessionExpired;
  final String? errorMessage;

  AuthState copyWith({
    AuthStatus? status,
    UserModel? user,
    bool? isSubmitting,
    bool? sessionExpired,
    String? errorMessage,
    bool clearError = false,
  }) {
    return AuthState(
      status: status ?? this.status,
      user: user ?? this.user,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      sessionExpired: sessionExpired ?? this.sessionExpired,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

sealed class LogoutResult {
  const LogoutResult();
}

class LogoutSuccess extends LogoutResult {
  const LogoutSuccess();
}

class LogoutBlockedUnsynced extends LogoutResult {
  const LogoutBlockedUnsynced(this.unsyncedCount);

  final int unsyncedCount;
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);

/// Manages authentication lifecycle, offline session restore, and Logout Guard.
class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() {
    unawaited(_restoreSession());
    return const AuthState.loading();
  }

  Future<void> _restoreSession() async {
    final tokenStorage = ref.read(tokenStorageProvider);
    try {
      final accessToken = await tokenStorage.getAccessToken();
      final cachedUser = await tokenStorage.getCachedUser();
      if (!ref.mounted) return;

      if (accessToken != null &&
          accessToken.isNotEmpty &&
          cachedUser != null) {
        state = AuthState.authenticated(cachedUser);
      } else {
        state = const AuthState.unauthenticated();
      }
    } catch (_) {
      try {
        await tokenStorage.clearAll();
      } catch (_) {}
      if (!ref.mounted) return;
      state = const AuthState.unauthenticated();
    }
  }

  Future<bool> login({
    required String username,
    required String password,
  }) async {
    state = state.copyWith(isSubmitting: true, clearError: true);

    try {
      final authApi = ref.read(authApiProvider);
      final tokenStorage = ref.read(tokenStorageProvider);
      final db = ref.read(appDatabaseProvider);

      final session = await authApi.login(
        username: username,
        password: password,
      );
      if (!ref.mounted) return false;

      // Prevent cross-user data/cost_price leaks when logging in after session expiry.
      final prevUserId = await db.syncDao.getMeta('current_user_id');
      if (prevUserId != null && prevUserId != session.user.id) {
        final unsynced = await db.syncDao.getUnsyncedCount();
        if (unsynced > 0) {
          if (!ref.mounted) return false;
          state = AuthState.unauthenticated(
            errorMessage:
                'Boshqa foydalanuvchining $unsynced ta sinxronlanmagan hodisasi bor. '
                'Avval o\'sha akkaunt bilan kirib sinxronlang.',
          );
          return false;
        }
        await db.clearAllTables();
      }

      await tokenStorage.saveSession(session);
      await db.syncDao.setMeta('current_user_id', session.user.id);
      await db.syncDao.setMeta('current_user_role', session.user.role.value);
      if (!ref.mounted) return false;

      state = AuthState.authenticated(session.user);
      return true;
    } on ApiException catch (e) {
      if (!ref.mounted) return false;
      state = AuthState.unauthenticated(errorMessage: e.message);
      return false;
    } catch (_) {
      if (!ref.mounted) return false;
      state = const AuthState.unauthenticated(
        errorMessage: AppStringsUz.unknownError,
      );
      return false;
    }
  }

  /// Checks `sync_outbox` before logging out.
  ///
  /// Blocks logout if unsynced events exist, unless [force] is `true` AND the
  /// current user is an `owner`.
  Future<LogoutResult> logout({bool force = false}) async {
    final db = ref.read(appDatabaseProvider);
    final tokenStorage = ref.read(tokenStorageProvider);

    final unsyncedCount = await db.syncDao.getUnsyncedCount();
    final isOwner = state.user?.role == UserRole.owner;

    if (unsyncedCount > 0 && !(force && isOwner)) {
      return LogoutBlockedUnsynced(unsyncedCount);
    }

    await tokenStorage.clearAll();
    await db.clearAllTables();
    state = const AuthState.unauthenticated();
    return const LogoutSuccess();
  }

  /// Called when refresh token fails/expires.
  /// Clears JWT tokens ONLY — never deletes `sync_outbox` or Drift tables!
  Future<void> onSessionExpired() async {
    final tokenStorage = ref.read(tokenStorageProvider);
    await tokenStorage.clearAll();
    state = const AuthState.unauthenticated(sessionExpired: true);
  }
}
