import 'package:flutter/material.dart';

import '../models/ai_assistant.dart';
import '../models/auth_models.dart';
import 'cloud_api_client.dart';

class AiAssistantService extends ChangeNotifier {
  AiAssistantService({required AuthSession session, CloudApiClient? api})
      : _session = session,
        _api = api ?? CloudApiClient();

  AuthSession _session;
  final CloudApiClient _api;

  final List<AiChatMessage> _messages = [];
  List<AiRecommendation> _recommendations = [];
  String _search = '';
  int _generation = 0;
  bool _disposed = false;
  bool loading = false;
  String? error;

  List<AiChatMessage> get messages => List.unmodifiable(_messages);
  String get overviewSummary => _recommendations.isEmpty
      ? 'Chưa có khuyến nghị AI cho phạm vi đã chọn.'
      : 'Có ${_recommendations.length} khuyến nghị trong phạm vi đã chọn.';
  List<AiInsightCard> get overviewKpi => [
        AiInsightCard(
          title: 'Khuyến nghị',
          value: '${_recommendations.length}',
          trend: '',
          trendUp: _recommendations.isNotEmpty,
        ),
      ];
  List<String> get quickPrompts => const [
        'Tình trạng khu nuôi hôm nay?',
        'Cảnh báo nào đang mở?',
        'Nên thu hoạch hộp nào?',
      ];
  List<AiRecommendation> get recommendations =>
      List.unmodifiable(_recommendations);
  List<AiAlertInsight> get aiAlerts => const [];

  List<AiRecommendation> get filteredRecommendations {
    if (_search.trim().isEmpty) return recommendations;
    final q = _search.toLowerCase();
    return recommendations
        .where(
          (r) =>
              r.title.toLowerCase().contains(q) ||
              r.module.toLowerCase().contains(q) ||
              r.areaName.toLowerCase().contains(q),
        )
        .toList();
  }

  void updateSession(AuthSession session) {
    ++_generation;
    _session = session;
    loading = false;
    error = null;
    _recommendations = [];
    _messages.clear();
  }

  Future<void> load() async {
    if (_disposed) return;
    final generation = ++_generation;
    final session = _session;
    bool current() => !_disposed && generation == _generation;
    loading = true;
    error = null;
    notifyListeners();
    final farms = session.allAreasSelected
        ? (session.user.role == UserRoles.farmManager
            ? session.farms
            : <FarmSummary>[])
        : session.farms.where((f) => f.id == session.selectedFarm.id).toList();
    final results = <AiRecommendation>[];
    final failed = <String>[];
    for (var i = 0; i < farms.length && current(); i += 4) {
      await Future.wait(farms.skip(i).take(4).map((farm) async {
        try {
          final raw = await _api
              .fetchAiRecommendations(session.token, farmingAreaId: farm.id)
              .timeout(const Duration(seconds: 20));
          if (!current()) return;
          for (final row in raw) {
            // The API returns a placeholder when no rules match.
            final placeholder = row['hasActiveRecommendation'] == false ||
                row['HasActiveRecommendation'] == false ||
                (row['id'] ?? row['Id']) == 'none';
            if (placeholder) continue;
            results.add(_fromApi(row, farm.name));
          }
        } catch (_) {
          failed.add(farm.name);
        }
      }));
    }
    if (!current()) return;
    results.sort((a, b) {
      final priority = a.priority.index.compareTo(b.priority.index);
      return priority != 0 ? priority : a.areaName.compareTo(b.areaName);
    });
    _recommendations = results;
    error =
        failed.isEmpty ? null : 'Không tải được AI của: ${failed.join(', ')}.';
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    super.dispose();
  }

  void setSearch(String v) {
    _search = v;
    notifyListeners();
  }

  void sendMessage(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final now = DateTime.now();
    final time =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    _messages.add(
      AiChatMessage(
        id: 'u-${now.millisecondsSinceEpoch}',
        isUser: true,
        text: trimmed,
        time: time,
      ),
    );
    final match = _recommendations.where(
      (r) =>
          r.title.toLowerCase().contains(trimmed.toLowerCase()) ||
          r.detail.toLowerCase().contains(trimmed.toLowerCase()),
    );
    _messages.add(
      AiChatMessage(
        id: 'a-${now.millisecondsSinceEpoch}',
        isUser: false,
        text: match.isNotEmpty
            ? match.first.detail
            : 'CrabSenseBE không có chat AI. Xem khuyến nghị từ /api/ai/recommendations.',
        time: time,
      ),
    );
    notifyListeners();
  }

  void applyRecommendation(String id) {
    notifyListeners();
  }

  void dismissAlert(String id) {
    notifyListeners();
  }

  AiRecommendation _fromApi(Map<String, dynamic> json, String areaName) {
    final priority = (json['priority'] ?? json['Priority'] ?? '').toString();
    return AiRecommendation(
      areaName: areaName,
      id: (json['id'] ?? json['Id'] ?? '').toString(),
      title: (json['title'] ?? json['Title'] ?? '').toString(),
      detail: (json['description'] ??
              json['Description'] ??
              json['reason'] ??
              json['Reason'] ??
              '')
          .toString(),
      module: (json['type'] ?? json['Type'] ?? 'AI').toString(),
      priority: switch (priority.toLowerCase()) {
        'high' || 'urgent' || 'critical' => AiInsightPriority.high,
        'low' => AiInsightPriority.low,
        _ => AiInsightPriority.medium,
      },
      icon: Icons.auto_awesome_outlined,
    );
  }
}
