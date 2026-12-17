import 'package:flutter/material.dart' show DateTimeRange;
import '../../../authentication/data/datasources/auth_local_data_source.dart';
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/providers/selected_farm_provider.dart';
import '../../data/repositories/alerts_command_repository_impl.dart';
import '../../domain/models/alerts_models.dart';
import '../../domain/repositories/alerts_command_repository.dart';

final alertsRepositoryProvider = Provider<AlertsCommandRepository>(
  (ref) => AlertsCommandRepositoryImpl(
    api: sl<ApiClient>(),
    currentUser: () async =>
        (await sl<AuthLocalDataSource>().getCachedUser()).id,
  ),
);

/// Permission flags applied from AuthBloc via the Alerts screen.
class AlertsPermissionFlags {
  final bool canAcknowledge;
  final bool canResolve;
  final bool canAssign;
  final bool canConfigureThresholds;
  final bool canViewFullHistory;
  final bool canMarkAllRead;

  const AlertsPermissionFlags({
    required this.canAcknowledge,
    required this.canResolve,
    required this.canAssign,
    required this.canConfigureThresholds,
    required this.canViewFullHistory,
    required this.canMarkAllRead,
  });

  static const viewer = AlertsPermissionFlags(
    canAcknowledge: false,
    canResolve: false,
    canAssign: false,
    canConfigureThresholds: false,
    canViewFullHistory: false,
    canMarkAllRead: false,
  );

  static AlertsPermissionFlags fromRoleFlags({
    required bool isAdmin,
    required bool isManager,
    required bool isOperator,
    required bool hasWriteAccess,
  }) {
    return AlertsPermissionFlags(
      canAcknowledge: hasWriteAccess,
      canResolve: !isAdmin && (isManager || isOperator),
      // Assignment API chưa có trên backend — ẩn UI giao việc.
      canAssign: false,
      canConfigureThresholds: isAdmin,
      canViewFullHistory: isAdmin || isManager || isOperator,
      canMarkAllRead: isAdmin || isManager,
    );
  }
}

final alertsStateProvider =
    StateNotifierProvider<AlertsNotifier, AsyncValue<AlertsStateData>>((ref) {
      final repository = ref.watch(alertsRepositoryProvider);
      return AlertsNotifier(repository, ref);
    });

final _alertsServerBadgeProvider = FutureProvider<int?>((ref) async {
  final scopeId = ref.watch(selectedFarmProvider.select((farm) => farm.id));
  final loaded = ref.watch(alertsStateProvider.select((state) {
    final data = state.valueOrNull;
    return (data?.selectedFarmId, data?.lastSyncedAt, data?.summary.unread, data?.summary.open);
  }));
  final farmId = scopeId ?? loaded.$1;
  if (farmId == null || farmId.isEmpty || farmId != loaded.$1) return null;
  final response = await sl<ApiClient>().get(
    ApiConstants.unreadAlertCount,
    queryParameters: {'farmingAreaId': farmId},
  );
  final payload = response.data;
  final count = payload is Map ? payload['data'] : null;
  if (count is! Map) return null;
  final unread = (count['unreadCount'] as num?)?.toInt() ?? 0;
  return unread > 0 ? unread : (count['openCount'] as num?)?.toInt() ?? 0;
});

/// Unread/open badge for Bottom Navigation (99+ capped in UI).
final alertsBadgeCountProvider = Provider<int>((ref) {
  final serverCount = ref.watch(_alertsServerBadgeProvider).asData?.value;
  if (serverCount != null) return serverCount;
  final async = ref.watch(alertsStateProvider);
  return async.maybeWhen(
    data: (d) => d.summary.unread > 0 ? d.summary.unread : d.summary.open,
    orElse: () => 0,
  );
});

class AlertsNotifier extends StateNotifier<AsyncValue<AlertsStateData>> {
  AlertsNotifier(this._repository, this._ref)
    : super(const AsyncValue.loading()) {
    _ref.listen<SelectedFarm>(selectedFarmProvider, (prev, next) {
      if (next.id == null || next.id!.isEmpty) {
        ++_generation;
        if (_repository is AlertsCommandRepositoryImpl) _repository.reset();
        state = const AsyncValue.loading();
        return;
      }
      if (!state.hasValue) {
        unawaited(loadData(forceRefresh: true));
        return;
      }
      if (state.value!.selectedFarmId == next.id) return;
      switchFarm(next.id!);
    });
    loadData();
  }

  final AlertsCommandRepository _repository;
  final Ref _ref;
  Timer? _searchDebounce;
  AlertsPermissionFlags _permissions = AlertsPermissionFlags.viewer;
  String _userId = 'current-user';
  String _userName = 'Operator';

