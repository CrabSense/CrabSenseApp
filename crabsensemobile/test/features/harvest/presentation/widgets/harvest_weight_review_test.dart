import 'package:crabsensemobile/core/di/injection.dart';
import 'package:crabsensemobile/core/network/api_client.dart';
import 'package:crabsensemobile/features/harvest/presentation/widgets/harvest_weight_review.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _WeightApi extends Fake implements ApiClient {
  final requests = <Map>[];

  @override
  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    expect(path, '/harvest-weight-reviews/check');
    final request = data as Map;
    requests.add(request);
    final reweighed = request['reweighedGram'];
    return Response<T>(
      requestOptions: RequestOptions(path: path),
      data:
          {
                'success': true,
                'data': {
                  'status': reweighed == null ? 'Reweigh' : 'Pending',
                  'weightGram': reweighed ?? request['weightGram'],
                  'referenceWeightGram': 200,
                },
              }
              as T,
    );
  }
}

void main() {
  for (final lineId in [null, 'assignment-line']) {
    testWidgets('Staff reweighs and sends a note (line: $lineId)', (
      tester,
    ) async {
      final api = _WeightApi();
      sl.registerSingleton<ApiClient>(api);
      addTearDown(() => sl.unregister<ApiClient>());
      HarvestWeightResult? outcome;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  outcome = await checkHarvestWeight(
                    context,
                    crabId: 'crab',
                    areaId: 'area',
                    grams: 11,
                    assignmentLineId: lineId,
                  );
                },
                child: const Text('Lưu kết quả'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Lưu kết quả'));
      await tester.pumpAndSettle();
      expect(find.text('Cân lại cua'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, '130');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gửi Manager duyệt'));
      await tester.pumpAndSettle();
      expect(find.text('Cần ghi chú khi vẫn vượt ngưỡng.'), findsOneWidget);
      expect(api.requests, hasLength(1));
      final noteField = find.byType(TextFormField).last;
      await tester.enterText(noteField, '   ');
      await tester.pumpAndSettle();
      expect(find.text('Cần ghi chú khi vẫn vượt ngưỡng.'), findsOneWidget);

      await tester.enterText(noteField, 'Mất càng');
      await tester.pumpAndSettle();
      expect(find.text('Cần ghi chú khi vẫn vượt ngưỡng.'), findsNothing);
      expect(api.requests, hasLength(1));
      await tester.tap(find.text('Gửi Manager duyệt'));
      await tester.pumpAndSettle();
      expect(api.requests, hasLength(2));
      expect(api.requests.last['assignmentLineId'], lineId);
      expect(api.requests.last['reweighedGram'], 130);
      expect(api.requests.last['note'], 'Mất càng');
      expect(outcome?.ready, isFalse);
      expect(outcome?.grams, 130);
    });
  }
}
