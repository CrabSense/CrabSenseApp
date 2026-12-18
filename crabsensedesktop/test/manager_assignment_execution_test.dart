import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/models/auth_models.dart';
import '../lib/screens/harvest/harvest_assignment_page.dart';
import '../lib/services/cloud_api_client.dart';
import '../lib/services/harvest_assignment_service.dart';

void main() {
  const farm = FarmSummary(id: 'area-test', code: 'T', name: 'Khu kiểm thử');
  const session = AuthSession(
    token: 'test',
    user: AuthUser(
        id: 'manager',
        email: '',
        displayName: 'Quản lý A',
        role: UserRoles.farmManager),
    farms: [farm],
    selectedFarm: farm,
    isOrgAdmin: false,
  );

  setUp(
      () => dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost:5080'));

  {
    testWidgets('Manager tiếp nhận từ Staff', (tester) async {
      tester.view.physicalSize = const Size(1120, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var managerAssigned = false;
      var status = 'Assigned';
      var processed = false;
      var takeOvers = 0;
      final writes = <String>[];
      Map<String, Object?> detail() => {
            'id': 'task',
            'assignmentCode': 'HA-KIEM-THU',
            'farmingAreaId': farm.id,
            'status': status,
            'assignedByUserId': 'manager',
            'assignedByName': 'Quản lý A',
            'assignedToUserId': managerAssigned ? 'manager' : 'staff',
            'assignedToName': managerAssigned ? 'Quản lý A' : 'Nhân viên B',
            'assignedToRole': managerAssigned ? 'FarmManager' : 'FarmStaff',
            'lines': [
              {
                'id': 'line',
                'crabId': 'crab',
                'crabCode': 'CRAB-TEST',
                'boxCode': 'BOX-TEST',
                'status': status == 'Completed' ? 'Harvested' : status,
                if (processed) 'outcome': 'Harvested',
                if (processed) 'pendingWeightGram': 92,
              }
            ],
            if (status == 'Completed')
              'workflowAudit': [
                {
                  'action': 'completed',
                  'actorId': 'manager',
                  'actorName': 'Quản lý A'
                }
              ],
          };
      http.Response reply(Object data,
              {int statusCode = 200, String? message}) =>
          http.Response(
              jsonEncode({
                'success': statusCode == 200,
                'data': data,
                'message': message
              }),
              statusCode,
              headers: {'content-type': 'application/json; charset=utf-8'});
      final api = CloudApiClient(client: MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'POST') {
          final body = jsonDecode(request.body) as Map;
          switch (path) {
            case '/api/harvest-assignments/task/take-over':
              expect(body['reason'], 'Staff vắng mặt');
              if (++takeOvers == 1) {
                return reply({},
                    statusCode: 409, message: 'Nhiệm vụ vừa thay đổi.');
              }
              managerAssigned = true;
              writes.add('take-over');
            case '/api/harvest-assignments/task/accept':
              expect(managerAssigned, isTrue);
              status = 'InProgress';
              writes.add('accept');
            case '/api/harvest-assignments/task/results':
              final line = (body['lines'] as List).single as Map;
              expect(line, containsPair('assignmentLineId', 'line'));
              expect(line, containsPair('isSoftshell', false));
              expect(line, containsPair('sizeConfigVersion', 1));
              processed = true;
              writes.add('results');
            case '/api/harvest-assignments/task/complete':
              expect(processed, isTrue);
              status = 'Completed';
              writes.add('complete');
            default:
              fail('Unexpected POST $path');
          }
          return reply(detail());
        }
        if (path == '/api/ai/detections/detection/image') {
          return http.Response.bytes(
              base64Decode(
                'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAALSURBVBhXY2AAAgAABQABqtXIUQAAAABJRU5ErkJggg==',
              ),
              200);
        }
        return reply(switch (path) {
          '/api/harvest-assignments/task' => detail(),
          '/api/farms/area-test/harvest-size-config' => {'version': 1},
          '/api/harvest-assignments/ai-candidates' when !managerAssigned => [
              {
                'crabId': 'crab',
                'crabCode': 'CRAB-TEST',
                'boxCode': 'BOX-TEST',
                'boxId': 'box',
                'detectionId': 'detection',
                'detectionType': 'molt'
              },
            ],
          _ => <Object>[],
        });
      }));
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
        body: HarvestAssignmentPage(
          service: HarvestAssignmentService(session: session, api: api),
          areaId: farm.id,
          areaLabel: farm.name,
          initialTargetId: 'task',
          isManager: true,
        ),
      )));
      await tester.pumpAndSettle();
      expect(find.text('Tự thực hiện'), findsNothing);

      Future<void> tap(String label) async {
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      {
        await tap('Tiếp nhận để tự thực hiện');
        await tap('Tiếp nhận để tự thực hiện');
        expect(find.text('Nhập lý do tiếp nhận.'), findsOneWidget);
        await tester.enterText(
            find.byType(TextFormField).last, 'Staff vắng mặt');
        await tester.pumpAndSettle();
        expect(find.text('Nhập lý do tiếp nhận.'), findsNothing);
        await tap('Tiếp nhận để tự thực hiện');
        expect(find.text('Nhiệm vụ vừa thay đổi.'), findsOneWidget);
        await tap('Tải lại nhiệm vụ');
        await tap('Tiếp nhận để tự thực hiện');
        await tester.enterText(
            find.byType(TextFormField).last, 'Staff vắng mặt');
        await tap('Tiếp nhận để tự thực hiện');
      }
      expect(find.text('Manager thực hiện: Quản lý A'), findsOneWidget);
      await tap('Bắt đầu');
      await tap('Bắt đầu nhiệm vụ');
      await tap('Xử lý');
      for (final dimension in {
        'Khối lượng (g)': '92',
        'Chiều dài mai (mm)': '75',
        'Chiều rộng mai (mm)': '72'
      }.entries) {
        await tester.enterText(
            find.widgetWithText(TextFormField, dimension.key), dimension.value);
      }
      await tap('Lưu kết quả');
      await tap('Hoàn tất nhiệm vụ');
      await tap('Hoàn tất nhiệm vụ');
      expect(writes, ['take-over', 'accept', 'results', 'complete']);
      expect(find.text('Người xử lý: Quản lý A'), findsNWidgets(2));
    });
  }
}