  void updatePermissions(AlertsPermissionFlags flags) {
    _permissions = flags;
    if (state.hasValue) {
      state = AsyncValue.data(
        state.value!.copyWith(
          canAcknowledge: flags.canAcknowledge,
          canResolve: flags.canResolve,
          canAssign: flags.canAssign,
          canConfigureThresholds: flags.canConfigureThresholds,
          canViewFullHistory: flags.canViewFullHistory,
          canMarkAllRead: flags.canMarkAllRead,
        ),
      );
    }
  }

  void setCurrentUser({required String id, required String name}) {
    if (_userId != id) {
      if (_repository is AlertsCommandRepositoryImpl) _repository.reset();
      _history = false;
      _range = AlertHistoryRange.today;
      state = const AsyncValue.loading();
      unawaited(loadData(forceRefresh: true));
    }
    _userId = id;
    _userName = name;
  }

  int _generation = 0;
  bool _history = false;
  AlertHistoryRange _range = AlertHistoryRange.today;
  Future<void> loadData({bool forceRefresh = false}) async {
    final g = ++_generation;
    await _ref.read(selectedFarmProvider.notifier).ready;
    if (!mounted || g != _generation) return;
    final current = state.hasValue ? state.value : null;
    final sharedId = _ref.read(selectedFarmProvider).id;

    if (!state.hasValue) {
      state = const AsyncValue.loading();
    } else if (forceRefresh) {
      state = AsyncValue.data(current!.copyWith(isRefreshing: true));
    }

    try {
      final data = await _repository.getAlertsSummary(
        farmingAreaId: sharedId ?? current?.selectedFarmId,
        forceRefresh: forceRefresh,
        searchQuery: current?.searchQuery ?? '',
        quickFilters: current?.quickFilters ?? {AlertQuickFilter.all},
        sortOption: current?.sortOption ?? AlertSortOption.newest,
        groupBy: current?.groupBy ?? AlertGroupBy.severity,
        showingHistory: _history,
        historyRange: _range,
        canAcknowledge: _permissions.canAcknowledge,
        canResolve: _permissions.canResolve,
        canAssign: _permissions.canAssign,
        canConfigureThresholds: _permissions.canConfigureThresholds,
        canViewFullHistory: _permissions.canViewFullHistory,
        canMarkAllRead: _permissions.canMarkAllRead,
      );
      if (!mounted || g != _generation) return;
      final lockId = sharedId ?? current?.selectedFarmId;
      state = AsyncValue.data(
        data.copyWith(
          isRefreshing: false,
          selectedFarmId: (lockId != null && lockId.isNotEmpty)
              ? lockId
              : data.selectedFarmId,
          selectedFarmName:
              (lockId != null &&
                  lockId.isNotEmpty &&
                  lockId != data.selectedFarmId)
              ? (current?.selectedFarmName ?? data.selectedFarmName)
              : data.selectedFarmName,
        ),
      );
      await _ref
          .read(selectedFarmProvider.notifier)
          .syncFromLoaded(
            id: lockId ?? data.selectedFarmId,
            name: data.selectedFarmName,
          );
    } catch (error, stackTrace) {
      if (mounted && g == _generation)
        state = AsyncValue.error(error, stackTrace);
    }
  }

