import 'dart:convert';

import 'package:flutter/material.dart';

import 'crab_box.dart';

class RasEquipmentLive {
  const RasEquipmentLive({required this.id, required this.name, required this.code, required this.type,
    this.controlPortId, this.controllerDeviceId, this.controlConfigVersion});
  final String id;
  final String name;
  final String code;
  final String type;
  bool get isPassiveValve => const {'INLET_VALVE', 'DRAIN_VALVE', 'VALVE'}.contains(type.toUpperCase());
  final String? controlPortId;
  final String? controllerDeviceId;
  final int? controlConfigVersion;

  factory RasEquipmentLive.fromJson(Map<String, dynamic> json) => RasEquipmentLive(
    id: '${json['id'] ?? json['Id'] ?? ''}',
    name: '${json['name'] ?? json['Name'] ?? ''}',
    code: '${json['code'] ?? json['Code'] ?? ''}',
    type: '${json['type'] ?? json['Type'] ?? ''}',
    controlPortId: (json['controlPortId'] ?? json['ControlPortId'])?.toString(),
    controllerDeviceId: (json['controllerDeviceId'] ?? json['ControllerDeviceId'])?.toString(),
    controlConfigVersion: (json['controlConfigVersion'] ?? json['ControlConfigVersion'] as num?)?.toInt(),
  );
}

class RasEquipmentState {
  const RasEquipmentState({required this.equipmentId, required this.state, required this.control,
    this.portId, this.controllerDeviceId, this.configVersion, this.channel});
  final String equipmentId;
  final String state;
  final String control;
  final String? portId;
  final String? controllerDeviceId;
  final int? configVersion;
  final int? channel;

  factory RasEquipmentState.fromJson(Map<String, dynamic> json) => RasEquipmentState(
    equipmentId: '${json['equipmentId'] ?? json['EquipmentId'] ?? ''}',
    state: '${json['state'] ?? json['State'] ?? 'unknown'}',
    control: '${json['control'] ?? json['Control'] ?? 'unavailable'}',
    portId: (json['portId'] ?? json['PortId'])?.toString(),
    controllerDeviceId: (json['controllerDeviceId'] ?? json['ControllerDeviceId'])?.toString(),
    configVersion: (json['configVersion'] ?? json['ConfigVersion'] as num?)?.toInt(),
    channel: (json['channel'] ?? json['Channel'] as num?)?.toInt(),
  );
}

class RasInputState {
  const RasInputState({required this.id, required this.code, required this.channel,
    this.reportedOn, this.lastReportedAt});
  final String id;
  final String code;
  final int channel;
  final bool? reportedOn;
  final DateTime? lastReportedAt;
  bool get fresh => lastReportedAt != null &&
      DateTime.now().toUtc().difference(lastReportedAt!.toUtc()).abs() <= const Duration(seconds: 90);

  factory RasInputState.fromJson(Map<String, dynamic> json) => RasInputState(
    id: '${json['id'] ?? json['Id'] ?? ''}',
    code: '${json['code'] ?? json['Code'] ?? ''}',
    channel: (json['channel'] ?? json['Channel'] as num?)?.toInt() ?? 0,
    reportedOn: json['reportedOn'] ?? json['ReportedOn'] as bool?,
    lastReportedAt: DateTime.tryParse('${json['lastReportedAt'] ?? json['LastReportedAt'] ?? ''}'),
  );
}



class RasFlowNodeLive {

  const RasFlowNodeLive({

    required this.id,

    required this.nodeCode,

    required this.displayLabel,

    required this.sortOrder,

    required this.nodeType,

    this.relayDeviceId,

    this.relayChannel,

    this.paramDefaultsJson,

    this.iconKey,

    required this.metricLabel,

    this.secondaryMetric,

    required this.hasRelay,

    this.isOn,

    this.isOnline,

    required this.connectionLabel,

    this.controlMode,

    this.alertMessage,

    this.powerW,

    this.currentA,

    this.voltageV,

    this.flowLpm,

    this.flowLph,

    this.tempC,

    this.levelPercent,

    this.lastCommandAt,

    this.runStartedAt,
    this.desiredIsOn,
    this.commandStatus,
    this.commandId,
    this.lastReportedAt,
    this.portPresent,
    this.commissioningStatus,
    this.equipment = const [],
    this.bottomFloatPortId,
    this.topFloatPortId,

    this.type = '',

    this.status = 'active',

  });



  final String id;

  final String nodeCode;

  final String displayLabel;

  final int sortOrder;

  final String nodeType;

  final String? relayDeviceId;

  final String? relayChannel;

  final String? paramDefaultsJson;

  final String? iconKey;

