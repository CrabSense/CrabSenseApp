import 'dart:io';
import 'package:drift/native.dart';
import 'package:crabsensemobile/core/database/database.dart' as db;
import 'package:crabsensemobile/features/operation_logs/data/operation_outbox.dart';
import 'package:crabsensemobile/features/harvest/data/harvest_store.dart';

import 'package:crabsensemobile/core/constants/api_constants.dart';
import 'package:crabsensemobile/core/errors/failures.dart';
import 'package:crabsensemobile/core/network/api_client.dart';
import 'package:crabsensemobile/features/authentication/data/datasources/auth_local_data_source.dart';
import 'package:crabsensemobile/features/harvest/data/datasources/harvest_remote_data_source.dart';
import 'package:crabsensemobile/features/harvest/data/models/harvest_model.dart';
import 'package:crabsensemobile/features/harvest/domain/entities/harvest.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';

/// Chỉ cần thoả interface — test override `safePost` nên không có call nào lọt xuống.
class _StubAuthLocal implements AuthLocalDataSource {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeApiClient extends ApiClient {
  _FakeApiClient({this.failUpload = false})
    : super(
        logger: Logger(level: Level.off),
        authLocalDataSource: _StubAuthLocal(),
      );

  final bool failUpload;
  final List<({String path, Object? data})> requests = [];

  @override
  Future<({Response<T> data, Failure? failure})> safePost<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    requests.add((path: path, data: data));

    // Phiếu tạo trước để BE sinh mã HAR-xxx.
    if (path == ApiConstants.recordHarvest) {
      return (
        data: Response<T>(
          requestOptions: RequestOptions(path: path),
          data:
              <String, dynamic>{
                    'success': true,
                    'data': {'id': 'voucher-1', 'voucherCode': 'HAR-012'},
                  }
                  as T,
        ),
        failure: null,
      );
    }

    if (failUpload) {
      return (
        data: Response<T>(requestOptions: RequestOptions(path: path)),
        failure: const ServerFailure('drive down'),
      );
    }

    return (
      data: Response<T>(
        requestOptions: RequestOptions(path: path),
        data:
            <String, dynamic>{
                  'success': true,
                  'data': [
                    {'url': 'https://drive.example/uploaded.jpg'},
                  ],
                }
                as T,
      ),
      failure: null,
    );
  }
}

HarvestModel _model(List<String> photoUrls) => HarvestModel(
  id: 'harvest-1',
  boxId: 'BOX-0049',
  farmId: 'area',
  totalWeight: 0.24,
  crabCount: 1,
  qualityGrade: QualityGrade.gradeA,
  harvestDate: DateTime.utc(2026, 10, 26, 4, 45),
  operatorId: 'op-1',
  operatorName: 'Chu trai',
  photoUrls: photoUrls,
  crabId: '41f22184-b496-4cfa-8c7a-062be7e2b269',
  carapaceLengthMm: 72.5,
  carapaceWidthMm: 61.2,
  moltConfirmed: true,
);

