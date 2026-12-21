import 'dart:async';
import '../../../../shared/services/workflow_notification_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../../app/theme.dart';
import '../../../../../core/di/injection.dart';
import '../../../../../shared/widgets/errors/error_state_widget.dart';
import '../../../../../shared/widgets/loading/skeleton_loader.dart';
import '../../domain/entities/notification_history_item.dart';
import '../../domain/repositories/notification_history_repository.dart';
import '../../domain/usecases/clear_notification_history_usecase.dart';
import '../../domain/usecases/get_notification_history_usecase.dart';
import '../bloc/notification_history_bloc.dart';
import '../bloc/notification_history_event.dart';
import '../bloc/notification_history_state.dart';
import '../providers/unread_notifications_provider.dart';
import '../widgets/notification_date_group_header.dart';
import '../widgets/notification_history_item_widget.dart';

/// Notification center for notifications delivered to the signed-in user.
class NotificationHistoryScreen extends StatelessWidget {
  const NotificationHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider<NotificationHistoryBloc>(
    create: (_) => NotificationHistoryBloc(
      getHistory: sl<GetNotificationHistoryUseCase>(),
      clearHistory: sl<ClearNotificationHistoryUseCase>(),
      repository: sl<NotificationHistoryRepository>(),
    )..add(const NotificationHistoryLoadRequested()),
    child: const _NotificationHistoryView(),
  );
}

class _NotificationHistoryView extends ConsumerStatefulWidget {
  const _NotificationHistoryView();

  @override
  ConsumerState<_NotificationHistoryView> createState() =>
      _NotificationHistoryViewState();
}

class _NotificationHistoryViewState
    extends ConsumerState<_NotificationHistoryView> with WidgetsBindingObserver {
  Timer? _refreshTimer;
  bool _resumed = true;

  void _refreshInbox() {
    if (!mounted || !_resumed || ModalRoute.of(context)?.isCurrent != true) return;
    final bloc = context.read<NotificationHistoryBloc>();
    if (bloc.state is NotificationHistoryLoaded ||
        bloc.state is NotificationHistoryError) {
      bloc.add(const NotificationHistoryRefreshRequested());
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) => _refreshInbox());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    if (_resumed) _refreshInbox();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      BlocConsumer<NotificationHistoryBloc, NotificationHistoryState>(
        listenWhen: (_, state) => state is NotificationHistoryLoaded,
        listener: (_, _) => ref.invalidate(unreadNotificationsCountProvider),
        builder: (context, state) {
          final loaded = state is NotificationHistoryLoaded ? state : null;
          final unreadCount = ref.watch(unreadNotificationsCountProvider).valueOrNull;

          return Scaffold(
            backgroundColor: CrabSenseColors.background,
            appBar: AppBar(
              toolbarHeight: 78,
              titleSpacing: 4,
              title: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: CrabSenseColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.notifications_active_outlined,
                      color: CrabSenseColors.primary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Thông báo',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: CrabSenseColors.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (unreadCount != null)
                          Text(
                            unreadCount == 0
                                ? 'Bạn đã xem hết thông báo mới'
                                : '$unreadCount thông báo chưa đọc',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: CrabSenseColors.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              backgroundColor: CrabSenseColors.background,
              foregroundColor: CrabSenseColors.textPrimary,
              iconTheme: const IconThemeData(
                color: CrabSenseColors.primaryDark,
              ),
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              bottom: const PreferredSize(
                preferredSize: Size.fromHeight(1),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: Color(0xFFE5EFEC),
                ),
              ),
              actions: [
                if (loaded != null && (unreadCount ?? 0) > 0)
                  IconButton(
                    tooltip: 'Đọc tất cả',
                    onPressed: () => context
                        .read<NotificationHistoryBloc>()
                        .add(const NotificationHistoryClearRequested()),
                    icon: const Icon(Icons.done_all_rounded),
                    color: CrabSenseColors.primary,
                  ),
                const SizedBox(width: 8),
              ],
            ),
            body: _buildBody(context, state),
          );
        },
      );

  Widget _buildBody(BuildContext context, NotificationHistoryState state) {
    if (state is NotificationHistoryLoading ||
        state is NotificationHistoryInitial) {
      return const _SkeletonList();
    }

    if (state is NotificationHistoryError) {
      return ErrorStateWidget(
        icon: Icons.error_outline,
        title: 'Không tải được thông báo',
        message: state.message,
        onRetry: () => context.read<NotificationHistoryBloc>().add(
          const NotificationHistoryLoadRequested(),
        ),
      );
    }

    if (state is NotificationHistoryLoaded) {
      if (state.isEmpty) {
        return RefreshIndicator(
          onRefresh: () async {
            final bloc = context.read<NotificationHistoryBloc>();
            final finished = bloc.stream.firstWhere((state) =>
                state is NotificationHistoryLoaded || state is NotificationHistoryError);
            bloc.add(const NotificationHistoryLoadRequested());
            await finished;
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              SizedBox(height: MediaQuery.sizeOf(context).height * 0.55,
                child: const _EmptyState()),
            ],
          ),
        );
      }
      return _NotificationList(state: state);
    }

    return const _SkeletonList();
  }
}

