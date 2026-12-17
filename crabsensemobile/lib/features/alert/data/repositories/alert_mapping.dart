part of 'alerts_command_repository_impl.dart';

extension _AlertMapping on AlertsCommandRepositoryImpl {
  AlertItem _mapAlert(Map<String, dynamic> map) {
    final id = map['id']?.toString() ?? '';
    final message = map['message']?.toString() ?? '';
    final title = switch (map['incidentType']) {
      'device_disconnect' => 'Controller mất kết nối',
      'kiosk_disconnect' => 'Kiosk mất kết nối',
      'sensor_disconnect' => 'Cảm biến mất kết nối',
      _ => map['title']?.toString().trim().isNotEmpty == true
        ? map['title'].toString()
        : (message.isEmpty ? 'Cảnh báo hệ thống' : message),
    };
    final severity = _mapSeverity(
      map['severity']?.toString(),
      map['priorityScore'] as int? ?? map['priority_score'] as int?,
    );
    final status = _mapStatus(map['status']?.toString());
    final category = _mapCategory(map['category']?.toString(), message);
    final score =
        (map['priorityScore'] as num?)?.toInt() ??
        (map['priority_score'] as num?)?.toInt() ??
        _fallbackScore(severity);
    final priority = AlertPriorityScore(
      score: score.clamp(0, 100),
      explanation:
          map['priorityExplanation']?.toString() ??
          map['priority_explanation']?.toString() ??
          'Tính từ severity và mức vượt ngưỡng.',
      slaLabel:
          map['slaLabel']?.toString() ??
          map['sla_label']?.toString() ??
          _fallbackSla(score),
    );

    final trigger = map['triggerValue'] ?? map['trigger_value'];
    final min = map['thresholdMin'] ?? map['threshold_min'];
    final max = map['thresholdMax'] ?? map['threshold_max'];
    final unit = map['unit']?.toString();
    final sensorType =
        map['sensorType']?.toString() ?? map['sensor_type']?.toString();

    AlertThreshold? threshold;
    if (trigger != null || min != null || max != null) {
      final range = (min != null && max != null)
          ? '$min–$max'
          : (min != null ? '≥ $min' : (max != null ? '≤ $max' : null));
      threshold = AlertThreshold(
        label: sensorType ?? 'Giá trị',
        currentValue: trigger?.toString(),
        allowedRange: range,
        unit: unit,
      );
    }

    final aiText =
        map['aiRecommendation']?.toString() ??
        map['ai_recommendation']?.toString();
    final aiConfidence =
        (map['aiConfidence'] as num?)?.toInt() ??
        (map['ai_confidence'] as num?)?.toInt();
    AIRecommendedAction? ai;
    if (aiText != null && aiText.isNotEmpty) {
      ai = AIRecommendedAction(
        action: aiText,
        reason: message,
        confidence: aiConfidence ?? 70,
        deadline: priority.slaLabel,
        expectedImpact: 'Ổn định thông số / khôi phục giám sát.',
        recheckCondition: 'Đo lại sau khi xử lý',
        isDangerous: severity == AlertItemSeverity.critical,
      );
    }

    final detectedAt =
        DateTime.tryParse(
          map['lastOccurredAt']?.toString() ??
              map['last_occurred_at']?.toString() ??
              map['createdAt']?.toString() ??
              map['created_at']?.toString() ??
              '',
        ) ??
        DateTime.now();
    final ackAt = DateTime.tryParse(
      map['acknowledgedAt']?.toString() ??
          map['acknowledged_at']?.toString() ??
          '',
    );

    final closedAt = DateTime.tryParse(map["resolvedAt"]?.toString() ?? "");
    final timeline = <AlertTimelineEvent>[
      AlertTimelineEvent(
        id: '$id-created',
        title: 'Cảnh báo được tạo',
        at: detectedAt,
        status: AlertLifecycleStatus.newly,
      ),
      if (ackAt != null)
        AlertTimelineEvent(
          id: '$id-ack',
          title: 'Đã xác nhận xem',
          at: ackAt,
          status: AlertLifecycleStatus.acknowledged,
        ),
      if (!status.isOpen)
        AlertTimelineEvent(
          id: '$id-resolved',
          title: status.label,
          at: closedAt ?? detectedAt,
          status: status,
        ),
    ];

    return AlertItem(
      id: id,
      code: 'ALT-${id.length >= 8 ? id.substring(0, 8).toUpperCase() : id}',
      title: title,
      description: title == message ? '' : message,
      severity: !status.isOpen ? AlertItemSeverity.resolved : severity,
      category: category,
      status: status,
      priority: priority,
      threshold: threshold,
      boxId: map['boxId']?.toString() ?? map['box_id']?.toString(),
      boxCode: map['boxCode']?.toString() ?? map['box_code']?.toString(),
      deviceName:
          map['sensorCode']?.toString() ?? map['sensor_code']?.toString(),
      areaName:
          map['farmingAreaName']?.toString() ??
          map['farming_area_name']?.toString() ??
          map['locationLabel']?.toString() ??
          map['location_label']?.toString(),
      aiRecommendation: ai,
      detectedAt: detectedAt,
      updatedAt: closedAt ?? ackAt ?? detectedAt,
      isUnread: status == AlertLifecycleStatus.newly,
      quickActions: _actionsFor(category),
      timeline: timeline,
      impactLevel: severity == AlertItemSeverity.critical
          ? 'Cao'
          : severity == AlertItemSeverity.high
          ? 'Trung bình-Cao'
          : 'Theo dõi',
      syncStatus: AlertSyncStatus.synced,
    );
  }

