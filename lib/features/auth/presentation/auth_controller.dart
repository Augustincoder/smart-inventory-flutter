import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/constants/app_strings_uz.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/offline_cache.dart';
import '../../../core/security/token_storage.dart';
import '../../../data/local/app_database.dart';
import '../../../data/remote/auth_api.dart';
import '../domain/user_model.dart';

enum AuthStatus { loading, unauthenticated, authenticated }

enum SessionTrustState {
  onlineAuthenticated,
  offlineAuthorized,
  offlineGraceExpired,
  sessionRevoked,
  sessionLocked,
}

class AuthState {
  const AuthState({
    required this.status,
    this.trustState = SessionTrustState.onlineAuthenticated,
    this.user,
    this.isSubmitting = false,
    this.sessionExpired = false,
    this.errorMessage,
  });

  const AuthState.loading()
    : this(
        status: AuthStatus.loading,
        trustState: SessionTrustState.onlineAuthenticated,
      );

  const AuthState.unauthenticated({
    SessionTrustState trustState = SessionTrustState.sessionRevoked,
    bool sessionExpired = false,
    String? errorMessage,
  }) : this(
         status: AuthStatus.unauthenticated,
         trustState: trustState,
         sessionExpired: sessionExpired,
         errorMessage: errorMessage,
       );

  const AuthState.authenticated(
    UserModel user, {
    SessionTrustState trustState = SessionTrustState.onlineAuthenticated,
  }) : this(
         status: AuthStatus.authenticated,
         trustState: trustState,
         user: user,
       );

  final AuthStatus status;
  final SessionTrustState trustState;
  final UserModel? user;
  final bool isSubmitting;
  final bool sessionExpired;
  final String? errorMessage;

  AuthState copyWith({
    AuthStatus? status,
    SessionTrustState? trustState,
    UserModel? user,
    bool? isSubmitting,
    bool? sessionExpired,
    String? errorMessage,
    bool clearError = false,
  }) {
    return AuthState(
      status: status ?? this.status,
      trustState: trustState ?? this.trustState,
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
  static const Duration offlineGracePeriod = Duration(days: 7);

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
        if (!cachedUser.isActive) {
          await tokenStorage.clearAll();
          if (!ref.mounted) return;
          state = const AuthState.unauthenticated(
            sessionExpired: true,
            trustState: SessionTrustState.sessionRevoked,
          );
          return;
        }

        var trustState = SessionTrustState.offlineAuthorized;
        try {
          final db = ref.read(appDatabaseProvider);
          final rawLastAuth = await db.syncDao.getMeta('last_online_auth_at');
          if (rawLastAuth != null && rawLastAuth.isNotEmpty) {
            final lastAuthAt = DateTime.tryParse(rawLastAuth)?.toUtc();
            if (lastAuthAt != null &&
                DateTime.now().toUtc().difference(lastAuthAt) >
                    offlineGracePeriod) {
              trustState = SessionTrustState.offlineGraceExpired;
            }
          }
        } catch (_) {
          // Isolated tests without DB override keep offlineAuthorized default.
        }
        if (!ref.mounted) return;
        state = AuthState.authenticated(cachedUser, trustState: trustState);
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

  Future<void> _clearOfflineHttpCache() async {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await OfflineCacheInterceptor.clearAll(prefs);
    } catch (_) {
      // Isolated tests that do not override sharedPreferencesProvider skip cleanly.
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

      // Prevent cross-user data/cost_price leaks when logging in after session
      // expiry, role downgrade, or a stray in-flight pull after logout.
      final prevUserId = await db.syncDao.getMeta('current_user_id');
      final prevRole = await db.syncDao.getMeta('current_user_role');
      final userChanged = prevUserId != null && prevUserId != session.user.id;
      final roleChanged = prevRole != null && prevRole != session.user.role.value;
      if (userChanged) {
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
        await _clearOfflineHttpCache();
      } else if (prevUserId == null || roleChanged) {
        final unsynced = await db.syncDao.getUnsyncedCount();
        if (unsynced == 0) {
          await db.clearAllTables();
        }
        await _clearOfflineHttpCache();
      }

      await tokenStorage.saveSession(session);
      await db.syncDao.setMeta('current_user_id', session.user.id);
      await db.syncDao.setMeta('current_user_role', session.user.role.value);
      await db.syncDao.setMeta(
        'last_online_auth_at',
        DateTime.now().toUtc().toIso8601String(),
      );
      try {
        await db.syncDao.setMeta(
          'current_server_origin',
          ref.read(apiBaseUrlProvider),
        );
      } catch (_) {}
      if (!ref.mounted) return false;

      state = AuthState.authenticated(
        session.user,
        trustState: SessionTrustState.onlineAuthenticated,
      );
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

    // Flip auth state first so any in-flight SyncEngine pull/push aborts before writing.
    state = const AuthState.unauthenticated();
    await tokenStorage.clearAll();
    await db.clearAllTables();
    await _clearOfflineHttpCache();
    return const LogoutSuccess();
  }

  /// Synchronizes updated self profile/username and optional rotated tokens
  /// after an owner updates their own account.
  Future<void> syncUpdatedSelfUser(
    UserModel updatedUser, {
    TokenResponseModel? refreshedSession,
  }) async {
    final current = state.user;
    if (current == null || current.id != updatedUser.id) return;

    final tokenStorage = ref.read(tokenStorageProvider);
    if (refreshedSession != null) {
      await tokenStorage.saveSession(refreshedSession);
      if (!ref.mounted) return;
      state = AuthState.authenticated(refreshedSession.user);
      return;
    }

    final accessToken = await tokenStorage.getAccessToken();
    final refreshToken = await tokenStorage.getRefreshToken();
    if (accessToken != null &&
        accessToken.isNotEmpty &&
        refreshToken != null &&
        refreshToken.isNotEmpty) {
      await tokenStorage.saveSession(
        TokenResponseModel(
          accessToken: accessToken,
          refreshToken: refreshToken,
          tokenType: 'bearer',
          expiresIn: 1800,
          user: updatedUser,
        ),
      );
    }
    if (!ref.mounted) return;
    state = AuthState.authenticated(updatedUser);
  }

  /// Locks the active session by clearing JWT tokens while preserving all
  /// unsynced local operations in `sync_outbox` and Drift tables (`AUTH-02`).
  Future<void> lockSession() async {
    final tokenStorage = ref.read(tokenStorageProvider);
    state = const AuthState.unauthenticated(
      trustState: SessionTrustState.sessionLocked,
    );
    await tokenStorage.clearAll();
  }

  /// Called when refresh token fails/expires.
  /// Clears JWT tokens ONLY — never deletes `sync_outbox` or Drift tables!
  Future<void> onSessionExpired() async {
    final tokenStorage = ref.read(tokenStorageProvider);
    await tokenStorage.clearAll();
    state = const AuthState.unauthenticated(
      sessionExpired: true,
      trustState: SessionTrustState.sessionRevoked,
    );
  }
}