  final String metricLabel;

  final String? secondaryMetric;

  final bool hasRelay;

  final bool? isOn;

  final bool? isOnline;

  final String connectionLabel;

  final String? controlMode;

  final String? alertMessage;

  final double? powerW;

  final double? currentA;

  final double? voltageV;

  final double? flowLpm;

  final double? flowLph;

  final double? tempC;

  final double? levelPercent;

  final DateTime? lastCommandAt;

  final DateTime? runStartedAt;
  final bool? desiredIsOn;
  final String? commandStatus;
  final String? commandId;
  final DateTime? lastReportedAt;
  final bool? portPresent;
  final String? commissioningStatus;
  final List<RasEquipmentLive> equipment;
  final String? bottomFloatPortId;
  final String? topFloatPortId;

  bool get commandPending => const {'pending','delivered','acknowledged','awaiting_report'}.contains(commandStatus?.toLowerCase());
  bool? get observedOn => isOnline == true && lastReportedAt != null && portPresent != false ? isOn : null;
  String get commandLabel => switch (commandStatus?.toLowerCase()) {
    'pending' || 'delivered' => 'Đang chờ thiết bị',
    'acknowledged' || 'awaiting_report' => 'Đã ACK, chờ trạng thái relay',
    'confirmed' => 'Thiết bị đã xác nhận',
    'timedout' || 'expired' => 'Lệnh hết thời gian chờ',
    'failed' || 'rejected' => 'Lệnh thất bại',
    'cancelled' || 'superseded' => 'Lệnh đã hủy/thay thế',
    null || '' => '—',
    _ => commandStatus!,
  };

  final String type;

  final String status;



  factory RasFlowNodeLive.fromJson(Map<String, dynamic> json) {

    return RasFlowNodeLive(

      id: '${json['id'] ?? json['Id']}',

      nodeCode: '${json['nodeCode'] ?? json['NodeCode']}',

      displayLabel: '${json['displayLabel'] ?? json['DisplayLabel']}',

      sortOrder: (json['sortOrder'] ?? json['SortOrder'] as num?)?.toInt() ?? 0,

      nodeType: '${json['nodeType'] ?? json['NodeType'] ?? 'equipment'}',

      relayDeviceId: (json['relayDeviceId'] ?? json['RelayDeviceId'])?.toString(),

      relayChannel: (json['relayChannel'] ?? json['RelayChannel'])?.toString(),

      paramDefaultsJson:

          (json['paramDefaultsJson'] ?? json['ParamDefaultsJson'])?.toString(),

      iconKey: (json['iconKey'] ?? json['IconKey'])?.toString(),

      metricLabel: '${json['metricLabel'] ?? json['MetricLabel'] ?? '—'}',

      secondaryMetric:

          (json['secondaryMetric'] ?? json['SecondaryMetric'])?.toString(),

      hasRelay: json['hasRelay'] ?? json['HasRelay'] ?? false,

      isOn: json['isOn'] ?? json['IsOn'] as bool?,

      isOnline: json['isOnline'] ?? json['IsOnline'] as bool?,

      connectionLabel:

          '${json['connectionLabel'] ?? json['ConnectionLabel'] ?? '—'}',

      controlMode: (json['controlMode'] ?? json['ControlMode'])?.toString(),

      alertMessage: (json['alertMessage'] ?? json['AlertMessage'])?.toString(),

      powerW: _dbl(json['powerW'] ?? json['PowerW']),

      currentA: _dbl(json['currentA'] ?? json['CurrentA']),

      voltageV: _dbl(json['voltageV'] ?? json['VoltageV']),

      flowLpm: _dbl(json['flowLpm'] ?? json['FlowLpm']),

      flowLph: _dbl(json['flowLph'] ?? json['FlowLph']) ??
          (_dbl(json['flowLpm'] ?? json['FlowLpm']) != null
              ? _dbl(json['flowLpm'] ?? json['FlowLpm'])! * 60
              : null),

      tempC: _dbl(json['tempC'] ?? json['TempC']),

      levelPercent: _dbl(json['levelPercent'] ?? json['LevelPercent']),

      lastCommandAt: DateTime.tryParse(
        '${json['lastCommandAt'] ?? json['LastCommandAt'] ?? ''}',
      ),

      runStartedAt: DateTime.tryParse(
        '${json['runStartedAt'] ?? json['RunStartedAt'] ?? ''}',
      ),

      desiredIsOn: json['desiredIsOn'] ?? json['DesiredIsOn'] as bool?,
      commandStatus: (json['commandStatus'] ?? json['CommandStatus'])?.toString(),
      commandId: (json['commandId'] ?? json['CommandId'])?.toString(),
      lastReportedAt: DateTime.tryParse('${json['lastReportedAt'] ?? json['LastReportedAt'] ?? ''}'),
      portPresent: json['portPresent'] ?? json['PortPresent'] as bool?,
      commissioningStatus: (json['commissioningStatus'] ?? json['CommissioningStatus'])?.toString(),
      equipment: ((json['equipment'] ?? json['Equipment']) is List)
          ? ((json['equipment'] ?? json['Equipment']) as List)
              .whereType<Map>().map((e) => RasEquipmentLive.fromJson(Map<String, dynamic>.from(e))).toList()
          : const [],
      bottomFloatPortId: (json['bottomFloatPortId'] ?? json['BottomFloatPortId'])?.toString(),
      topFloatPortId: (json['topFloatPortId'] ?? json['TopFloatPortId'])?.toString(),
      type: '${json['type'] ?? json['Type'] ?? ''}',

      status: '${json['status'] ?? json['Status'] ?? 'active'}',

    );

  }



