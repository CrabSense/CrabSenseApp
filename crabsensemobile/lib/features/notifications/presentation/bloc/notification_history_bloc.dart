import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/failures.dart';
import '../../domain/entities/notification_history_item.dart';
import '../../domain/repositories/notification_history_repository.dart';
import '../../domain/usecases/clear_notification_history_usecase.dart';
import '../../domain/usecases/get_notification_history_usecase.dart';
import 'notification_history_event.dart';
import 'notification_history_state.dart';

/// BLoC for the notification history feature.
///
/// Event → State transitions:
/// - [NotificationHistoryLoadRequested] → [NotificationHistoryLoading]
///   → [NotificationHistoryLoaded] / [NotificationHistoryError]
/// - [NotificationHistoryItemAdded]    → optimistic prepend to list,
///   then persists via repository
/// - [NotificationHistoryClearRequested] → clears store, emits empty list
///
/// Requirements: 14.6
class NotificationHistoryBloc
    extends Bloc<NotificationHistoryEvent, NotificationHistoryState> {
  NotificationHistoryBloc({
    required this._getHistory,
    required this._clearHistory,
    required this._repository,
  }) : super(const NotificationHistoryInitial()) {
    on<NotificationHistoryLoadRequested>(_onLoadRequested);
    on<NotificationHistoryRefreshRequested>(_onRefreshRequested);
    on<NotificationHistoryMoreRequested>(_onLoadMore);
    on<NotificationHistoryReadRequested>(_onReadRequested);
    on<NotificationHistoryItemAdded>(_onItemAdded);
    on<NotificationHistoryClearRequested>(_onClearRequested);
  }

  final GetNotificationHistoryUseCase _getHistory;
  final ClearNotificationHistoryUseCase _clearHistory;
  final NotificationHistoryRepository _repository;
  static const _pageSize = 20;
  int _revision = 0;

  // ── Handlers ───────────────────────────────────────────────────────────────

  /// Loads notification history from local storage.
  Future<void> _onLoadRequested(
    NotificationHistoryLoadRequested event,
    Emitter<NotificationHistoryState> emit,
  ) async {
    emit(const NotificationHistoryLoading());
    await _fetchAndEmit(emit);
  }

  Future<void> _onRefreshRequested(
    NotificationHistoryRefreshRequested event,
    Emitter<NotificationHistoryState> emit,
  ) async {
    final revision = _revision;
    final result = await _getHistory(page: 1, pageSize: _pageSize);
    if (emit.isDone || revision != _revision) return;
    result.fold((_) {}, (items) {
      final current = state;
      if (current is NotificationHistoryLoaded) {
        final ids = items.map((item) => item.id).toSet();
        emit(current.copyWith(items: [
          ...items,
          ...current.items.where((item) => !ids.contains(item.id)),
        ]));
      } else if (current is NotificationHistoryError) {
        emit(NotificationHistoryLoaded(items: items, hasMore: items.length == _pageSize));
      }
    });
  }

  /// Adds a new item to history — optimistically updates the in-memory
  /// list for instant UI feedback, then persists to local storage.
  Future<void> _onItemAdded(
    NotificationHistoryItemAdded event,
    Emitter<NotificationHistoryState> emit,
  ) async {
    // Optimistically prepend the new item to the visible list.
    if (state is NotificationHistoryLoaded) {
      final current = state as NotificationHistoryLoaded;
      final updated = [event.item, ...current.items.where((item) => item.id != event.item.id)];
      emit(current.copyWith(items: updated));
    }

    // Persist to local storage.
    await _repository.addItem(event.item);
  }

  /// Marks every notification as read (server + local cache) and reloads.
  Future<void> _onClearRequested(
    NotificationHistoryClearRequested event,
    Emitter<NotificationHistoryState> emit,
  ) async {
    final server = await _repository.markAllRead();
    final serverFailure = server.fold<Failure?>((f) => f, (_) => null);
    if (serverFailure != null) {
      emit(NotificationHistoryError(message: serverFailure.message));
      return;
    }
    final local = await _clearHistory();
    final failure = local.fold<Failure?>((f) => f, (_) => null);
    if (failure != null) {
      emit(NotificationHistoryError(message: failure.message));
      return;
    }
    await _fetchAndEmit(emit);
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  /// Calls the use case and emits [NotificationHistoryLoaded] or
  /// [NotificationHistoryError].
  Future<void> _fetchAndEmit(Emitter<NotificationHistoryState> emit) async {
    final revision = ++_revision;
    final result = await _getHistory(page: 1, pageSize: _pageSize);
    if (revision != _revision || emit.isDone) return;
    result.fold(
      (failure) => emit(NotificationHistoryError(message: failure.message)),
      (items) => emit(NotificationHistoryLoaded(items: items, hasMore: items.length == _pageSize)),
    );
  }

  Future<void> _onLoadMore(
    NotificationHistoryMoreRequested event,
    Emitter<NotificationHistoryState> emit,
  ) async {
    final current = state;
    if (current is! NotificationHistoryLoaded || !current.hasMore || current.isLoadingMore) return;
    final revision = _revision;
    final page = current.page + 1;
    emit(current.copyWith(isLoadingMore: true));
    final result = await _getHistory(page: page, pageSize: _pageSize);
    final latest = state;
    if (revision != _revision || emit.isDone || latest is! NotificationHistoryLoaded) return;
    result.fold(
      (failure) => emit(latest.copyWith(isLoadingMore: false, loadMoreError: failure.message)),
      (items) {
        final seen = latest.items.map((item) => item.id).toSet();
        emit(latest.copyWith(
          items: [...latest.items, ...items.where((item) => seen.add(item.id))],
          page: page,
          hasMore: items.length == _pageSize,
          isLoadingMore: false,
        ));
      },
    );
  }

  void _onReadRequested(
    NotificationHistoryReadRequested event,
    Emitter<NotificationHistoryState> emit,
  ) {
    final current = state;
    if (current is! NotificationHistoryLoaded) return;
    emit(current.copyWith(items: [
      for (final item in current.items)
        if (item.id == event.id) item.copyWith(isRead: true) else item,
    ]));
  }

  // ── Public helper ─────────────────────────────────────────────────────────

  /// Convenience method called by the notification service to add a new
  /// item without requiring direct BLoC access from outside the feature.
  ///
  /// Usage:
  /// ```dart
  /// notificationHistoryBloc.onNotificationReceived(item);
  /// ```
  void onNotificationReceived(NotificationHistoryItem item) {
    add(NotificationHistoryItemAdded(item));
  }
}