class _NotificationList extends StatelessWidget {
  const _NotificationList({required this.state});

  final NotificationHistoryLoaded state;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    color: CrabSenseColors.primary,
    backgroundColor: Colors.white,
    onRefresh: () async {
      context.read<NotificationHistoryBloc>().add(
        const NotificationHistoryLoadRequested(),
      );
      await context.read<NotificationHistoryBloc>().stream.firstWhere(
        (state) =>
            state is NotificationHistoryLoaded ||
            state is NotificationHistoryError,
      );
    },
    child: CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: _buildSlivers(context),
    ),
  );

  List<Widget> _buildSlivers(BuildContext context) {
    final slivers = <Widget>[
      const SliverToBoxAdapter(child: SizedBox(height: 10)),
    ];
    final grouped = state.groupedByDate;

    for (final entry in grouped.entries) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: NotificationDateGroupHeader(label: entry.key),
          ),
        ),
      );
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate((ctx, index) {
              final item = entry.value[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: NotificationHistoryItemWidget(
                  item: item,
                  onTap: () async {
                    if (!item.isRead) {
                      final result = await sl<NotificationHistoryRepository>().markRead(item.id);
                      if (!ctx.mounted) return;
                      if (result.isRight()) {
                        context.read<NotificationHistoryBloc>().add(
                          NotificationHistoryReadRequested(item.id),
                        );
                      }
                    }
                    if (!ctx.mounted) return;
                    final destination = _destinationFor(item);
                    if (destination != null && context.mounted) {
                      await context.push(destination);
                    }
                  },
                ),
              );
            }, childCount: entry.value.length),
          ),
        ),
      );
    }

    if (state.hasMore) {
      slivers.add(SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: OutlinedButton(
            onPressed: state.isLoadingMore ? null : () => context
                .read<NotificationHistoryBloc>()
                .add(const NotificationHistoryMoreRequested()),
            child: Text(state.isLoadingMore
                ? 'Đang tải…'
                : state.loadMoreError == null ? 'Tải thêm thông báo' : 'Tải thêm thất bại · Thử lại'),
          ),
        ),
      ));
    }
    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 28)));
    return slivers;
  }

  String? _destinationFor(NotificationHistoryItem item) {
    if (item.deepLink?.startsWith('/work/area-inspection?') ?? false) {
      return item.deepLink;
    }
    final stocking = assignedStockingLocation({
      'typeCode': item.typeCode,
      'body': item.message,
    });
    if (stocking != null) return stocking;
    if (item.deepLink?.startsWith('/work/crab-lot-stocking?') ?? false) {
      return item.deepLink;
    }
    if (item.typeCode == 'crab_lot_inspection_report_rejected') {
      return rejectedInspectionLocation({
        'typeCode': item.typeCode,
        'body': item.message,
      }) ?? item.deepLink;
    }
    if (item.typeCode == 'assignment_assigned' ||
        item.typeCode == 'assignment_changed') {
      return assignedInspectionLocation({
            'typeCode': item.typeCode,
            'body': item.message,
          }) ??
          item.deepLink ??
          '/work/inbound-tasks';
    }
    if (item.deepLink != null && item.deepLink!.isNotEmpty) {
      return item.deepLink;
    }
    return null;
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              color: CrabSenseColors.primary.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.notifications_none_rounded,
              size: 38,
              color: CrabSenseColors.primary,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'Chưa có thông báo',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: CrabSenseColors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Thông báo mới sẽ xuất hiện tại đây.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: CrabSenseColors.textSecondary,
            ),
          ),
        ],
      ),
    ),
  );
}

class _SkeletonList extends StatelessWidget {
  const _SkeletonList();

  @override
  Widget build(BuildContext context) => ListView.separated(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
    itemCount: 5,
    separatorBuilder: (_, _) => const SizedBox(height: 10),
    itemBuilder: (_, _) => const SkeletonLoader(height: 86, borderRadius: 16),
  );
}
