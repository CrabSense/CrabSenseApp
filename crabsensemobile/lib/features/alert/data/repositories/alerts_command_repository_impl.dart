import 'alert_delivery.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../../../core/constants/api_constants.dart';
import '../../../../core/network/api_client.dart';
import '../../domain/models/alerts_models.dart';
import '../../domain/repositories/alerts_command_repository.dart';

part 'alert_mapping.dart';

/// Production Alerts repository — GET /alerts, /alerts/history, acknowledge, resolve.
/// No mock seed data.
class AlertsCommandRepositoryImpl implements AlertsCommandRepository {
  AlertsCommandRepositoryImpl({
    required ApiClient api,
    Future<String> Function()? currentUser,
  }) : _api = api,
       _user = currentUser ?? _anonymous;
  static Future<String> _anonymous() async => '';
  final Future<String> Function() _user;
  late final _queue = AlertOutbox(_user);
  int _generation = 0;
  String _owner = '';
  DateTimeRange? customRange;
  void reset() {
    _generation++;
    _cached = null;
    _pageQuery = null;
    _pageEndpoint = null;
    _hiddenIds.clear();
    _owner = '';
    customRange = null;
  }

  final ApiClient _api;

  AlertsStateData? _cached;
  static const _pageSize = 20;
  Map<String, dynamic>? _pageQuery;
  String? _pageEndpoint;

  final Set<String> _hiddenIds = {};

  @override
  Future<AlertsStateData> getAlertsSummary({
    String? farmingAreaId,
    bool forceRefresh = false,
    String searchQuery = '',
    Set<AlertQuickFilter> quickFilters = const {AlertQuickFilter.all},
    AlertSortOption sortOption = AlertSortOption.newest,
    AlertGroupBy groupBy = AlertGroupBy.severity,
    bool showingHistory = false,
    AlertHistoryRange historyRange = AlertHistoryRange.today,
    bool canAcknowledge = false,
    bool canResolve = false,
    bool canAssign = false,
    bool canConfigureThresholds = false,
    bool canViewFullHistory = false,
    bool canMarkAllRead = false,
  }) async {
    final generation = ++_generation;
    final owner = await _user();
    if (generation != _generation) throw StateError("Superseded");
    if (_cached != null &&
        farmingAreaId != null &&
        _cached!.selectedFarmId != farmingAreaId) {
      _cached = null;
      _hiddenIds.clear();
    }
    if (owner != _owner) {
      _cached = null;
      _hiddenIds.clear();
      _owner = owner;
    }
    if (!forceRefresh &&
        _cached != null &&
        farmingAreaId == _cached!.selectedFarmId &&
        showingHistory == _cached!.showingHistory &&
        historyRange == _cached!.historyRange &&
        historyRange != AlertHistoryRange.custom) {
      return applyLocalFilters(
        current: _cached!.copyWith(
          canAcknowledge: canAcknowledge,
          canResolve: canResolve,
          canAssign: canAssign,
          canConfigureThresholds: canConfigureThresholds,
          canViewFullHistory: canViewFullHistory,
          canMarkAllRead: canMarkAllRead,
          searchQuery: searchQuery,
          quickFilters: quickFilters,
          sortOption: sortOption,
          groupBy: groupBy,
          historyRange: historyRange,
          showingHistory: showingHistory,
        ),
        searchQuery: searchQuery,
        quickFilters: quickFilters,
        sortOption: sortOption,
        groupBy: groupBy,
        showingHistory: showingHistory,
        historyRange: historyRange,
      );
    }

    try {
      final farms = await _fetchFarms();
      var farmId = farmingAreaId ?? _cached?.selectedFarmId ?? '';
      var farmName = _cached?.selectedFarmName ?? 'Trang trại';
      if (farmId.isEmpty && farms.isNotEmpty) {
        farmId = farms.first.id;
        farmName = farms.first.name;
      } else if (farmId.isNotEmpty) {
        farmName =
            farms.where((f) => f.id == farmId).map((f) => f.name).firstOrNull ??
            farmName;
      }

      if (generation != _generation) throw StateError('Superseded');
      if (owner.isNotEmpty && farms.any((f) => f.id == farmId)) {
        await _queue.replay(owner, farmId, (row) async {
          if (generation != _generation) throw StateError('Superseded');
          await _submit(row);
        });
      }
      final endpoint = showingHistory ? ApiConstants.alertHistory : ApiConstants.alerts;
      final query = _alertQuery(farmId, showingHistory, historyRange);
      final alerts = await _fetchAlertPage(endpoint, query, 1);

      final base = AlertsStateData(
        selectedFarmId: farmId,
        selectedFarmName: farmName,
        availableFarms: farms,
        isOnline: true,
        isOfflineCached: false,
        lastSyncedAt: DateTime.now(),
        isRefreshing: false,
        isPaginating: false,
        hasMore: alerts.length == _pageSize,
        page: 1,
        searchQuery: searchQuery,
        quickFilters: quickFilters,
        sortOption: sortOption,
        groupBy: groupBy,
        summary: AlertSeveritySummary.empty,
        allAlerts: alerts.where((a) => !_hiddenIds.contains(a.id)).toList(),
        visibleAlerts: const [],
        groupedAlerts: const [],
        priorityAlert: null,
        selectedAlertId: null,
        pendingSyncCount: _queue.count,
        sectionError: null,
        canAcknowledge: canAcknowledge,
        canResolve: canResolve,
        canAssign: canAssign,
        canConfigureThresholds: canConfigureThresholds,
        canViewFullHistory: canViewFullHistory,
        canMarkAllRead: canMarkAllRead,
        historyRange: historyRange,
        showingHistory: showingHistory,
      );

      if (await _user() != owner || generation != _generation)
        throw StateError('Superseded');
      _pageEndpoint = endpoint;
      _pageQuery = query;
      final filtered = applyLocalFilters(current: base);
      _cached = filtered;
      return filtered;
    } on DioException catch (e) {
      if (generation == _generation &&
          {401, 403}.contains(e.response?.statusCode))
        _cached = null;
      if (generation == _generation &&
          alertOffline(e) &&
          _cached != null &&
          _cached!.selectedFarmId == farmingAreaId &&
          _cached!.showingHistory == showingHistory &&
          (!showingHistory ||
              (historyRange == _cached!.historyRange &&
                  historyRange != AlertHistoryRange.custom))) {
        final offline = applyLocalFilters(
          current: _cached!.copyWith(
            isOnline: false,
            isOfflineCached: true,
            sectionError: e.message,
            pendingSyncCount: _queue.count,
            canAcknowledge: canAcknowledge,
            canResolve: canResolve,
            canAssign: canAssign,
            canConfigureThresholds: canConfigureThresholds,
            canViewFullHistory: canViewFullHistory,
            canMarkAllRead: canMarkAllRead,
          ),
        );
        return offline;
      }
      rethrow;
    }
  }

