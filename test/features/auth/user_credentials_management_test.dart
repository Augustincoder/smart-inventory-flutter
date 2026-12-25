import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/constants/app_strings_uz.dart';
import 'package:smart_inventory_app/core/network/api_exception.dart';
import 'package:smart_inventory_app/core/security/token_storage.dart';
import 'package:smart_inventory_app/core/theme/app_theme.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/auth_api.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/auth/presentation/users_management_screen.dart';
import 'package:smart_inventory_app/sync/connectivity_watcher.dart';

class _MockDio extends Mock implements Dio {}

class _MockAuthApi extends Mock implements AuthApi {}

class _MockSyncApi extends Mock implements SyncApi {}

class _FakeOnlineConnectivity implements ConnectivityWatcher {
  _FakeOnlineConnectivity(this.online);

  final bool online;

  @override
  Future<bool> isOnline() async => online;

  @override
  Stream<bool> get onOnlineChanged => const Stream<bool>.empty();
}

class _FakeTokenStorage implements TokenStorage {
  _FakeTokenStorage(this._session);

  TokenResponseModel? _session;

  @override
  Future<void> clearAll() async => _session = null;

  @override
  Future<String?> getAccessToken() async => _session?.accessToken;

  @override
  Future<UserModel?> getCachedUser() async => _session?.user;

  @override
  Future<String?> getRefreshToken() async => _session?.refreshToken;

  @override
  Future<void> saveSession(TokenResponseModel session) async =>
      _session = session;
}

void _set360dpPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

