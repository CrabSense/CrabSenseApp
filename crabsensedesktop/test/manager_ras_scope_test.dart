import 'dart:async';
import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../lib/models/auth_models.dart';
import '../lib/models/ras_flow.dart';
import '../lib/services/ras_flow_service.dart';

void main() {
  const a = FarmSummary(id: 'area-a', code: 'A', name: 'A');
  const b = FarmSummary(id: 'area-b', code: 'B', name: 'B');
  const session = AuthSession(token: 'test',
    user: AuthUser(id: 'manager', email: '', displayName: 'Manager', role: UserRoles.farmManager),
    farms: [a, b], selectedFarm: a, isOrgAdmin: false);
  setUp(() => dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost:5080'));

  http.Response diagram(String area, {bool disabled = false, String? status, bool? on = false}) =>
    http.Response(jsonEncode({'success':true,'data':{
      'areaId':area,'areaCode':area,'areaName':area,'hardwareControlDisabled':disabled,
      'nodes':[{'id':'relay-a','nodeCode':'pump','displayLabel':'Pump','hasRelay':true,
        'isOnline':true,'isOn':on,'relayDeviceId':'controller-a','relayChannel':'1',
        'lastReportedAt':'2026-11-24T07:00:00Z','commandStatus':status,'desiredIsOn':true}]
    }}),200);

  test('all-area snapshots are read-only and restricted to assigned areas', () async {
    final requests = <String>[];
    final svc = RasFlowService(
      session: session.copyWith(allAreasSelected: true),
      client: MockClient((request) async {
        requests.add(request.method + ' ' + request.url.path);
        return diagram(request.url.path.contains('area-a') ? 'area-a' : 'area-b');
      }),
    );
    addTearDown(svc.dispose);
    expect((await svc.readAreaDiagram('area-a')).areaId, 'area-a');
    expect((await svc.readAreaDiagram('area-b')).areaId, 'area-b');
    expect(svc.diagram, isNull);
    await expectLater(svc.readAreaDiagram('other'), throwsStateError);
    expect(await svc.sendCommand(areaId: 'area-a', nodeId: 'relay-a', command: 'on'), isFalse);
    expect(requests, hasLength(2));
    expect(requests.every((r) => r.startsWith('GET ')), isTrue);
  });

  test('snapshot rejects a response for another area', () async {
    final svc = RasFlowService(session: session,
      client: MockClient((_) async => diagram('area-b')));
    addTearDown(svc.dispose);
    await expectLater(svc.readAreaDiagram('area-a'), throwsStateError);
  });

  test('old response cannot overwrite new selected area', () async {
    final old = Completer<http.Response>();
    final client = MockClient((request) async {
      if (request.url.path.contains('/area-a/')) return old.future;
      return diagram('area-b');
    });
    final svc = RasFlowService(session:session,client:client);
    addTearDown(svc.dispose);
    final request = svc.loadDiagram('area-a');
    svc.updateSession(session.copyWith(selectedFarm:b));
    await svc.loadDiagram('area-b');
    old.complete(diagram('area-a'));
    await request;
    expect(svc.diagram?.areaId, 'area-b');
  });

  test('disabled hardware and cross-area command do not hit command endpoint', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      return diagram('area-a',disabled:true);
    });
    final svc = RasFlowService(session:session,client:client);
    addTearDown(svc.dispose);
    await svc.loadDiagram('area-a');
    expect(svc.canOperate,isFalse);
    expect(await svc.sendCommand(areaId:'area-a',nodeId:'relay-a',command:'on'),isFalse);
    expect(await svc.sendCommand(areaId:'area-b',nodeId:'relay-a',command:'on'),isFalse);
  });

  test('pending command is not a physical acknowledgement and prevents duplicate command', () async {
    var posts = 0;
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        posts++;
        expect(jsonDecode(request.body)['command'],'on');
        return diagram('area-a',status:'pending',on:false);
      }
      return diagram('area-a');
    });
    final svc = RasFlowService(session:session,client:client);
    addTearDown(svc.dispose);
    await svc.loadDiagram('area-a');
    expect(await svc.sendCommand(areaId:'area-a',nodeId:'relay-a',command:'on'),isTrue);
    final node = svc.diagram!.nodes.single;
    expect(node.observedOn,isFalse);
    expect(node.desiredIsOn,isTrue);
    expect(node.commandPending,isTrue);
    expect(await svc.sendCommand(areaId:'area-a',nodeId:'relay-a',command:'on'),isFalse);
    expect(posts,1);
  });

  test('unknown or unreported hardware observation is not OFF', () {
    final node = RasFlowNodeLive.fromJson({'id':'n','nodeCode':'pump',
      'displayLabel':'Pump','hasRelay':true,'isOnline':true,'isOn':false});
    expect(node.observedOn,isNull);
    expect(node.runLabel,'Chưa xác nhận');
    final pending = RasFlowNodeLive.fromJson({'id':'n','nodeCode':'pump',
      'displayLabel':'Pump','hasRelay':true,'commandStatus':'awaiting_report'});
    expect(pending.commandPending,isTrue);
  });

  test('live power uses the selected controller even when sensor codes keep old names', () async {
    final now = DateTime.now().toUtc().toIso8601String();
    final client = MockClient((request) async {
      if (request.url.path == '/api/iot/live') {
        return http.Response(jsonEncode({'success': true, 'data': [
          {'deviceId': 'board-1', 'sensorCode': 'old_float_1', 'latestValue': 1,
            'latestMeasuredAt': now},
          {'deviceId': 'board-1', 'sensorCode': 'old_meter_v', 'latestValue': 231.7,
            'latestMeasuredAt': now},
          {'deviceId': 'another-board', 'sensorCode': 'float_1', 'latestValue': 0,
            'latestMeasuredAt': now},
        ]}), 200);
      }
      return http.Response(jsonEncode({'success': true, 'data': {
        'areaId': 'area-a', 'areaCode': 'A', 'areaName': 'A',
        'controllerDeviceId': 'board-1', 'nodes': [],
      }}), 200);
    });
    final svc = RasFlowService(session: session, client: client);
    addTearDown(svc.dispose);
    svc.startLiveRefresh('area-a');
    await svc.loadDiagram('area-a');
    await svc.refreshPower();
    expect(svc.power['float_1']?.value, 1);
    expect(svc.power['meter_v']?.value, 231.7);
  });

  test('switching controller clears old float readings before the next response', () async {
    final now = DateTime.now().toUtc().toIso8601String();
    var selected = 'board-1';
    var holdNextLive = false;
    final nextLive = Completer<http.Response>();
    http.Response live() => http.Response(jsonEncode({'success': true, 'data': [
      {'deviceId': 'board-1', 'sensorCode': 'float_1', 'latestValue': 0,
        'latestMeasuredAt': now},
      {'deviceId': 'board-2', 'sensorCode': 'float_1', 'latestValue': 1,
        'latestMeasuredAt': now},
    ]}), 200);
    final svc = RasFlowService(session: session, client: MockClient((request) async {
      if (request.url.path == '/api/iot/live') {
        if (holdNextLive) return await nextLive.future;
        return live();
      }
      if (request.url.path.endsWith('/controllers')) {
        return http.Response(jsonEncode({'success': true, 'data': [
          {'id': selected, 'inputs': [
            {'id': 'input-$selected', 'code': 'IN-01', 'channel': 1,
              'reportedOn': false},
          ]},
        ]}), 200);
      }
      return http.Response(jsonEncode({'success': true, 'data': {
        'areaId': 'area-a', 'areaCode': 'A', 'areaName': 'A',
        'controllerDeviceId': selected, 'nodes': [],
      }}), 200);
    }));
    addTearDown(svc.dispose);
    svc.startLiveRefresh('area-a');
    await svc.loadDiagram('area-a');
    await svc.refreshPower();
    expect(svc.power['float_1']?.value, 0);

    selected = 'board-2';
    holdNextLive = true;
    await svc.loadDiagram('area-a');
    expect(svc.power.hasData, isFalse);
    expect(svc.inputStates['input-board-2']?.reportedOn, isNull);
    holdNextLive = false;
    nextLive.complete(live());
    await svc.refreshPower();
    expect(svc.power['float_1']?.value, 1);
    expect(svc.inputStates['input-board-2']?.reportedOn, isTrue);
  });

  test('manager sees tank floats and sends a command to the mapped equipment', () async {
    final now = DateTime.now().toUtc().toIso8601String();
    final posts = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        expect(request.url.path, '/api/areas/area-a/ras-flow/equipment/equipment-1/command');
        posts.add(Map<String, dynamic>.from(jsonDecode(request.body)));
        return http.Response(jsonEncode({'success': true, 'data': {}}), 200);
      }
      if (request.url.path.endsWith('/equipment-status')) {
        return http.Response(jsonEncode({'success': true, 'data': {'equipment': [
          {'equipmentId': 'equipment-1', 'state': 'off', 'control': 'ready',
            'portId': 'output-1', 'controllerDeviceId': 'board-1',
            'configVersion': 2, 'channel': 1},
        ]}}), 200);
      }
      if (request.url.path.endsWith('/controllers')) {
        return http.Response(jsonEncode({'success': true, 'data': [
          {'id': 'board-1', 'inputs': [
            {'id': 'input-1', 'code': 'FLOAT-1', 'channel': 1,
              'reportedOn': true, 'lastReportedAt': now},
          ]},
        ]}), 200);
      }
      return http.Response(jsonEncode({'success': true, 'data': {
        'areaId': 'area-a', 'areaCode': 'A', 'areaName': 'A',
        'waterSystemId': 'system-1', 'controllerDeviceId': 'board-1',
        'nodes': [{'id': 'tank-1', 'nodeCode': 'source', 'displayLabel': 'Be nguon',
          'hasRelay': false, 'bottomFloatPortId': 'input-1',
          'equipment': [{'id': 'equipment-1', 'name': 'Bom nguon', 'code': 'PUMP-1',
            'controlPortId': 'output-1', 'controllerDeviceId': 'board-1'}]}],
      }}), 200);
    });
    final svc = RasFlowService(session: session, client: client);
    addTearDown(svc.dispose);
    await svc.loadDiagram('area-a');
    expect(svc.diagram, isNotNull, reason: svc.error);
    expect(svc.diagram!.nodes.single.equipment.single.name, 'Bom nguon');
    expect(svc.equipmentStates['equipment-1']?.state, 'off');
    expect(svc.inputStates['input-1']?.reportedOn, isTrue);
    expect(await svc.sendEquipmentCommand(areaId: 'area-a',
      equipment: svc.diagram!.nodes.single.equipment.single, command: 'on'), isTrue);
    expect(posts.single['portId'], 'output-1');
    expect(posts.single['waterSystemId'], 'system-1');
  });
}