  static double? _dbl(dynamic v) =>

      v == null ? null : (v as num).toDouble();



  bool get isAuto =>
      (controlMode ?? 'auto').toLowerCase() != 'manual';

  bool get isFault =>
      status == 'alarm' ||
      status == 'error' ||
      isOnline == false;

  String get runLabel {
    if (isFault) return 'Lỗi';
    if (hasRelay && observedOn == null) return 'Chưa xác nhận';
    if (hasRelay && observedOn == true) return 'Đang hoạt động';
    if (hasRelay) return 'Đang tắt';
    return isOnline == false ? 'Ngoại tuyến' : 'Trực tuyến';
  }

  Color get runColor {
    if (isFault) return const Color(0xFFEF4444);
    if (hasRelay && (isOn ?? false)) return const Color(0xFF22C55E);
    if (alertMessage != null && alertMessage!.isNotEmpty) {
      return const Color(0xFFEAB308);
    }
    return const Color(0xFF94A3B8);
  }

  bool get isControllableOn => hasRelay && (isOn ?? false);

  bool get isEquipment =>
      nodeType == 'equipment' ||
      const {'drum', 'skimmer', 'bio', 'pump'}.contains(nodeCode);

  double? get displayFlowLph =>
      flowLph ?? (flowLpm != null ? flowLpm! * 60 : null);

  bool get showsElectrical =>
      const {'drum', 'skimmer', 'bio', 'pump'}.contains(nodeCode);

  /// Dòng A · V (realtime từ telemetry pin 7/6).
  String get electricalLabel {
    final parts = <String>[];
    if (currentA != null) parts.add('${currentA!.toStringAsFixed(2)} A');
    if (voltageV != null) parts.add('${voltageV!.toStringAsFixed(0)} V');
    return parts.join(' · ');
  }

  /// Nhãn metric dòng dưới (L/h, pH, …).
  String get displayMetric {
    if (displayFlowLph != null) {
      return '${displayFlowLph!.round()} L/h';
    }
    if (secondaryMetric != null && secondaryMetric!.isNotEmpty) {
      return secondaryMetric!;
    }
    if (metricLabel != '—') return metricLabel;
    return '';
  }

  String get cardSubMetric {
    final base = displayMetric;
    final elec = showsElectrical ? electricalLabel : '';
    if (elec.isEmpty) return base;
    if (base.isEmpty) return elec;
    return '$elec\n$base';
  }

  /// Chuyển sang [RasComponent] để dùng chung widget sơ đồ RAS.
  RasComponent toRasComponent() => RasComponent(
        name: displayLabel,
        metric: cardSubMetric,
        icon: icon,
        online: isOnline ?? connectionLabel == 'Online',
        powerWatts: showsElectrical ? powerW : null,
        currentAmps: showsElectrical ? currentA : null,
        voltageVolts: showsElectrical ? voltageV : null,
        hasControl: hasRelay,
        isOn: isOn ?? false,
        temperatureCelsius: tempC,
      );

  IconData get icon {
    final saved = _savedIcon(paramDefaultsJson);
    return _rasIcon(saved ?? iconKey ?? nodeCode);
  }

}

String? _savedIcon(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map && decoded['icon'] != null) {
      return decoded['icon'].toString();
    }
  } catch (_) {}
  return null;
}