  List<AlertActionDef> _actionsFor(AlertCategory category) {
    switch (category) {
      case AlertCategory.waterQuality:
        return const [
          AlertActionDef(
            id: 'check_water',
            label: 'Kiểm tra nước',
            icon: Icons.science_rounded,
            isPrimary: true,
          ),
          AlertActionDef(
            id: 'view_chart',
            label: 'Xem biểu đồ',
            icon: Icons.show_chart_rounded,
          ),
          AlertActionDef(
            id: 'log_result',
            label: 'Ghi nhận kết quả',
            icon: Icons.edit_note_rounded,
          ),
        ];
      case AlertCategory.device:
        return const [
          AlertActionDef(
            id: 'retry_connect',
            label: 'Thử kết nối lại',
            icon: Icons.refresh_rounded,
            isPrimary: true,
          ),
          AlertActionDef(
            id: 'view_device',
            label: 'Xem thiết bị',
            icon: Icons.memory_rounded,
          ),
        ];
      case AlertCategory.ai:
        return const [
          AlertActionDef(
            id: 'retake_video',
            label: 'Quay lại video',
            icon: Icons.videocam_rounded,
            isPrimary: true,
          ),
          AlertActionDef(
            id: 'view_ai',
            label: 'Xem kết quả AI',
            icon: Icons.analytics_rounded,
          ),
        ];
      case AlertCategory.crabHealth:
        return const [
          AlertActionDef(
            id: 'manual_check',
            label: 'Kiểm tra thủ công',
            icon: Icons.search_rounded,
            isPrimary: true,
          ),
          AlertActionDef(
            id: 'ai_video',
            label: 'Quay video AI',
            icon: Icons.videocam_rounded,
          ),
        ];
      case AlertCategory.operations:
        return const [
          AlertActionDef(
            id: 'start_task',
            label: 'Bắt đầu công việc',
            icon: Icons.play_arrow_rounded,
            isPrimary: true,
          ),
          AlertActionDef(
            id: 'complete',
            label: 'Đánh dấu hoàn thành',
            icon: Icons.check_rounded,
          ),
        ];
      case AlertCategory.system:
        return const [
          AlertActionDef(
            id: 'retry_sync',
            label: 'Thử đồng bộ lại',
            icon: Icons.sync_rounded,
            isPrimary: true,
          ),
        ];
    }
  }

  AlertItemSeverity _mapSeverity(String? raw, int? score) {
    if (score != null) {
      return AlertItemSeverityX.fromPriorityScore(score);
    }
    final s = (raw ?? '').toLowerCase();
    if (s.contains('critical') || s.contains('danger')) {
      return AlertItemSeverity.critical;
    }
    if (s.contains('warning') || s.contains('high')) {
      return AlertItemSeverity.high;
    }
    if (s.contains('info') || s.contains('low')) {
      return AlertItemSeverity.low;
    }
    return AlertItemSeverity.medium;
  }

  AlertLifecycleStatus _mapStatus(String? raw) {
    final s = (raw ?? '').toLowerCase();
    if (s == 'recovered') return AlertLifecycleStatus.recovered;
    if (s.contains('resolv')) return AlertLifecycleStatus.resolved;
    if (s.contains('ack')) return AlertLifecycleStatus.acknowledged;
    if (s.contains('progress')) return AlertLifecycleStatus.inProgress;
    if (s.contains('dismiss')) return AlertLifecycleStatus.dismissed;
    if (s.contains('reopen')) return AlertLifecycleStatus.reopened;
    return AlertLifecycleStatus.newly;
  }

  AlertCategory _mapCategory(String? raw, String message) {
    final s = (raw ?? '').toLowerCase();
    if (s.contains('crab')) return AlertCategory.crabHealth;
    if (s.contains('device')) return AlertCategory.device;
    if (s == 'ai') return AlertCategory.ai;
    if (s.contains('operation')) return AlertCategory.operations;
    if (s.contains('system')) return AlertCategory.system;
    if (s.contains('water')) return AlertCategory.waterQuality;

    final m = message.toLowerCase();
    if (m.contains('mất kết nối') ||
        m.contains('offline') ||
        m.contains('camera') ||
        m.contains('esp32') ||
        m.contains('đã tắt') ||
        m.contains('đang tắt') ||
        m.contains('đã bật') ||
        m.contains('đang bật') ||
        m.contains('cạn') ||
        m.contains('tràn')) {
      return AlertCategory.device;
    }
    return AlertCategory.waterQuality;
  }

  int _fallbackScore(AlertItemSeverity severity) {
    switch (severity) {
      case AlertItemSeverity.critical:
        return 90;
      case AlertItemSeverity.high:
        return 75;
      case AlertItemSeverity.medium:
        return 58;
      case AlertItemSeverity.low:
        return 40;
      case AlertItemSeverity.resolved:
        return 20;
    }
  }

  String _fallbackSla(int score) {
    if (score >= 85) return 'Cần xử lý trong 10 phút';
    if (score >= 70) return 'Cần xử lý trong 1 giờ';
    if (score >= 50) return 'Theo dõi trong ca';
    return 'Theo dõi định kỳ';
  }
}