void main() {
  late HarvestStore store;
  setUp(() {
    final database = db.AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    store = HarvestStore(
      database,
      OperationOutbox(database, () async => (owner: 'op-1', areas: ['area'])),
    );
  });
  test(
    'same filenames do not overwrite evidence and one failed upload does not block the next',
    () async {
      final dir = Directory.systemTemp.createTempSync('harvest_retry_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final paths = <String>[];
      for (final i in [1, 2]) {
        final file = File('${dir.path}/$i/crab.jpg')
          ..createSync(recursive: true)
          ..writeAsBytesSync([i]);
        paths.add(file.path);
      }
      await store.enqueue('op-1', 'area', 'voucher-1', paths);
      final sent = await store.retry((id, name, bytes) async {
        if (bytes.first == 1) throw Exception('offline');
        return 'https://example.org/2';
      });
      expect(sent['voucher-1'], ['https://example.org/2']);
      expect(await store.pending('voucher-1', 'op-1'), isTrue);
      final retried = await store.retry(
        (id, name, bytes) async => 'https://example.org/${bytes.first}',
      );
      expect(retried['voucher-1'], ['https://example.org/1']);
      expect(await store.pending('voucher-1', 'op-1'), isFalse);
    },
  );

  test('cache scoped by owner and area', () async {
    await store.save([_model([])]);
    expect(await store.cached(area: 'area'), hasLength(1));
    expect(await store.cached(area: 'different'), isEmpty);
    final other = HarvestStore(
      store.database,
      OperationOutbox(
        store.database,
        () async => (owner: 'other', areas: ['area']),
      ),
    );
    expect(await other.cached(), isEmpty);
  });

  test('voucher maps weight size and box from the actual line', () {
    final record = HarvestModel.fromJson({
      'lines': [
        {'grade': 'XXL', 'boxId': 'box'},
      ],
    });
    expect(record.qualityGrade.toCode(), 'XXL');
    expect(record.boxId, 'box');
  });

  test('summary preserves kilograms and quantity from API', () {
    final summary = HarvestSummaryModel.fromJson({
      'farmingAreaId': 'area',
      'totalWeightKg': 1.25,
      'totalQuantity': 5,
    });
    expect(summary.totalWeight, 1.25);
    expect(summary.totalCrabCount, 5);
  });

  group('recordHarvest — ảnh thu hoạch', () {
    test('ảnh đã là URL công khai thì gửi thẳng, không upload lại', () async {
      final api = _FakeApiClient();
      final dataSource = HarvestRemoteDataSourceImpl(
        apiClient: api,
        store: store,
        logger: Logger(level: Level.off),
      );
      const url = 'https://drive.google.com/uc?export=view&id=ABC';

      await dataSource.recordHarvest(_model([url]));

      expect(api.requests.map((r) => r.path), [ApiConstants.recordHarvest]);
      final body = api.requests.single.data as Map<String, dynamic>;
      expect(body['photoUrls'], [url]);
      final line = (body['lines'] as List).single as Map<String, dynamic>;
      expect(line['photoUrls'], [url]);
      expect(line['carapaceLengthMm'], 72.5);
      expect(line['carapaceWidthMm'], 61.2);
      expect(line['moltConfirmed'], isTrue);
      expect(line['isSoftshell'], isFalse);
      await dataSource.recordHarvest(_model([url]).copyWith(isSoftshell: true));
      final next = api.requests.last.data as Map<String, dynamic>;
      expect((next['lines'] as List).single['isSoftshell'], isTrue);
    });

    test(
      'ảnh local được upload SAU khi phiếu có id, vào thư mục phiếu',
      () async {
        final dir = Directory.systemTemp.createTempSync('harvest_photo_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final file = File('${dir.path}/IMG_001.jpg')
          ..writeAsBytesSync([1, 2, 3]);

        final api = _FakeApiClient();
        final dataSource = HarvestRemoteDataSourceImpl(
          apiClient: api,
          store: store,
          logger: Logger(level: Level.off),
        );

        final saved = await dataSource.recordHarvest(_model([file.path]));

        expect(api.requests.first.path, ApiConstants.recordHarvest);
        expect(
          api.requests.last.path,
          ApiConstants.harvestVoucherImages('voucher-1'),
        );

        // Path local không được gửi lên BE (sẽ bị lưu thành photoUrls rác).
        final body = api.requests.first.data as Map<String, dynamic>;
        expect(body['photoUrls'], isNull);

        expect(saved.photoUrls, ['https://drive.example/uploaded.jpg']);
        expect(saved.isSynced, isTrue);
      },
    );

    test('upload ảnh lỗi vẫn giữ phiếu và ảnh local, không ném lỗi', () async {
      final dir = Directory.systemTemp.createTempSync('harvest_photo_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/IMG_002.jpg')..writeAsBytesSync([1, 2, 3]);

      final api = _FakeApiClient(failUpload: true);
      final dataSource = HarvestRemoteDataSourceImpl(
        apiClient: api,
        store: store,
        logger: Logger(level: Level.off),
      );

      final saved = await dataSource.recordHarvest(_model([file.path]));

      expect(api.requests.first.path, ApiConstants.recordHarvest);
      expect(saved.id, 'voucher-1');
      expect(saved.isSynced, isFalse);
      expect(await store.pending(saved.id, 'op-1'), isTrue);
      await file.delete();
      final retry = _FakeApiClient();
      await HarvestRemoteDataSourceImpl(
        apiClient: retry,
        store: store,
        logger: Logger(level: Level.off),
      ).retryPhotos();
      expect(
        retry.requests.single.path,
        ApiConstants.harvestVoucherImages(saved.id),
      );
      expect(await store.pending(saved.id, 'op-1'), isFalse);
    });
  });
}