UserModel _user({
  required String id,
  required String username,
  required String fullName,
  required UserRole role,
  bool isActive = true,
}) {
  final now = DateTime.utc(2026, 12, 18);
  return UserModel(
    id: id,
    username: username,
    fullName: fullName,
    role: role,
    isActive: isActive,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  setUpAll(() {
    registerFallbackValue(UserRole.cashier);
  });

  group('AuthApi.updateUser & ApiException localization', () {
    test('serializes username, password, current_password and parses rotated tokens', () async {
      final dio = _MockDio();
      when(
        () => dio.patch<Map<String, dynamic>>(
          '/api/v1/users/owner-1',
          data: any(named: 'data'),
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: '/api/v1/users/owner-1'),
          statusCode: 200,
          data: <String, dynamic>{
            'id': 'owner-1',
            'username': 'owner_new',
            'full_name': 'Ega Yangi',
            'role': 'owner',
            'is_active': true,
            'created_at': '2026-12-18T00:00:00Z',
            'updated_at': '2026-12-18T01:00:00Z',
            'access_token': 'new-access-jwt',
            'refresh_token': 'new-refresh-jwt',
            'token_type': 'bearer',
            'expires_in': 1800,
          },
        ),
      );

      final api = AuthApi(dio);
      final res = await api.updateUser(
        'owner-1',
        username: '  Owner_New ',
        password: 'NewPassword9',
        currentPassword: 'OldPassword1',
      );

      expect(res.user.username, 'owner_new');
      expect(res.refreshedSession, isNotNull);
      expect(res.refreshedSession!.accessToken, 'new-access-jwt');
      expect(res.refreshedSession!.refreshToken, 'new-refresh-jwt');

      final captured = verify(
        () => dio.patch<Map<String, dynamic>>(
          '/api/v1/users/owner-1',
          data: captureAny(named: 'data'),
        ),
      ).captured.single as Map<String, dynamic>;
      expect(captured['username'], 'owner_new');
      expect(captured['password'], 'NewPassword9');
      expect(captured['current_password'], 'OldPassword1');
    });

    test('maps credential backend error codes to Uzbek messages', () {
      const codes = <String, String>{
        'USERNAME_ALREADY_EXISTS': AppStringsUz.usernameAlreadyExists,
        'CURRENT_PASSWORD_REQUIRED': AppStringsUz.currentPasswordRequired,
        'INVALID_CURRENT_PASSWORD': AppStringsUz.invalidCurrentPassword,
        'PASSWORD_UNCHANGED': AppStringsUz.passwordUnchanged,
        'CANNOT_DEACTIVATE_SELF': AppStringsUz.cannotDeactivateSelf,
        'CANNOT_DEMOTE_SELF': AppStringsUz.cannotDemoteSelf,
        'TOKEN_REVOKED': AppStringsUz.tokenRevokedNotice,
      };
      for (final entry in codes.entries) {
        final err = ApiException.fromDioException(
          DioException(
            requestOptions: RequestOptions(path: '/api/v1/users/1'),
            response: Response<Map<String, dynamic>>(
              requestOptions: RequestOptions(path: '/api/v1/users/1'),
              statusCode: 400,
              data: <String, dynamic>{
                'error': <String, dynamic>{
                  'code': entry.key,
                  'message': 'raw server message',
                },
              },
            ),
          ),
        );
        expect(err.message, entry.value);
      }
    });
  });

  group('AuthController.syncUpdatedSelfUser', () {
    late AppDatabase db;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'device_id': 'android-creds-test',
      });
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('rotates tokens and updates AuthState + TokenStorage', () async {
      final initialOwner = _user(
        id: 'owner-1',
        username: 'owner_old',
        fullName: 'Ega',
        role: UserRole.owner,
      );
      final tokenStorage = _FakeTokenStorage(
        TokenResponseModel(
          accessToken: 'old-access',
          refreshToken: 'old-refresh',
          tokenType: 'bearer',
          expiresIn: 1800,
          user: initialOwner,
        ),
      );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStorageProvider.overrideWithValue(tokenStorage),
          appDatabaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      container.read(authControllerProvider);
      await Future<void>.delayed(Duration.zero);

      final updatedOwner = _user(
        id: 'owner-1',
        username: 'owner_new',
        fullName: 'Ega Yangi',
        role: UserRole.owner,
      );
      final newSession = TokenResponseModel(
        accessToken: 'fresh-access',
        refreshToken: 'fresh-refresh',
        tokenType: 'bearer',
        expiresIn: 1800,
        user: updatedOwner,
      );

      await container
          .read(authControllerProvider.notifier)
          .syncUpdatedSelfUser(updatedOwner, refreshedSession: newSession);

      expect(container.read(authControllerProvider).user?.username, 'owner_new');
      expect(await tokenStorage.getAccessToken(), 'fresh-access');
      expect(await tokenStorage.getRefreshToken(), 'fresh-refresh');
      expect((await tokenStorage.getCachedUser())?.username, 'owner_new');
    });
  });

  group('UsersManagementScreen & EditUserCredentialsSheet (360dp)', () {
    late AppDatabase db;
    late SharedPreferences prefs;
    var dbClosed = false;

    setUp(() async {
      dbClosed = false;
      SharedPreferences.setMockInitialValues(<String, Object>{
        'device_id': 'android-users-ui-test',
      });
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      if (!dbClosed) {
        await db.close();
      }
    });

    Future<void> disposeTreeAndCloseDb(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() async {
        await db.close();
        dbClosed = true;
      });
    }

    testWidgets(
      'owner self edit requires current_password, handles wrong password inline, and rotates session on success',
      (tester) async {
        _set360dpPhoneViewport(tester);

        final owner = _user(
          id: 'owner-1',
          username: 'owner_main',
          fullName: 'Store Owner',
          role: UserRole.owner,
        );
        final cashier = _user(
          id: 'cashier-1',
          username: 'kassa1',
          fullName: 'Ali Sotuvchi',
          role: UserRole.cashier,
        );
        final tokenStorage = _FakeTokenStorage(
          TokenResponseModel(
            accessToken: 'old-access',
            refreshToken: 'old-refresh',
            tokenType: 'bearer',
            expiresIn: 1800,
            user: owner,
          ),
        );

        final mockAuthApi = _MockAuthApi();
        var currentOwner = owner;
        when(() => mockAuthApi.listUsers()).thenAnswer(
          (_) async => [currentOwner, cashier],
        );
        when(
          () => mockAuthApi.updateUser(
            'owner-1',
            username: any(named: 'username'),
            fullName: any(named: 'fullName'),
            password: any(named: 'password'),
            currentPassword: 'wrong',
          ),
        ).thenThrow(
          const ApiException(
            statusCode: 400,
            code: 'INVALID_CURRENT_PASSWORD',
            message: AppStringsUz.invalidCurrentPassword,
          ),
        );

        final rotatedOwner = _user(
          id: 'owner-1',
          username: 'owner_v2',
          fullName: 'Store Owner',
          role: UserRole.owner,
        );
        when(
          () => mockAuthApi.updateUser(
            'owner-1',
            username: 'owner_v2',
            fullName: any(named: 'fullName'),
            password: 'NewPassword7',
            currentPassword: 'OldPassword1',
          ),
        ).thenAnswer((_) async {
          currentOwner = rotatedOwner;
          return UserUpdateResult(
            user: rotatedOwner,
            refreshedSession: TokenResponseModel(
              accessToken: 'rotated-access',
              refreshToken: 'rotated-refresh',
              tokenType: 'bearer',
              expiresIn: 1800,
              user: rotatedOwner,
            ),
          );
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              tokenStorageProvider.overrideWithValue(tokenStorage),
              appDatabaseProvider.overrideWithValue(db),
              authApiProvider.overrideWithValue(mockAuthApi),
              syncApiProvider.overrideWithValue(_MockSyncApi()),
              connectivityWatcherProvider.overrideWithValue(
                _FakeOnlineConnectivity(true),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(body: UsersManagementScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Siz'), findsOneWidget);
        await tester.tap(find.text('Store Owner'));
        await tester.pumpAndSettle();

        // Initially Joriy parol is hidden
        expect(find.text('Joriy parol *'), findsNothing);

        // Change username -> Joriy parol appears
        await tester.enterText(
          find.widgetWithText(TextFormField, AppStringsUz.usernameLabel),
          'owner_v2',
        );
        await tester.pump();
        expect(find.text('Joriy parol *'), findsOneWidget);

        // Enable password change
        await tester.tap(find.text('Yangi parol o\'rnatish'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Yangi parol'),
          'NewPassword7',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Yangi parolni tasdiqlang'),
          'Mismatch1',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Joriy parol *'),
          'wrong',
        );

        final saveBtn = find.widgetWithText(FilledButton, AppStringsUz.save);
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pump();
        expect(find.text('Parollar mos kelmadi'), findsOneWidget);

        // Fix confirm password -> submit with wrong current password -> inline error
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Yangi parolni tasdiqlang'),
          'NewPassword7',
        );
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
        expect(find.text(AppStringsUz.invalidCurrentPassword), findsOneWidget);

        // Enter correct current password -> succeeds and rotates tokens
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Joriy parol *'),
          'OldPassword1',
        );
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(await tokenStorage.getAccessToken(), 'rotated-access');
        expect(find.textContaining('@owner_v2'), findsOneWidget);

        await disposeTreeAndCloseDb(tester);
      },
    );

    testWidgets(
      'owner edits cashier username/password without current_password and validates duplicate username',
      (tester) async {
        _set360dpPhoneViewport(tester);

        final owner = _user(
          id: 'owner-1',
          username: 'owner_main',
          fullName: 'Store Owner',
          role: UserRole.owner,
        );
        final cashier = _user(
          id: 'cashier-1',
          username: 'kassa1',
          fullName: 'Ali Sotuvchi',
          role: UserRole.cashier,
        );
        final tokenStorage = _FakeTokenStorage(
          TokenResponseModel(
            accessToken: 'owner-access',
            refreshToken: 'owner-refresh',
            tokenType: 'bearer',
            expiresIn: 1800,
            user: owner,
          ),
        );

        final mockAuthApi = _MockAuthApi();
        var currentCashier = cashier;
        when(() => mockAuthApi.listUsers()).thenAnswer(
          (_) async => [owner, currentCashier],
        );
        when(
          () => mockAuthApi.updateUser(
            'cashier-1',
            username: 'kassa_pro',
            fullName: null,
            password: 'CashierPass9',
            currentPassword: null,
          ),
        ).thenAnswer((_) async {
          currentCashier = _user(
            id: 'cashier-1',
            username: 'kassa_pro',
            fullName: 'Ali Sotuvchi',
            role: UserRole.cashier,
          );
          return UserUpdateResult(user: currentCashier);
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              tokenStorageProvider.overrideWithValue(tokenStorage),
              appDatabaseProvider.overrideWithValue(db),
              authApiProvider.overrideWithValue(mockAuthApi),
              syncApiProvider.overrideWithValue(_MockSyncApi()),
              connectivityWatcherProvider.overrideWithValue(
                _FakeOnlineConnectivity(true),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(body: UsersManagementScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Ali Sotuvchi'));
        await tester.pumpAndSettle();

        // Duplicate username against owner_main is caught client-side
        await tester.enterText(
          find.widgetWithText(TextFormField, AppStringsUz.usernameLabel),
          'owner_main',
        );
        await tester.tap(find.text('Yangi parol o\'rnatish'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Yangi parol'),
          'CashierPass9',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Yangi parolni tasdiqlang'),
          'CashierPass9',
        );

        // Never asks for current_password when editing cashier
        expect(find.text('Joriy parol *'), findsNothing);

        final saveBtn = find.widgetWithText(FilledButton, AppStringsUz.save);
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pump();
        expect(find.text(AppStringsUz.usernameAlreadyExists), findsOneWidget);

        // Enter unique username -> saves cleanly
        await tester.enterText(
          find.widgetWithText(TextFormField, AppStringsUz.usernameLabel),
          'kassa_pro',
        );
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(find.textContaining('@kassa_pro'), findsOneWidget);

        await disposeTreeAndCloseDb(tester);
      },
    );
  });
}
