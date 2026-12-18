int? dashboardCount(Object? value) => value is int && value >= 0 ? value : null;

class FarmDashboardOverview {
  const FarmDashboardOverview({
    required this.healthScore,
    required this.alertCount,
    required this.devicesOnline,
    this.primaryAreaId,
    required this.summaryKpis,
    required this.kpiRow1,
    required this.kpiRow2,
    required this.statusSegments,
    required this.environmentParams,
    required this.alerts,
    required this.charts,
    required this.assistantHint,
    required this.statusMessage,
    this.totalBoxes,
    this.totalCrabs,
    this.activeBoxes,
  });

  final int? totalBoxes;
  final int? totalCrabs;
  final int? activeBoxes;
  final int? healthScore;
  final int? alertCount;
  final String devicesOnline;
  final String? primaryAreaId;
  final List<DashboardKpiDto> summaryKpis;
  final List<DashboardKpiDto> kpiRow1;
  final List<DashboardKpiDto> kpiRow2;
  final List<DashboardStatusSegmentDto> statusSegments;
  final List<DashboardEnvParamDto> environmentParams;
  final List<DashboardAlertDto> alerts;
  final DashboardChartsDto charts;
  final String assistantHint;
  final String statusMessage;

  factory FarmDashboardOverview.fromJson(Map<String, dynamic> json) {
    List<T> list<T>(String key, T Function(Map<String, dynamic>) from) {
      final raw = json[key];
      if (raw is! List) return [];
      return raw
          .whereType<Map>()
          .map((e) => from(Map<String, dynamic>.from(e)))
          .toList();
    }

    return FarmDashboardOverview(
      healthScore: null,
      alertCount: dashboardCount(json['alertCount']),
      devicesOnline: '—',
      primaryAreaId:
          (json['primaryAreaId'] ?? json['PrimaryAreaId'])?.toString(),
      summaryKpis: list('summaryKpis', DashboardKpiDto.fromJson),
      kpiRow1: list('kpiRow1', DashboardKpiDto.fromJson),
      kpiRow2: list('kpiRow2', DashboardKpiDto.fromJson),
      statusSegments:
          list('statusSegments', DashboardStatusSegmentDto.fromJson),
      environmentParams:
          list('environmentParams', DashboardEnvParamDto.fromJson),
      alerts: list('alerts', DashboardAlertDto.fromJson),
      charts: DashboardChartsDto.fromJson(
        json['charts'] is Map
            ? Map<String, dynamic>.from(json['charts'] as Map)
            : {},
      ),
      assistantHint: (json['assistantHint'] ?? '').toString(),
      statusMessage: (json['statusMessage'] ?? '').toString(),
    );
  }

  /// Canonical business counters only. Unknown is not zero.
  factory FarmDashboardOverview.fromCrabSense({
    required int? totalBoxes,
    required int? totalCrabs,
    required int? activeBoxes,
    required int? openAlerts,
    required double? iotOnlinePercentage,
    String? primaryAreaId,
  }) {
    DashboardKpiDto kpi(String label, int? value) =>
        DashboardKpiDto(label: label, value: value?.toString() ?? '—');
    return FarmDashboardOverview(
      totalBoxes: totalBoxes,
      totalCrabs: totalCrabs,
      activeBoxes: activeBoxes,
      healthScore: null,
      alertCount: openAlerts,
      devicesOnline: '—', // No verified device denominator in overview.
      primaryAreaId: primaryAreaId,
      summaryKpis: [
        kpi('Hộp', totalBoxes),
        kpi('Cua', totalCrabs),
        kpi('Hộp đang nuôi', activeBoxes),
        kpi('Cảnh báo', openAlerts),
      ],
      kpiRow1: [kpi('Tổng hộp', totalBoxes), kpi('Tổng cua', totalCrabs)],
      kpiRow2: [kpi('Cảnh báo mở', openAlerts)],
      statusSegments: const [],
      environmentParams: const [],
      alerts: const [],
      charts: DashboardChartsDto.fromJson(const {}),
      assistantHint: 'Chưa có đánh giá AI xác minh.',
      statusMessage: 'Tổng quan nghiệp vụ; xem riêng từng phép đo nước.',
    );
  }

  static List<DashboardEnvParamDto> envFromLive(
    List<Map<String, dynamic>> live,
  ) {
    return live.map((m) {
      final type = (m['sensorType'] ?? m['SensorType'] ?? '').toString();
      final code = (m['sensorCode'] ?? m['SensorCode'] ?? type).toString();
      final unit = (m['unit'] ?? m['Unit'] ?? '').toString();
      final value = (m['latestValue'] ?? m['LatestValue']) as num?;
      final alarm = (m['alarm'] ?? m['Alarm'])?.toString();
      final valueText = value == null
          ? '—'
          : '${value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1)}$unit';
      return DashboardEnvParamDto(
        icon: _liveIcon(type),
        label: code.isEmpty ? type : code,
        value: valueText,
        status: (alarm != null && alarm.isNotEmpty) ? 'warning' : 'good',
      );
    }).toList();
  }

  static String _liveIcon(String type) {
    final t = type.toLowerCase();
    if (t.contains('temp')) return 'thermostat';
    if (t.contains('ph')) return 'science';
    if (t.contains('do') || t.contains('oxy')) return 'air';
    if (t.contains('tds') || t.contains('flow')) return 'waves';
    if (t.contains('salt') || t.contains('salin')) return 'water_drop';
    return 'sensors';
  }

