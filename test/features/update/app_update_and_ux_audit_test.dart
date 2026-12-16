import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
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
  final StreamController<UpdateDownloadEvent> events =
      StreamController<UpdateDownloadEvent>.broadcast();

  int startCalls = 0;
  String? lastUrl;
  String? lastFallbackUrl;
  String? lastFileName;
  int? lastVersionCode;
  UpdateDownloadEvent startResult = const UpdateDownloadEvent(
    stage: BackgroundDownloadStage.downloading,
  );

  @override
  Stream<UpdateDownloadEvent> get downloadEvents => events.stream;

  @override
  Future<UpdateDownloadEvent> getDownloadState() async =>
      const UpdateDownloadEvent.idle();

  @override
  Future<UpdateDownloadEvent> startBackgroundDownload({
    required String url,
    required String fileName,
    required int versionCode,
    String? fallbackUrl,
    String? sha256,
  }) async {
    startCalls++;
    lastUrl = url;
    lastFallbackUrl = fallbackUrl;
    lastFileName = fileName;
    lastVersionCode = versionCode;
    return startResult;
  }

  @override
  Future<void> cancelBackgroundDownload() async {}

  @override
  Future<bool> canRequestPackageInstalls() async => true;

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

    test(
      'a completed background download survives a silent resume check',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'api_base_url': 'https://api.example.com',
        });
        final prefs = await SharedPreferences.getInstance();
        final channel = _FakeAppUpdaterChannel();
        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appUpdaterChannelProvider.overrideWithValue(channel),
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
        addTearDown(channel.events.close);

        final notifier = container.read(updateControllerProvider.notifier);
        await notifier.checkForUpdate();
        final before = container.read(updateControllerProvider).promptNonce;

        channel.events.add(
          const UpdateDownloadEvent(
            stage: BackgroundDownloadStage.completed,
            downloadedBytes: 100,
            totalBytes: 100,
            versionCode: 2,
            path: '/tmp/smart_ombor_v2.apk',
          ),
        );
        await pumpEventQueue();

        final downloaded = container.read(updateControllerProvider);
        expect(downloaded.stage, UpdateDownloadStage.downloaded);
        expect(downloaded.isDownloadedReady, isTrue);
        expect(downloaded.promptNonce, greaterThan(before));

        // Returning to the app must not reset the dialog to "download again".
        await notifier.checkForUpdate(silent: true, forcePrompt: true);
        final resumed = container.read(updateControllerProvider);
        expect(resumed.stage, UpdateDownloadStage.downloaded);
        expect(resumed.downloadPath, '/tmp/smart_ombor_v2.apk');
        expect(resumed.downloadedVersionCode, 2);
        expect(channel.startCalls, 0);
      },
    );

    test(
      'downloadAndInstall prefers the direct url with proxy fallback',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'api_base_url': 'https://api.example.com',
        });
        final prefs = await SharedPreferences.getInstance();
        final channel = _FakeAppUpdaterChannel();
        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appUpdaterChannelProvider.overrideWithValue(channel),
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
                  directDownloadUrl: 'https://cdn.example.com/app-arm64.apk',
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        addTearDown(channel.events.close);

        final notifier = container.read(updateControllerProvider.notifier);
        await notifier.checkForUpdate();
        await notifier.downloadAndInstall();

        expect(channel.startCalls, 1);
        expect(channel.lastUrl, 'https://cdn.example.com/app-arm64.apk');
        expect(
          channel.lastFallbackUrl,
          'https://api.example.com/api/v1/app/update/download/arm64-v8a?version_code=2',
        );
        expect(channel.lastVersionCode, 2);
        expect(
          container.read(updateControllerProvider).stage,
          UpdateDownloadStage.downloading,
        );
      },
    );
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