IconData _rasIcon(String key) => switch (key) {
      'crab_boxes' => Icons.grid_view,
      'drum' => Icons.filter_alt_outlined,
      'discharge_100' => Icons.water_drop_outlined,
      'skimmer' => Icons.air_outlined,
      'bio' => Icons.biotech_outlined,
      'sand_coral_200' => Icons.spa_outlined,
      'settling' => Icons.layers_outlined,
      'pump' => Icons.water,
      'ozone' => Icons.bubble_chart_outlined,
      'oxy' => Icons.air,
      'uv' => Icons.wb_sunny_outlined,
      'heater' => Icons.thermostat_outlined,
      _ => Icons.precision_manufacturing_outlined,
    };



class RasFlowDiagram {

  const RasFlowDiagram({

    this.waterSystemId = '',
    this.controllerDeviceId,

    required this.areaId,

    required this.areaCode,

    required this.areaName,

    required this.nodes,

    required this.totalPowerW,

    required this.runningCount,

    required this.controllableCount,

    required this.onlineCount,

    this.offCount = 0,

    this.faultCount = 0,

    this.activity = const [],

    this.flows = const [],
    this.hardwareControlDisabled = true,

  });



  final String areaId;
  final String waterSystemId;
  final String? controllerDeviceId;

  final String areaCode;

  final String areaName;

  final List<RasFlowNodeLive> nodes;

  final double totalPowerW;

  final int runningCount;

  final int controllableCount;

  final int onlineCount;

  final int offCount;

  final int faultCount;

  final List<RasControlEvent> activity;

  final List<RasPipe> flows;
  final bool hardwareControlDisabled;



  factory RasFlowDiagram.fromJson(Map<String, dynamic> json) {

    final list = json['nodes'] ?? json['Nodes'];

    return RasFlowDiagram(

      waterSystemId: '${json['waterSystemId'] ?? json['WaterSystemId'] ?? ''}',
      controllerDeviceId: (json['controllerDeviceId'] ?? json['ControllerDeviceId'])?.toString(),

      areaId: '${json['areaId'] ?? json['AreaId']}',

      areaCode: '${json['areaCode'] ?? json['AreaCode']}',

      areaName: '${json['areaName'] ?? json['AreaName']}',

      nodes: list is List

          ? list

              .map((e) => RasFlowNodeLive.fromJson(e as Map<String, dynamic>))

              .toList()

          : [],

      totalPowerW: (json['totalPowerW'] ?? json['TotalPowerW'] as num?)?.toDouble() ?? 0,

      runningCount:

          (json['runningCount'] ?? json['RunningCount'] as num?)?.toInt() ?? 0,

      controllableCount: (json['controllableCount'] ?? json['ControllableCount'] as num?)

              ?.toInt() ??

          0,

      onlineCount:

          (json['onlineCount'] ?? json['OnlineCount'] as num?)?.toInt() ?? 0,

      offCount: (json['offCount'] ?? json['OffCount'] as num?)?.toInt() ?? 0,

      faultCount:

          (json['faultCount'] ?? json['FaultCount'] as num?)?.toInt() ?? 0,

      activity: _events(json['activity'] ?? json['Activity']),

      flows: _pipes(json['flows'] ?? json['Flows']),
      hardwareControlDisabled: (json['hardwareControlDisabled'] ?? json['HardwareControlDisabled']) != false,

    );

  }

}

class RasControlEvent {

  const RasControlEvent({

    required this.at,

    required this.kind,

    required this.title,

    this.detail,

  });

  final DateTime at;

  final String kind;

  final String title;

  final String? detail;

  factory RasControlEvent.fromJson(Map<String, dynamic> json) {

    return RasControlEvent(

      at: DateTime.tryParse('${json['at'] ?? json['At'] ?? ''}') ?? DateTime.now(),

      kind: '${json['kind'] ?? json['Kind'] ?? ''}',

      title: '${json['title'] ?? json['Title'] ?? ''}',

      detail: (json['detail'] ?? json['Detail'])?.toString(),

    );

  }

}

List<RasControlEvent> _events(dynamic raw) {

  if (raw is! List) return const [];

  return [

    for (final e in raw)

      if (e is Map) RasControlEvent.fromJson(Map<String, dynamic>.from(e)),

  ];

}

class RasPipe {
  const RasPipe({required this.id, required this.fromId, required this.toId});

  final String id;
  final String fromId;
  final String toId;

  factory RasPipe.fromJson(Map<String, dynamic> json) => RasPipe(
        id: '${json['id'] ?? json['Id']}',
        fromId: '${json['fromComponentId'] ?? json['FromComponentId']}',
        toId: '${json['toComponentId'] ?? json['ToComponentId']}',
      );
}

List<RasPipe> _pipes(dynamic raw) {
  if (raw is! List) return const [];
  return [
    for (final e in raw)
      if (e is Map) RasPipe.fromJson(Map<String, dynamic>.from(e)),
  ];
}