  @override
  Future<AlertsStateData> loadMore(AlertsStateData current) async {
    final endpoint = _pageEndpoint;
    final query = _pageQuery;
    final generation = _generation;
    if (endpoint == null || query == null || !current.hasMore) return current;
    final owner = await _user();
    if (generation != _generation || owner != _owner) {
      throw StateError('Superseded');
    }
    final nextPage = current.page + 1;
    final alerts = await _fetchAlertPage(endpoint, query, nextPage);
    if (await _user() != owner || generation != _generation) {
      throw StateError('Superseded');
    }
    final latest = _cached ?? current;
    final seen = latest.allAlerts.map((item) => item.id).toSet();
    return applyLocalFilters(current: latest.copyWith(
      page: nextPage,
      hasMore: alerts.length == _pageSize,
      allAlerts: [
        ...latest.allAlerts,
        ...alerts.where((item) => !_hiddenIds.contains(item.id) && seen.add(item.id)),
      ],
    ));
  }

  @override
  Future<AlertsStateData> switchFarm(String farmId) {
    return getAlertsSummary(
      farmingAreaId: farmId,
      forceRefresh: true,
      searchQuery: _cached?.searchQuery ?? '',
      quickFilters: _cached?.quickFilters ?? {AlertQuickFilter.all},
      sortOption: _cached?.sortOption ?? AlertSortOption.newest,
      groupBy: _cached?.groupBy ?? AlertGroupBy.severity,
      showingHistory: _cached?.showingHistory ?? false,
      historyRange: _cached?.historyRange ?? AlertHistoryRange.today,
      canAcknowledge: _cached?.canAcknowledge ?? false,
      canResolve: _cached?.canResolve ?? false,
      canAssign: _cached?.canAssign ?? false,
      canConfigureThresholds: _cached?.canConfigureThresholds ?? false,
      canViewFullHistory: _cached?.canViewFullHistory ?? false,
      canMarkAllRead: _cached?.canMarkAllRead ?? false,
    );
  }