  static List<DashboardAlertDto> alertsFromApi(
    List<Map<String, dynamic>> rows,
  ) {
    return rows.map((m) {
      final severity = (m['severity'] ?? m['Severity'] ?? 'warning').toString();
      final mapped = switch (severity.toLowerCase()) {
        'critical' || 'danger' || 'error' => 'danger',
        'info' || 'low' => 'good',
        _ => 'warning',
      };
      return DashboardAlertDto(
        message:
            (m['title'] ?? m['Title'] ?? m['message'] ?? m['Message'] ?? '')
                .toString(),
        severity: mapped,
      );
    }).toList();
  }
}

class DashboardKpiDto {
  const DashboardKpiDto({
    required this.label,
    required this.value,
    this.badge,
    this.colorKey,
  });

  final String label;
  final String value;
  final String? badge;
  final String? colorKey;

  factory DashboardKpiDto.fromJson(Map<String, dynamic> json) =>
      DashboardKpiDto(
        label: (json['label'] ?? '').toString(),
        value: (json['value'] ?? '').toString(),
        badge: json['badge']?.toString(),
        colorKey: json['colorKey']?.toString(),
      );
}

class DashboardStatusSegmentDto {
  const DashboardStatusSegmentDto({
    required this.label,
    required this.count,
    required this.colorKey,
  });

  final String label;
  final int count;
  final String colorKey;

  factory DashboardStatusSegmentDto.fromJson(Map<String, dynamic> json) =>
      DashboardStatusSegmentDto(
        label: (json['label'] ?? '').toString(),
        count: (json['count'] as num?)?.toInt() ?? 0,
        colorKey: (json['colorKey'] ?? 'healthy').toString(),
      );
}

class DashboardEnvParamDto {
  const DashboardEnvParamDto({
    required this.icon,
    required this.label,
    required this.value,
    required this.status,
  });

  final String icon;
  final String label;
  final String value;
  final String status;

  factory DashboardEnvParamDto.fromJson(Map<String, dynamic> json) =>
      DashboardEnvParamDto(
        icon: (json['icon'] ?? 'sensors').toString(),
        label: (json['label'] ?? '').toString(),
        value: (json['value'] ?? '').toString(),
        status: (json['status'] ?? 'good').toString(),
      );
}

class DashboardAlertDto {
  const DashboardAlertDto({required this.message, required this.severity});

  final String message;
  final String severity;

  factory DashboardAlertDto.fromJson(Map<String, dynamic> json) =>
      DashboardAlertDto(
        message: (json['message'] ?? '').toString(),
        severity: (json['severity'] ?? 'warning').toString(),
      );
}

class DashboardChartsDto {
  const DashboardChartsDto({
    required this.labels,
    required this.ph24h,
    required this.temp24h,
    required this.do24h,
    required this.growthBars,
    required this.batchHealth,
    required this.farmHealth,
  });

  final List<String> labels;
  final List<double> ph24h;
  final List<double> temp24h;
  final List<double> do24h;
  final List<double> growthBars;
  final List<DashboardBatchHealthSeriesDto> batchHealth;
  final List<double> farmHealth;

  factory DashboardChartsDto.fromJson(Map<String, dynamic> json) {
    List<double> nums(String key) {
      final raw = json[key];
      if (raw is! List) return [];
      return raw.map((e) => (e as num).toDouble()).toList();
    }

    final batchRaw = json['batchHealth'];
    final batches = batchRaw is List
        ? batchRaw
            .whereType<Map>()
            .map((e) => DashboardBatchHealthSeriesDto.fromJson(
                  Map<String, dynamic>.from(e),
                ))
            .toList()
        : <DashboardBatchHealthSeriesDto>[];

    final labelsRaw = json['labels'];
    final labels = labelsRaw is List
        ? labelsRaw.map((e) => e.toString()).toList()
        : <String>[];

    return DashboardChartsDto(
      labels: labels,
      ph24h: nums('ph24h'),
      temp24h: nums('temp24h'),
      do24h: nums('do24h'),
      growthBars: nums('growthBars'),
      batchHealth: batches,
      farmHealth: nums('farmHealth'),
    );
  }
}

class DashboardBatchHealthSeriesDto {
  const DashboardBatchHealthSeriesDto(
      {required this.label, required this.values});

  final String label;
  final List<double> values;

  factory DashboardBatchHealthSeriesDto.fromJson(Map<String, dynamic> json) {
    final raw = json['values'];
    return DashboardBatchHealthSeriesDto(
      label: (json['label'] ?? '').toString(),
      values: raw is List ? raw.map((e) => (e as num).toDouble()).toList() : [],
    );
  }
}

/// Sum only verified counters from distinct authorized areas.
class DashboardAreaTotals {
  const DashboardAreaTotals({
    required this.boxes,
    required this.crabs,
    required this.activeBoxes,
    required this.openAlerts,
  });

  final int? boxes;
  final int? crabs;
  final int? activeBoxes;
  final int? openAlerts;

  factory DashboardAreaTotals.fromOverviews(
      Iterable<FarmDashboardOverview?> overviews) {
    final values = overviews.toList(growable: false);
    int? sum(int? Function(FarmDashboardOverview) read) {
      if (values.isEmpty) return null;
      var total = 0;
      for (final overview in values) {
        if (overview == null) return null;
        final value = read(overview);
        if (value == null || value < 0) return null;
        total += value;
      }
      return total;
    }

    return DashboardAreaTotals(
      boxes: sum((o) => o.totalBoxes),
      crabs: sum((o) => o.totalCrabs),
      activeBoxes: sum((o) => o.activeBoxes),
      openAlerts: sum((o) => o.alertCount),
    );
  }
}
