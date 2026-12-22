import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_inventory_app/core/update/app_updater_channel.dart';
import 'package:smart_inventory_app/core/utils/search_normalizer.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/app_update_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/pos/domain/pos_models.dart';
import 'package:smart_inventory_app/features/pos/presentation/pos_controller.dart';
import 'package:smart_inventory_app/features/scanner/domain/barcode_debouncer.dart';
import 'package:smart_inventory_app/features/scanner/domain/barcode_payload.dart';
import 'package:smart_inventory_app/features/update/presentation/update_controller.dart';

class _FakeUpdateApi extends AppUpdateApi {
  _FakeUpdateApi(this.dto) : super(Dio());

  final AppUpdateCheckDto dto;

  @override
  Future<AppUpdateCheckDto> checkUpdate({
    required int currentVersionCode,
    required String abi,
  }) async => dto;
}

class _FakeUpdaterChannel extends AppUpdaterChannel {
  @override
  Stream<UpdateDownloadEvent> get downloadEvents => const Stream.empty();

  @override
  Future<UpdateDownloadEvent> getDownloadState() async =>
      const UpdateDownloadEvent.idle();

  @override
  Future<InstalledAppInfo> getAppInfo() async => const InstalledAppInfo(
        versionCode: 10,
        versionName: '2.0.0',
        supportedAbis: ['arm64-v8a'],
      );
}