  @override
  AlertsStateData applyLocalFilters({
    required AlertsStateData current,
    String? searchQuery,
    Set<AlertQuickFilter>? quickFilters,
    AlertSortOption? sortOption,
    AlertGroupBy? groupBy,
    bool? showingHistory,
    AlertHistoryRange? historyRange,
  }) {
    final q = (searchQuery ?? current.searchQuery).trim().toLowerCase();
    final filters = quickFilters ?? current.quickFilters;
    final sort = sortOption ?? current.sortOption;
    final group = groupBy ?? current.groupBy;
    final history = showingHistory ?? current.showingHistory;
    final range = historyRange ?? current.historyRange;

    var list = List<AlertItem>.from(
      current.allAlerts.where((a) => !_hiddenIds.contains(a.id)),
    );

    if (q.isNotEmpty) {
      list = list.where((a) {
        final hay = [
          a.title,
          a.description,
          a.code,
          a.boxCode ?? '',
          a.deviceName ?? '',
          a.category.label,
          a.assignment.assigneeName ?? '',
          a.areaName ?? '',
        ].join(' ').toLowerCase();
        return hay.contains(q);
      }).toList();
    }

    if (!filters.contains(AlertQuickFilter.all)) {
      list = list.where((a) => _matchesFilters(a, filters)).toList();
    }

    list = _sort(list, sort);
    final summary = _buildSummary(current.allAlerts);
    final priority = history ? null : _pickPriority(list);
    final grouped = _group(list, group);

    final result = current.copyWith(
      searchQuery: searchQuery ?? current.searchQuery,
      quickFilters: filters,
      sortOption: sort,
      groupBy: group,
      showingHistory: history,
      historyRange: range,
      visibleAlerts: list,
      groupedAlerts: grouped,
      summary: summary,
      priorityAlert: priority,
      clearPriorityAlert: priority == null,
      pendingSyncCount: _queue.count,
    );
    _cached = result;
    return result;
  }

  Future<AlertItem> _submit(Map<String, dynamic> row) async {
    final id = row['id'] as String;
    final payload = row['payload'];
    final res = switch (row['type']) {
      'process' => await _api.post('/alerts/$id/process', data: payload),
      'resolve' => await _api.patch(
        ApiConstants.resolveAlert(id),
        data: payload,
      ),
      'ack' => await _api.patch(
        ApiConstants.acknowledgeAlert(id),
        data: payload,
      ),
      _ => throw StateError('Unknown alert operation'),
    };
    final map = _asMap(_unwrapData(res.data));
    if (map == null || map['id'] != id)
      throw StateError('Invalid alert receipt');
    final item = _mapAlert(map);
    if (row['type'] == 'process' &&
            item.status != AlertLifecycleStatus.inProgress ||
        row['type'] == 'resolve' && item.status.isOpen ||
        row['type'] == 'ack' && item.status == AlertLifecycleStatus.newly)
      throw StateError('Invalid alert state');
    return item;
  }

