import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_inventory_app/core/update/app_updater_channel.dart';
import 'package:smart_inventory_app/data/remote/app_update_api.dart';
import 'package:smart_inventory_app/features/shell/presentation/sync_status_banner.dart';
import 'package:smart_inventory_app/features/update/presentation/update_controller.dart';
import 'package:smart_inventory_app/sync/sync_engine.dart';
import 'package:smart_inventory_app/sync/sync_state.dart';

class _FakeAppUpdateApi extends AppUpdateApi {
  _FakeAppUpdateApi(this.dto) : super(Dio());

  final AppUpdateCheckDto dto;

  @override
  Future<AppUpdateCheckDto> checkUpdate({
    required int currentVersionCode,
    required String abi,
  }) async {
    return dto;
  }
}

class _FakeAppUpdaterChannel extends AppUpdaterChannel {
  @override
  Future<InstalledAppInfo> getAppInfo() async {
    return const InstalledAppInfo(
      versionCode: 1,
      versionName: '1.0.0',
      supportedAbis: ['arm64-v8a'],
    );
  }
}

class _FakeSyncEngine extends SyncEngine {
  _FakeSyncEngine(this._initial);

  final SyncState _initial;

  @override
  SyncState build() => _initial;
}

void main() {
  group('AppUpdateCheckDto & UpdateController', () {
    test('AppUpdateCheckDto.fromJson parses all fields', () {
      final dto = AppUpdateCheckDto.fromJson({
        'update_available': true,
        'force_update': false,
        'latest_version_code': 2,
        'latest_version_name': '1.1.0',
        'min_supported_version_code': 1,
        'release_notes': 'Yangi imkoniyatlar',
        'download_url': '/api/v1/app/update/download/arm64-v8a?version_code=2',
        'sha256': 'deadbeef',
        'file_size_bytes': 28600000,
      });

      expect(dto.updateAvailable, isTrue);
      expect(dto.forceUpdate, isFalse);
      expect(dto.latestVersionCode, 2);
      expect(dto.latestVersionName, '1.1.0');
      expect(
        dto.downloadUrl,
        contains('/api/v1/app/update/download/arm64-v8a'),
      );
      expect(dto.sha256, 'deadbeef');
      expect(dto.fileSizeBytes, 28600000);
    });

    test(
      'UpdateController sets availableUpdate and respects dismissForSession',
      () async {
        final container = ProviderContainer(
          overrides: [
            appUpdaterChannelProvider.overrideWithValue(
              _FakeAppUpdaterChannel(),
            ),
            appUpdateApiProvider.overrideWithValue(
              _FakeAppUpdateApi(
                const AppUpdateCheckDto(
                  updateAvailable: true,
                  forceUpdate: false,
                  latestVersionCode: 2,
                  latestVersionName: '1.1.0',
                  minSupportedVersionCode: 1,
                  releaseNotes: 'Fix',
                  downloadUrl:
                      '/api/v1/app/update/download/arm64-v8a?version_code=2',
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(updateControllerProvider.notifier)
            .checkForUpdate();
        final state1 = container.read(updateControllerProvider);
        expect(state1.hasUpdate, isTrue);
        expect(state1.dismissedForSession, isFalse);

        container.read(updateControllerProvider.notifier).dismissForSession();
        expect(
          container.read(updateControllerProvider).dismissedForSession,
          isTrue,
        );
      },
    );

    test('forcePrompt re-prompts on resume even after dismissal', () async {
      final container = ProviderContainer(
        overrides: [
          appUpdaterChannelProvider.overrideWithValue(_FakeAppUpdaterChannel()),
          appUpdateApiProvider.overrideWithValue(
            _FakeAppUpdateApi(
              const AppUpdateCheckDto(
                updateAvailable: true,
                forceUpdate: false,
                latestVersionCode: 2,
                latestVersionName: '1.1.0',
                minSupportedVersionCode: 1,
                releaseNotes: 'Fix',
                downloadUrl:
                    '/api/v1/app/update/download/arm64-v8a?version_code=2',
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(updateControllerProvider.notifier);
      await notifier.checkForUpdate();
      final firstNonce = container.read(updateControllerProvider).promptNonce;
      expect(firstNonce, greaterThan(0));

      notifier.dismissForSession();
      expect(
        container.read(updateControllerProvider).dismissedForSession,
        isTrue,
      );

      await notifier.checkForUpdate(silent: true, forcePrompt: true);
      final state = container.read(updateControllerProvider);
      expect(state.dismissedForSession, isFalse);
      expect(state.promptNonce, firstNonce + 1);
    });
  });

  group('SyncStatusBanner visibility', () {
    testWidgets('hides completely when online with 0 pending and 0 failed', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            syncEngineProvider.overrideWith(
              () => _FakeSyncEngine(
                const SyncState(
                  isOnline: true,
                  phase: SyncPhase.idle,
                  pendingCount: 0,
                  failedCount: 0,
                ),
              ),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: SyncStatusBanner())),
        ),
      );

      expect(find.byType(InkWell), findsNothing);
    });

    testWidgets('shows banner when offline', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            syncEngineProvider.overrideWith(
              () => _FakeSyncEngine(
                const SyncState(
                  isOnline: false,
                  phase: SyncPhase.offline,
                  pendingCount: 2,
                  failedCount: 0,
                ),
              ),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: SyncStatusBanner())),
        ),
      );

      expect(find.textContaining('Internet yo\'q'), findsOneWidget);
    });

    testWidgets('shows amber unstable-internet banner when online', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            syncEngineProvider.overrideWith(
              () => _FakeSyncEngine(
                const SyncState(
                  isOnline: true,
                  phase: SyncPhase.idle,
                  isConnectionUnstable: true,
                ),
              ),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: SyncStatusBanner())),
        ),
      );

      expect(find.textContaining('nostabil'), findsOneWidget);
    });
  });
}