  Future<void> refresh() => loadData(forceRefresh: true);

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.hasMore || current.isPaginating ||
        current.isRefreshing || current.isOfflineCached) return;
    final generation = _generation;
    state = AsyncValue.data(current.copyWith(isPaginating: true, clearSectionError: true));
    try {
      final next = await _repository.loadMore(current);
      if (!mounted || generation != _generation) return;
      state = AsyncValue.data(next.copyWith(isPaginating: false, clearSectionError: true));
    } catch (_) {
      if (!mounted || generation != _generation) return;
      final latest = state.valueOrNull ?? current;
      state = AsyncValue.data(latest.copyWith(
        isPaginating: false,
        sectionError: 'Không tải được trang tiếp theo. Vui lòng thử lại.',
      ));
    }
  }

  Future<void> switchFarm(String farmId) async {
    if (state.valueOrNull?.selectedFarmId == farmId) return;
    ++_generation;
    _searchDebounce?.cancel();
    state = const AsyncValue.loading();
    if (_ref.read(selectedFarmProvider).id != farmId) {
      await _ref.read(selectedFarmProvider.notifier).select(farmId);
    } else {
      await refresh();
    }
  }

  void setSearchQuery(String query) {
    _searchDebounce?.cancel();
    if (state.hasValue) {
      state = AsyncValue.data(state.value!.copyWith(searchQuery: query));
    }
    _searchDebounce = Timer(const Duration(milliseconds: 320), () {
      if (!state.hasValue) return;
      state = AsyncValue.data(
        _repository.applyLocalFilters(
          current: state.value!,
          searchQuery: query,
        ),
      );
    });
  }

  void clearSearch() {
    _searchDebounce?.cancel();
    if (!state.hasValue) return;
    state = AsyncValue.data(
      _repository.applyLocalFilters(current: state.value!, searchQuery: ''),
    );
  }

  void toggleQuickFilter(AlertQuickFilter filter) {
    if (!state.hasValue) return;
    final current = state.value!;
    final next = Set<AlertQuickFilter>.from(current.quickFilters);

    if (filter == AlertQuickFilter.all) {
      next
        ..clear()
        ..add(AlertQuickFilter.all);
    } else {
      next.remove(AlertQuickFilter.all);
      if (next.contains(filter)) {
        next.remove(filter);
      } else {
        next.add(filter);
      }
      if (next.isEmpty) next.add(AlertQuickFilter.all);
    }

    state = AsyncValue.data(
      _repository.applyLocalFilters(current: current, quickFilters: next),
    );
  }

  void clearFilters() {
    if (!state.hasValue) return;
    state = AsyncValue.data(
      _repository.applyLocalFilters(
        current: state.value!,
        searchQuery: '',
        quickFilters: {AlertQuickFilter.all},
      ),
    );
  }

  void setSort(AlertSortOption sort) {
    if (!state.hasValue) return;
    state = AsyncValue.data(
      _repository.applyLocalFilters(current: state.value!, sortOption: sort),
    );
  }

  void setGroupBy(AlertGroupBy groupBy) {
    if (!state.hasValue) return;
    state = AsyncValue.data(
      _repository.applyLocalFilters(current: state.value!, groupBy: groupBy),
    );
  }

  void setShowingHistory(bool value) {
    _history = value;
    state = const AsyncValue.loading();
    unawaited(refresh());
  }

  void setHistoryRange(AlertHistoryRange range, {DateTimeRange? dates}) {
    if (_repository is AlertsCommandRepositoryImpl)
      _repository.customRange = dates;
    _range = range;
    setShowingHistory(true);
  }

  void selectAlert(String? id) {
    if (!state.hasValue) return;
    state = AsyncValue.data(
      state.value!.copyWith(
        selectedAlertId: id,
        clearSelectedAlert: id == null,
      ),
    );
  }

  Future<void> acknowledge(String alertId) async {
    if (!_permissions.canAcknowledge || !state.hasValue) return;
    final updated = await _repository.acknowledge(
      alertId,
      userId: _userId,
      userName: _userName,
    );
    _patchItem(updated);
  }

  Future<void> startProgress(String alertId) async {
    if (!_permissions.canResolve || !state.hasValue)
      throw StateError('Không thể xử lý');
    final updated = await _repository.startProgress(
      alertId,
      userId: _userId,
      userName: _userName,
    );
    _patchItem(updated);
  }

  Future<void> resolve(
    String alertId, {
    String? reason,
    String? action,
    String? note,
  }) async {
    if (!_permissions.canResolve || !state.hasValue)
      throw StateError('Không thể xử lý');
    final updated = await _repository.resolve(
      alertId,
      userId: _userId,
      userName: _userName,
      reason: reason,
      action: action,
      note: note,
    );
    _patchItem(updated);
  }

  Future<void> dismiss(String alertId) async {
    if (!_permissions.canAcknowledge || !state.hasValue) return;
    final updated = await _repository.dismiss(alertId);
    _patchItem(updated);
  }

  Future<void> assign({
    required String alertId,
    required String assigneeId,
    required String assigneeName,
    required String assigneeRole,
    DateTime? dueAt,
    String? note,
  }) async {
    if (!_permissions.canAssign || !state.hasValue) return;
    final updated = await _repository.assign(
      alertId,
      assigneeId: assigneeId,
      assigneeName: assigneeName,
      assigneeRole: assigneeRole,
      dueAt: dueAt,
      note: note,
    );
    _patchItem(updated);
  }

  Future<void> markAllRead() async {
    if (!_permissions.canMarkAllRead || !state.hasValue) return;
    await _repository.markAllRead();
    await loadData(forceRefresh: false);
  }

  Future<void> hideAlert(String alertId) async {
    await _repository.hideAlert(alertId);
    await loadData();
  }

  Future<void> syncPending() async {
    if (!state.hasValue) return;
    state = AsyncValue.data(state.value!.copyWith(isRefreshing: true));
    await _repository.syncPending();
    await loadData(forceRefresh: true);
  }

  void _patchItem(AlertItem? updated) {
    if (updated == null || !state.hasValue)
      throw StateError("Không thể xác nhận");
    final current = state.value!;
    final all = current.allAlerts
        .map((a) => a.id == updated.id ? updated : a)
        .toList();
    final patched = current.copyWith(allAlerts: all);
    state = AsyncValue.data(_repository.applyLocalFilters(current: patched));
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    super.dispose();
  }
}