class _FakeAuthedController extends AuthController {
  @override
  AuthState build() {
    final now = DateTime.utc(2026, 1, 1);
    return AuthState(
      status: AuthStatus.authenticated,
      user: UserModel(
        id: 'u1',
        username: 'owner',
        fullName: 'Egasi',
        role: UserRole.owner,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }
}

void main() {
  group('MEM-03: SyncDao SQL GROUP BY outbox counts', () {
    test('accurately aggregates pending and failed counts', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final now = DateTime.now().toUtc();
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              eventId: 'e1',
              eventType: 'sale',
              payloadJson: '{}',
              occurredAt: now,
              createdAt: now,
            ),
          );
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              eventId: 'e2',
              eventType: 'receipt',
              payloadJson: '{}',
              occurredAt: now,
              createdAt: now,
            ),
          );
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              eventId: 'e3',
              eventType: 'write_off',
              payloadJson: '{}',
              occurredAt: now,
              createdAt: now,
            ),
          );
      await db.syncDao.markEventFailed(
        'e3',
        errorCode: 'ERR',
        errorMessage: 'Fail',
      );

      final counts = await db.syncDao.watchOutboxCounts().first;
      expect(counts.pending, 2);
      expect(counts.failed, 1);
    });
  });

  group('PERF-01: CartSummary memoization', () {
    test('computes totals, unique counts, and negative stock once', () {
      final now = DateTime.now().toUtc();
      final prodA = LocalProduct(
        id: 'a',
        name: 'Olma',
        unitType: 'kg',
        packageQty: Decimal.one,
        sellingPrice: Decimal.parse('10000.00'),
        minStock: Decimal.one,
        serverStock: Decimal.parse('1.000'),
        isQuickPick: false,
        version: 1,
        updatedAt: now,
      );
      final prodB = LocalProduct(
        id: 'b',
        name: 'Non',
        unitType: 'pcs',
        packageQty: Decimal.one,
        sellingPrice: Decimal.parse('5000.00'),
        minStock: Decimal.one,
        serverStock: Decimal.parse('10.000'),
        isQuickPick: false,
        version: 1,
        updatedAt: now,
      );

      final summary = CartSummary.fromItems([
        CartItem(
          lineKey: '1',
          product: prodA,
          effectiveStock: prodA.serverStock,
          quantity: Decimal.parse('1.000'),
          unitPrice: prodA.sellingPrice,
          lineTotal: Decimal.parse('10000.00'),
          enteredByPrice: false,
        ),
        CartItem(
          lineKey: '2',
          product: prodA,
          effectiveStock: prodA.serverStock,
          quantity: Decimal.parse('0.500'),
          unitPrice: prodA.sellingPrice,
          lineTotal: Decimal.parse('5000.00'),
          enteredByPrice: true,
        ),
        CartItem(
          lineKey: '3',
          product: prodB,
          effectiveStock: prodB.serverStock,
          quantity: Decimal.parse('2.000'),
          unitPrice: prodB.sellingPrice,
          lineTotal: Decimal.parse('10000.00'),
          enteredByPrice: false,
        ),
      ]);

      expect(summary.totalAmount, Decimal.parse('25000.00'));
      expect(summary.totalLineCount, 3);
      expect(summary.uniqueProductCount, 2);
      expect(summary.hasNegativeStock, isTrue);
      expect(summary.negativeStockProductIds, {'a'});
      expect(summary.negativeStockProductNames, ['Olma']);
    });
  });

  group('PERF-02: SearchNormalizer & ProductDao Uzbek apostrophe matching', () {
    test('matches all Uzbek apostrophe variants', () async {
      expect(SearchNormalizer.matches("O'simlik yog'i", 'o‘simlik'), isTrue);
      expect(SearchNormalizer.matches('O‘simlik yog‘i', 'oʻsimlik'), isTrue);
      expect(SearchNormalizer.matches('Yog`', "yog'"), isTrue);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'p-oil',
          name: 'O‘simlik yog‘i 1L',
          unitType: 'pcs',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('22000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.fromInt(5),
          updatedAt: DateTime.now().toUtc(),
        ),
      ]);

      final found = await db.productDao
          .searchActiveProducts("o'simlik")
          .first;
      expect(found, hasLength(1));
      expect(found.first.product.id, 'p-oil');
    });
  });

  group('SCAN-01 & SCAN-04: BarcodeDebouncer frame exit & QR safety', () {
    test('requireFrameExit blocks continuous re-scan until code leaves frame', () {
      var now = DateTime.utc(2026, 1, 1, 10, 0, 0);
      final debouncer = BarcodeDebouncer(
        cooldown: const Duration(milliseconds: 1500),
        requireFrameExit: true,
        clock: () => now,
      );

      expect(debouncer.shouldAccept('4780012345678'), isTrue);

      // Even after cooldown elapses, still visible in frame -> blocked.
      now = now.add(const Duration(seconds: 5));
      debouncer.observeFrame({'4780012345678'});
      expect(debouncer.shouldAccept('4780012345678'), isFalse);

      // Leaves frame -> allowed on next appearance.
      debouncer.observeFrame(<String>{});
      expect(debouncer.shouldAccept('4780012345678'), isTrue);
    });

    test('allowQr accepts short URL but rejects JSON, multiline, and >64 chars', () {
      final ok = BarcodePayload.selectFromCandidates(const [
        BarcodeCandidate(raw: 'https://t.me/smart_ombor', is1D: false),
      ], allowQr: true);
      expect(ok.acceptedCode, 'https://t.me/smart_ombor');

      final jsonRejected = BarcodePayload.selectFromCandidates(const [
        BarcodeCandidate(raw: '{"id":1,"name":"test"}', is1D: false),
      ], allowQr: true);
      expect(jsonRejected.acceptedCode, isNull);
      expect(jsonRejected.rejectionHint, isNotNull);

      final multilineRejected = BarcodePayload.selectFromCandidates(const [
        BarcodeCandidate(raw: 'line1\nline2', is1D: false),
      ], allowQr: true);
      expect(multilineRejected.acceptedCode, isNull);

      final longRejected = BarcodePayload.selectFromCandidates([
        BarcodeCandidate(raw: 'a' * 65, is1D: false),
      ], allowQr: true);
      expect(longRejected.acceptedCode, isNull);
    });
  });

  group('UPD-01 & UPD-02: UpdateState defaults and non-nagging checkOnEntry', () {
    test('UpdateState has no hardcoded version default', () {
      const state = UpdateState();
      expect(state.installedVersionName, isEmpty);
      expect(state.installedVersionCode, 0);
    });

    test('checkOnEntry respects dismissedForSession', () async {
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith(_FakeAuthedController.new),
          appUpdaterChannelProvider.overrideWithValue(_FakeUpdaterChannel()),
          appUpdateApiProvider.overrideWithValue(
            _FakeUpdateApi(
              const AppUpdateCheckDto(
                updateAvailable: true,
                forceUpdate: false,
                latestVersionCode: 11,
                latestVersionName: '2.1.0',
                minSupportedVersionCode: 1,
                releaseNotes: 'Update',
                downloadUrl: '/dl',
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(updateControllerProvider.notifier);
      await notifier.checkOnEntry();
      final firstNonce = container.read(updateControllerProvider).promptNonce;
      expect(firstNonce, greaterThan(0));

      notifier.dismissForSession();
      await notifier.checkOnEntry();
      final afterResume = container.read(updateControllerProvider);
      expect(afterResume.dismissedForSession, isTrue);
      expect(afterResume.promptNonce, firstNonce);
    });
  });
}