  Future<AlertItem> _command(
    String type,
    String id,
    String owner, {
    String? note,
    String? reason,
    String? action,
  }) async {
    final area = _cached?.selectedFarmId;
    if (area == null ||
        owner != _owner ||
        !_cached!.allAlerts.any((a) => a.id == id && a.status.isOpen))
      throw StateError('Invalid alert scope');
    final row = {
      'type': type,
      'id': id,
      'payload': {
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
        if (action != null && action.trim().isNotEmpty) 'action': action.trim(),
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    };
    late AlertItem result;
    await _queue.send(owner, area, row, (cmd) async {
      result = await _submit(cmd);
    });
    if (_owner != owner || _cached?.selectedFarmId != area)
      throw StateError('Scope changed');
    _patchCache(result);
    return result;
  }

  @override
  Future<AlertItem?> acknowledge(
    String alertId, {
    required String userId,
    required String userName,
  }) => _command('ack', alertId, userId);
  @override
  Future<AlertItem?> startProgress(
    String alertId, {
    required String userId,
    required String userName,
  }) => _command('process', alertId, userId);
  @override
  Future<AlertItem?> resolve(
    String alertId, {
    required String userId,
    required String userName,
    String? reason,
    String? action,
    String? note,
  }) {
    if ([note, action, reason].every((v) => v == null || v.trim().isEmpty)) {
      throw ArgumentError('Cần nhập thông tin xử lý');
    }
    return _command(
      'resolve',
      alertId,
      userId,
      note: note,
      reason: reason,
      action: action,
    );
  }

  @override
  Future<AlertItem?> dismiss(String alertId) async {
    await hideAlert(alertId);
    return null;
  }

  @override
  Future<AlertItem?> assign(
    String alertId, {
    required String assigneeId,
    required String assigneeName,
    required String assigneeRole,
    DateTime? dueAt,
    String? note,
  }) async {
    // Assignment API not available on backend yet.
    return null;
  }

  @override
  Future<void> markAllRead() async {
    await _api.patch(ApiConstants.markAllNotificationsRead);
  }

  @override
  Future<void> hideAlert(String alertId) async {
    _hiddenIds.add(alertId);
    if (_cached != null) {
      _cached = applyLocalFilters(
        current: _cached!.copyWith(
          allAlerts: _cached!.allAlerts.where((a) => a.id != alertId).toList(),
        ),
      );
    }
  }

  @override
  Future<int> syncPending() async {
    return _queue.replay(_owner, _cached?.selectedFarmId ?? '', (row) async {
      await _submit(row);
    });
  }

  @override
  Future<AlertItem?> getAlertById(String alertId) async {
    try {
      final res = await _api.get(ApiConstants.alertDetails(alertId));
      final map = _asMap(_unwrapData(res.data));
      if (map == null) return null;
      return _mapAlert(map);
    } on DioException catch (e) {
      if (!alertOffline(e) || await _user() != _owner) return null;
      return _cached?.allAlerts.where((a) => a.id == alertId).firstOrNull;
    }
  }

  // ── Network helpers ───────────────────────────────────────────────────────

  Future<List<AlertFarmOption>> _fetchFarms() async {
    final res = await _api.get(ApiConstants.farmingAreas);
    final list = _extractList(res.data) ?? const [];
    final farms = <AlertFarmOption>[];
    for (final item in list) {
      final map = _asMap(item);
      if (map == null) continue;
      final id = map['id']?.toString();
      final name = map['name']?.toString() ?? map['code']?.toString();
      if (id == null || name == null) continue;
      farms.add(AlertFarmOption(id: id, name: name));
    }
    return farms;
  }

  Map<String, dynamic> _alertQuery(
    String farmId,
    bool showingHistory,
    AlertHistoryRange range,
  ) {
    if (!showingHistory) {
      return {
        'activeOnly': true,
        'to': DateTime.now().toUtc().toIso8601String(),
        if (farmId.isNotEmpty) 'farmingAreaId': farmId,
      };
    }
    final dates = range == AlertHistoryRange.custom ? customRange : null;
    if (range == AlertHistoryRange.custom && dates == null) {
      throw ArgumentError('Chọn khoảng ngày');
    }
    return {
      ...historyWindow(
        DateTime.now(),
        range == AlertHistoryRange.days7
            ? 7
            : range == AlertHistoryRange.days30 ? 30 : 1,
        start: dates?.start,
        end: dates?.end,
      ),
      if (farmId.isNotEmpty) 'farmingAreaId': farmId,
    };
  }

  Future<List<AlertItem>> _fetchAlertPage(
    String endpoint,
    Map<String, dynamic> query,
    int page,
  ) async {
    final res = await _api.get(endpoint, queryParameters: {
      ...query,
      'page': page,
      'pageSize': _pageSize,
    });
    return _parseAlertList(res.data);
  }

  List<AlertItem> _parseAlertList(dynamic raw) {
    final list = _extractList(raw) ?? const [];
    return list
        .map(_asMap)
        .whereType<Map<String, dynamic>>()
        .map(_mapAlert)
        .toList();
  }

  void _patchCache(AlertItem updated) {
    if (_cached == null) return;
    final all = _cached!.allAlerts
        .map((a) => a.id == updated.id ? updated : a)
        .toList();
    if (!all.any((a) => a.id == updated.id)) all.insert(0, updated);
    _cached = applyLocalFilters(current: _cached!.copyWith(allAlerts: all));
  }

  bool _matchesFilters(AlertItem a, Set<AlertQuickFilter> filters) {
    for (final f in filters) {
      switch (f) {
        case AlertQuickFilter.all:
          return true;
        case AlertQuickFilter.critical:
          if (a.severity == AlertItemSeverity.critical) return true;
        case AlertQuickFilter.high:
          if (a.severity == AlertItemSeverity.high) return true;
        case AlertQuickFilter.unread:
          if (a.isUnread) return true;
        case AlertQuickFilter.inProgress:
          if (a.status == AlertLifecycleStatus.inProgress ||
              a.status == AlertLifecycleStatus.acknowledged) {
            return true;
          }
        case AlertQuickFilter.resolved:
          if (!a.status.isOpen) return true;
        case AlertQuickFilter.waterQuality:
          if (a.category == AlertCategory.waterQuality) return true;
        case AlertQuickFilter.crabHealth:
          if (a.category == AlertCategory.crabHealth) return true;
        case AlertQuickFilter.device:
          if (a.category == AlertCategory.device) return true;
        case AlertQuickFilter.ai:
          if (a.category == AlertCategory.ai) return true;
        case AlertQuickFilter.operations:
          if (a.category == AlertCategory.operations) return true;
        case AlertQuickFilter.system:
          if (a.category == AlertCategory.system) return true;
      }
    }
    return false;
  }

  List<AlertItem> _sort(List<AlertItem> list, AlertSortOption sort) {
    final copy = List<AlertItem>.from(list);
    switch (sort) {
      case AlertSortOption.priorityDesc:
        copy.sort((a, b) => b.priority.score.compareTo(a.priority.score));
      case AlertSortOption.newest:
        copy.sort((a, b) => b.detectedAt.compareTo(a.detectedAt));
      case AlertSortOption.oldest:
        copy.sort((a, b) => a.detectedAt.compareTo(b.detectedAt));
      case AlertSortOption.severity:
        copy.sort((a, b) => a.severity.index.compareTo(b.severity.index));
    }
    return copy;
  }

  AlertSeveritySummary _buildSummary(List<AlertItem> all) {
    final now = DateTime.now();
    var critical = 0, high = 0, medium = 0, low = 0;
    var acknowledged = 0, resolvedToday = 0, unread = 0, open = 0;

    for (final a in all) {
      if (_hiddenIds.contains(a.id)) continue;
      if (a.isUnread) unread++;
      if (a.status.isOpen) open++;
      if (a.status == AlertLifecycleStatus.acknowledged) acknowledged++;
      if (!a.status.isOpen &&
          a.updatedAt.day == now.day &&
          a.updatedAt.month == now.month &&
          a.updatedAt.year == now.year) {
        resolvedToday++;
      }
      if (!a.status.isOpen) continue;
      switch (a.severity) {
        case AlertItemSeverity.critical:
          critical++;
        case AlertItemSeverity.high:
          high++;
        case AlertItemSeverity.medium:
          medium++;
        case AlertItemSeverity.low:
          low++;
        case AlertItemSeverity.resolved:
          break;
      }
    }

    return AlertSeveritySummary(
      critical: critical,
      high: high,
      medium: medium,
      low: low,
      acknowledged: acknowledged,
      resolvedToday: resolvedToday,
      unread: unread,
      open: open,
    );
  }

  AlertItem? _pickPriority(List<AlertItem> list) {
    final candidates = list.where((a) => a.isPriorityHero).toList()
      ..sort((a, b) => b.priority.score.compareTo(a.priority.score));
    return candidates.isEmpty ? null : candidates.first;
  }

  List<AlertGroupedSection> _group(List<AlertItem> list, AlertGroupBy groupBy) {
    if (groupBy == AlertGroupBy.none) {
      return [AlertGroupedSection(title: 'Tất cả', items: list)];
    }

    final map = <String, List<AlertItem>>{};
    for (final a in list) {
      final key = switch (groupBy) {
        AlertGroupBy.severity => a.severity.label,
        AlertGroupBy.category => a.category.label,
        AlertGroupBy.status => a.status.label,
        AlertGroupBy.box => a.locationLabel,
        AlertGroupBy.date => _dateBucket(a.detectedAt),
        AlertGroupBy.none => 'Tất cả',
      };
      map.putIfAbsent(key, () => []).add(a);
    }

    if (groupBy == AlertGroupBy.severity) {
      const order = [
        'Nghiêm trọng',
        'Cao',
        'Trung bình',
        'Thấp',
        'Đã giải quyết',
      ];
      return order
          .where(map.containsKey)
          .map((k) => AlertGroupedSection(title: k, items: map[k]!))
          .toList();
    }

    return map.entries
        .map((e) => AlertGroupedSection(title: e.key, items: e.value))
        .toList();
  }

  String _dateBucket(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Hôm nay';
    if (diff == 1) return 'Hôm qua';
    return 'Cũ hơn';
  }

  List<dynamic>? _extractList(dynamic raw) {
    if (raw is List) return raw;
    if (raw is Map) {
      final map = _asMap(raw);
      if (map == null) return null;
      final data = map['data'];
      if (data is List) return data;
      if (data is Map) {
        final inner = _asMap(data);
        if (inner?['items'] is List) return inner!['items'] as List;
        if (inner?['data'] is List) return inner!['data'] as List;
      }
      if (map['items'] is List) return map['items'] as List;
    }
    return null;
  }

  dynamic _unwrapData(dynamic raw) {
    if (raw is Map) {
      final map = _asMap(raw);
      if (map != null && map.containsKey('data')) return map['data'];
    }
    return raw;
  }

  Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), v));
    }
    return null;
  }
}
