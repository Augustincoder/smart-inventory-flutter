import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';

class _MockDio extends Mock implements Dio {}

void main() {
  test('SyncApi.pull auto-paginates cursor responses and deduplicates by id', () async {
    final dio = _MockDio();
    final api = SyncApi(dio);

    when(
      () => dio.get<Map<String, dynamic>>(
        '/api/v1/sync/pull',
        queryParameters: null,
      ),
    ).thenAnswer(
      (_) async => Response<Map<String, dynamic>>(
        requestOptions: RequestOptions(path: '/api/v1/sync/pull'),
        statusCode: 200,
        data: <String, dynamic>{
          'server_time': '2026-12-22T12:00:00Z',
          'snapshot_revision': 10,
          'has_more': true,
          'is_complete': false,
          'next_cursor': 'cur-1',
          'categories': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'cat-1',
              'name': 'Ichimliklar',
              'sort_order': 1,
              'updated_at': '2026-12-22T12:00:00Z',
            },
          ],
          'products': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'prod-1',
              'category_id': 'cat-1',
              'name': 'Coca-Cola 1L (old)',
              'unit_type': 'pcs',
              'package_qty': '1.000',
              'selling_price': '10000.00',
              'min_stock': '5.000',
              'current_stock': '10.000',
              'is_quick_pick': false,
              'version': 1,
              'updated_at': '2026-12-22T12:00:00Z',
            },
          ],
        },
      ),
    );

    when(
      () => dio.get<Map<String, dynamic>>(
        '/api/v1/sync/pull',
        queryParameters: <String, dynamic>{'cursor': 'cur-1'},
      ),
    ).thenAnswer(
      (_) async => Response<Map<String, dynamic>>(
        requestOptions: RequestOptions(path: '/api/v1/sync/pull'),
        statusCode: 200,
        data: <String, dynamic>{
          'server_time': '2026-12-22T12:00:01Z',
          'snapshot_revision': 12,
          'has_more': false,
          'is_complete': true,
          'next_cursor': null,
          'categories': <Map<String, dynamic>>[],
          'products': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'prod-1',
              'category_id': 'cat-1',
              'name': 'Coca-Cola 1L (fresh)',
              'unit_type': 'pcs',
              'package_qty': '1.000',
              'selling_price': '11000.00',
              'min_stock': '5.000',
              'current_stock': '9.000',
              'is_quick_pick': false,
              'version': 2,
              'updated_at': '2026-12-22T12:00:01Z',
            },
            <String, dynamic>{
              'id': 'prod-2',
              'category_id': 'cat-1',
              'name': 'Fanta 1L',
              'unit_type': 'pcs',
              'package_qty': '1.000',
              'selling_price': '11000.00',
              'min_stock': '5.000',
              'current_stock': '4.000',
              'is_quick_pick': false,
              'version': 1,
              'updated_at': '2026-12-22T12:00:01Z',
            },
          ],
        },
      ),
    );

    final result = await api.pull();
    expect(result.isComplete, isTrue);
    expect(result.hasMore, isFalse);
    expect(result.snapshotRevision, 12);
    expect(result.categories, hasLength(1));
    expect(result.products, hasLength(2));
    expect(
      result.products.firstWhere((p) => p.id == 'prod-1').name,
      'Coca-Cola 1L (fresh)',
    );
  });
}
